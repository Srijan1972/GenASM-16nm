if {![info exists ::env(GENASM_ROOT)]} {
    puts stderr "preflight: GENASM_ROOT is not set: source env/setup.sh first"
    exit 2
}
if {[catch {source [file join $::env(GENASM_ROOT) flow common setup.tcl]} err]} {
    puts "  FAIL  configuration: $err"
    puts "preflight: FAIL"
    exit 1
}

set PF(fail) 0
set PF(warn) 0

proc pf_ok {msg}   { puts "  ok    $msg" }
proc pf_info {msg} { puts "  info  $msg" }
proc pf_warn {msg} { puts "  warn  $msg"; incr ::PF(warn) }
proc pf_fail {msg} { puts "  FAIL  $msg"; incr ::PF(fail) }
proc pf_head {msg} { puts "$msg:" }

proc pf_multiple {value grid} {
    set n [expr {$value / double($grid)}]
    return [expr {abs($n - round($n)) < 1e-6}]
}

array set LEFMACRO {}
array set LEFPINS {}
array set LEFSITE {}
array set LEFLAYER {}
array set LEFNDR {}
array set LEFINFO {}
set LEFLAYER_ORDER {}

proc lef_parse {file} {
    global LEFMACRO LEFPINS LEFSITE LEFLAYER LEFNDR LEFINFO LEFLAYER_ORDER
    set fh [open $file r]
    set state top
    set cur ""
    set pin ""
    while {[gets $fh line] >= 0} {
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        switch -- $state {
            top {
                if {[regexp {^MACRO\s+(\S+)} $line -> cur]} {
                    set state macro
                    set LEFMACRO($cur) [dict create file $file size {} site {} class {}]
                    set LEFPINS($cur) [dict create]
                } elseif {[regexp {^SITE\s+(\S+)\s*$} $line -> cur]} {
                    set state site
                    set LEFSITE($cur) {}
                } elseif {[regexp {^LAYER\s+(\S+)\s*$} $line -> cur]} {
                    set state layer
                    set LEFLAYER($cur) [dict create type {} direction {} pitch {} width {} maxwidth {}]
                    lappend LEFLAYER_ORDER $cur
                } elseif {[regexp {^NONDEFAULTRULE\s+(\S+)\s*$} $line -> cur]} {
                    set state ndr
                    set LEFNDR($cur) $file
                } elseif {$line eq "PROPERTYDEFINITIONS"} {
                    set state propdef
                } elseif {[regexp {^DATABASE\s+MICRONS\s+([0-9]+)} $line -> v]} {
                    set LEFINFO(dbu) $v
                } elseif {[regexp {^MANUFACTURINGGRID\s+([0-9.]+)} $line -> v]} {
                    set LEFINFO(mfg) $v
                }
            }
            propdef {
                if {$line eq "END PROPERTYDEFINITIONS"} {
                    set state top
                }
            }
            site {
                if {[regexp {^SIZE\s+([0-9.]+)\s+BY\s+([0-9.]+)} $line -> w h]} {
                    set LEFSITE($cur) [list $w $h]
                } elseif {$line eq "END $cur"} {
                    set state top
                }
            }
            layer {
                if {[regexp {^TYPE\s+(\S+)\s*;} $line -> v]} {
                    dict set LEFLAYER($cur) type $v
                } elseif {[regexp {^DIRECTION\s+(\S+)\s*;} $line -> v]} {
                    dict set LEFLAYER($cur) direction [string tolower $v]
                } elseif {[regexp {^PITCH\s+([0-9.]+)(\s+[0-9.]+)?\s*;} $line -> v]} {
                    dict set LEFLAYER($cur) pitch $v
                } elseif {[regexp {^WIDTH\s+([0-9.]+)\s*;} $line -> v]} {
                    dict set LEFLAYER($cur) width $v
                } elseif {[regexp {^MAXWIDTH\s+([0-9.]+)\s*;} $line -> v]} {
                    dict set LEFLAYER($cur) maxwidth $v
                } elseif {$line eq "END $cur"} {
                    set state top
                }
            }
            ndr {
                if {$line eq "END $cur"} {
                    set state top
                }
            }
            macro {
                if {[regexp {^SIZE\s+([0-9.]+)\s+BY\s+([0-9.]+)} $line -> w h]} {
                    dict set LEFMACRO($cur) size [list $w $h]
                } elseif {[regexp {^SITE\s+(\S+)} $line -> v]} {
                    dict set LEFMACRO($cur) site $v
                } elseif {[regexp {^CLASS\s+([^;]+)} $line -> v]} {
                    dict set LEFMACRO($cur) class [string trim $v]
                } elseif {[regexp {^PIN\s+(\S+)} $line -> pin]} {
                    set state pin
                    dict set LEFPINS($cur) $pin [dict create use signal direction {} layers {} bbox {}]
                } elseif {$line eq "END $cur"} {
                    set state top
                }
            }
            pin {
                if {[regexp {^USE\s+(\S+)} $line -> v]} {
                    dict set LEFPINS($cur) $pin use [string tolower $v]
                } elseif {[regexp {^DIRECTION\s+(\S+)} $line -> v]} {
                    dict set LEFPINS($cur) $pin direction [string tolower $v]
                } elseif {[regexp {^LAYER\s+(\S+)} $line -> v]} {
                    set ls [dict get $LEFPINS($cur) $pin layers]
                    if {[lsearch -exact $ls $v] < 0} {
                        dict set LEFPINS($cur) $pin layers [concat $ls [list $v]]
                    }
                } elseif {[regexp {^RECT\s+(?:MASK\s+\d+\s+)?(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)} $line -> x1 y1 x2 y2]} {
                    set bb [dict get $LEFPINS($cur) $pin bbox]
                    if {$bb eq ""} {
                        set bb [list $x1 $y1 $x2 $y2]
                    } else {
                        lassign $bb a b c d
                        set bb [list [expr {min($a,$x1)}] [expr {min($b,$y1)}] [expr {max($c,$x2)}] [expr {max($d,$y2)}]]
                    }
                    dict set LEFPINS($cur) $pin bbox $bb
                } elseif {$line eq "END $pin"} {
                    set state macro
                }
            }
        }
    }
    close $fh
}

proc pf_const {radix digits} {
    set digits [string tolower [string map {_ ""} $digits]]
    switch -- [string tolower $radix] {
        b {
            set n 0
            foreach c [split $digits ""] {
                set n [expr {$n * 2 + ($c eq "1")}]
            }
            return $n
        }
        h { scan $digits %x n; return $n }
        o { scan $digits %o n; return $n }
        default { scan $digits %d n; return $n }
    }
}

proc pf_gap {a b} {
    lassign $a ax1 ay1 ax2 ay2
    lassign $b bx1 by1 bx2 by2
    set dx [expr {max($bx1 - $ax2, $ax1 - $bx2, 0.0)}]
    set dy [expr {max($by1 - $ay2, $ay1 - $by2, 0.0)}]
    return [expr {hypot($dx, $dy)}]
}

proc pf_box {x1 y1 x2 y2} {
    return [list [expr {min($x1, $x2)}] [expr {min($y1, $y2)}] [expr {max($x1, $x2)}] [expr {max($y1, $y2)}]]
}

proc pf_cells {pattern} {
    return [lsort [array names ::LEFMACRO $pattern]]
}

proc pf_pg_pins {cell} {
    set out {}
    dict for {pin d} $::LEFPINS($cell) {
        if {[dict get $d use] in {power ground}} {
            lappend out $pin [dict get $d use]
        }
    }
    return $out
}

proc pf_pin_sides {cell} {
    lassign [dict get $::LEFMACRO($cell) size] w h
    array set n {left 0 right 0 bottom 0 top 0}
    set layers {}
    dict for {pin d} $::LEFPINS($cell) {
        if {[dict get $d use] in {power ground}} continue
        set bb [dict get $d bbox]
        if {$bb eq ""} continue
        lassign $bb x1 y1 x2 y2
        set cx [expr {($x1 + $x2) / 2.0}]
        set cy [expr {($y1 + $y2) / 2.0}]
        set best left
        set dist $cx
        foreach {side dd} [list right [expr {$w - $cx}] bottom $cy top [expr {$h - $cy}]] {
            if {$dd < $dist} {
                set dist $dd
                set best $side
            }
        }
        incr n($best)
        foreach l [dict get $d layers] {
            if {[lsearch -exact $layers $l] < 0} { lappend layers $l }
        }
    }
    return "left $n(left) right $n(right) bottom $n(bottom) top $n(top), layers [lsort $layers]"
}

puts "preflight: MS=$CFG(ms) DESIGN=$CFG(design) top=$CFG(top) PDK_ROOT=$PDK_ROOT"

pf_head "Files"
set files {}
foreach f $PDK(lef_list) { lappend files "LEF" $f }
foreach k $CFG(gds_merge) { lappend files "GDS $k" $PDK($k) }
foreach k {qrc_worst qrc_best qrc_layer_map gds_map} { lappend files $k $PDK($k) }
set seen_corner {}
foreach {view corner rc temp kind} $CFG(corners) {
    if {[lsearch -exact $seen_corner $corner] >= 0} continue
    lappend seen_corner $corner
    foreach fmt {lib ccs} {
        foreach f [pdk_corner_libs $corner $fmt] {
            if {[lsearch -exact $files $f] < 0} { lappend files "timing $corner" $f }
        }
    }
}
foreach mode $CFG(modes) {
    foreach f $CFG(sdc,$mode) { lappend files "SDC $mode" $f }
}
lappend files "file list" $CFG(filelist)
if {$TECH(lab_common_enable)} { lappend files "Lab common settings" $TECH(lab_common_file) }
set missing 0
foreach {what f} $files {
    if {![file readable $f]} {
        pf_fail "$what not readable: $f"
        incr missing
    }
}
if {!$missing} { pf_ok "[expr {[llength $files] / 2}] input files readable" }

set rtl_text ""
if {[catch {set fl [gf_filelist $CFG(filelist)]} err]} {
    pf_fail "file list: $err"
} else {
    pf_ok "file list has [llength [dict get $fl files]] source files"
    foreach f [dict get $fl files] {
        set fh [open $f r]
        append rtl_text [read $fh] "\n"
        close $fh
    }
}

set lef_ok 1
foreach f $PDK(lef_list) {
    if {![file readable $f]} {
        set lef_ok 0
        continue
    }
    if {[catch {lef_parse $f} err]} {
        pf_fail "cannot parse $f: $err"
        set lef_ok 0
    }
}
if {!$lef_ok} {
    puts "preflight: FAIL (LEFs not readable, remaining checks skipped)"
    exit 1
}
pf_ok "parsed [array size LEFMACRO] macros, [array size LEFLAYER] layers, [array size LEFSITE] sites, [array size LEFNDR] non-default rules"

pf_head "Technology"
if {[info exists LEFINFO(dbu)]} { pf_info "database units per micron: $LEFINFO(dbu)" } else { pf_fail "DATABASE MICRONS not found in the LEFs" }
if {[info exists LEFINFO(mfg)]} { pf_info "manufacturing grid: $LEFINFO(mfg)" } else { pf_warn "MANUFACTURINGGRID not found in the LEFs" }
set site_w 0
set site_h 0
if {[info exists LEFSITE($TECH(site))] && [llength $LEFSITE($TECH(site))] == 2} {
    lassign $LEFSITE($TECH(site)) site_w site_h
    pf_ok "site $TECH(site): $site_w x $site_h"
} else {
    pf_fail "site '$TECH(site)' (TECH(site)) not defined; sites in the LEFs: [lsort [array names LEFSITE]]"
}
if {[info exists LEFSITE($TECH(filler_site))]} {
    pf_ok "filler site $TECH(filler_site): $LEFSITE($TECH(filler_site))"
} else {
    pf_warn "filler site '$TECH(filler_site)' (TECH(filler_site)) not defined; sites: [lsort [array names LEFSITE]]"
}
puts "        routing layers (name direction pitch width maxwidth):"
foreach l $LEFLAYER_ORDER {
    set d $LEFLAYER($l)
    if {[dict get $d type] ne "ROUTING"} continue
    puts [format "          %-5s %-11s %-8s %-8s %s" $l [dict get $d direction] [dict get $d pitch] [dict get $d width] [dict get $d maxwidth]]
}
set need_layers [list $TECH(route_bottom) $TECH(route_top) $TECH(pg_rail_layer)]
lappend need_layers {*}$TECH(cts_trunk_layers) {*}$TECH(cts_leaf_layers)
foreach {l w s p o} $TECH(pg_mesh) { lappend need_layers $l }
foreach l [lsort -unique $need_layers] {
    if {![info exists LEFLAYER($l)] || [dict get $LEFLAYER($l) type] ne "ROUTING"} {
        pf_fail "routing layer '$l' used in flow/common/tech.tcl is not a routing layer in the tech LEF"
    }
}
foreach {name num} [list $TECH(route_bottom) $TECH(route_bottom_num) $TECH(route_top) $TECH(route_top_num)] {
    set routing {}
    foreach l $LEFLAYER_ORDER {
        if {[dict get $LEFLAYER($l) type] eq "ROUTING"} { lappend routing $l }
    }
    set idx [expr {[lsearch -exact $routing $name] + 1}]
    if {$idx != $num} {
        pf_fail "layer $name is routing layer number $idx in the tech LEF, tech.tcl says $num"
    } else {
        pf_ok "layer $name is routing layer number $num"
    }
}
set mesh_dirs {}
foreach {l w s p o} $TECH(pg_mesh) {
    if {![info exists LEFLAYER($l)]} continue
    set d $LEFLAYER($l)
    set minw [dict get $d width]
    set maxw [dict get $d maxwidth]
    set dir  [dict get $d direction]
    lappend mesh_dirs $dir
    set ok 1
    if {$minw ne "" && $w < $minw} { pf_fail "PG mesh $l width $w is below the layer width $minw"; set ok 0 }
    if {$maxw ne "" && $w > $maxw} { pf_fail "PG mesh $l width $w is above MAXWIDTH $maxw"; set ok 0 }
    if {[info exists LEFINFO(mfg)]} {
        foreach {what v} [list width $w spacing $s pitch $p offset $o] {
            if {![pf_multiple $v $LEFINFO(mfg)]} { pf_fail "PG mesh $l $what $v is off the manufacturing grid"; set ok 0 }
        }
    }
    if {$p < 2 * ($w + $s)} { pf_fail "PG mesh $l set-to-set distance $p is too small for width $w spacing $s"; set ok 0 }
    if {$ok} { pf_ok "PG mesh $l ($dir): width $w spacing $s pitch $p offset $o" }
}
if {[llength $mesh_dirs] && [lindex $mesh_dirs 0] ne "vertical"} {
    pf_fail "the first PG mesh layer must be vertical: a horizontal stripe layer under the first vertical one lies over whole rails of the other net and blocks every via stack to them"
}
set prev horizontal
foreach d $mesh_dirs {
    if {$d eq $prev} {
        pf_fail "PG mesh layers must alternate direction, lowest first (TECH(pg_mesh) directions: $mesh_dirs)"
        break
    }
    set prev $d
}
if {[llength $mesh_dirs] && [lsearch -exact $mesh_dirs horizontal] < 0} {
    pf_warn "no PG mesh layer is horizontal: the mesh is stripes in one direction only"
}
foreach r [list $TECH(cts_trunk_rule) $TECH(cts_leaf_rule)] {
    if {[info exists LEFNDR($r)]} {
        pf_ok "non-default rule $r ([file tail $LEFNDR($r)])"
    } else {
        pf_fail "non-default rule '$r' not found; rules in the LEFs: [lsort [array names LEFNDR]]"
    }
}

pf_head "Library cells"
set single {}
foreach {attr cells} $TECH(endcap) {
    foreach c $cells { lappend single "endcap $attr" $c }
}
lappend single "well tap" $TECH(tap_cell)
lappend single "endcap bottom tap" $TECH(tap_bottom_cell)
lappend single "endcap top tap" $TECH(tap_top_cell)
foreach c $TECH(cts_inverters) { lappend single "CTS inverter" $c }
foreach c $TECH(preflight_required_cells) { lappend single "instantiated in RTL" $c }
set bad 0
foreach {what c} $single {
    if {![info exists LEFMACRO($c)]} {
        pf_fail "$what cell '$c' not in the LEFs"
        incr bad
    } elseif {[string match "endcap*" $what] || $what eq "well tap"} {
        set s [dict get $LEFMACRO($c) site]
        if {$s ne "" && $s ne $TECH(site)} {
            pf_warn "$what cell $c uses site '$s', the floorplan uses '$TECH(site)'"
        }
    }
}
if {!$bad} { pf_ok "[expr {[llength $single] / 2}] named cells found (endcaps, tap, CTS inverters, RTL-instantiated)" }
foreach {what key required} {
    "tie" tie_cells 1
    "hold-fixing" hold_cells 1
    "filler/decap" filler_cells 1
    "LVS excluded" lvs_exclude_cells 1
    "CTS buffer" cts_buffers 0
    "clock gate" cts_gates 0
    "clock logic" cts_logic 0
    "antenna diode" antenna_cells 0
} {
    set total 0
    foreach pat $TECH($key) {
        set m [pf_cells $pat]
        incr total [llength $m]
        if {[llength $m] == 0} {
            if {$required} {
                pf_fail "$what pattern '$pat' matches no cell"
            } else {
                pf_info "$what pattern '$pat' matches no cell (optional)"
            }
        }
    }
    if {$total} { pf_ok "$what cells: $total match TECH($key)" }
}
set fsites {}
foreach pat $TECH(filler_cells) {
    foreach c [pf_cells $pat] {
        set s [dict get $LEFMACRO($c) site]
        if {[lsearch -exact $fsites $s] < 0} { lappend fsites $s }
    }
}
pf_info "filler/decap cells use sites: $fsites"
set have_diode 0
foreach pat $TECH(antenna_cells) {
    if {[llength [pf_cells $pat]]} { set have_diode 1 }
}
if {!$have_diode} {
    pf_info "antenna diode candidates in the LEFs: [concat [pf_cells ANT*] [pf_cells *DIODE*]]"
}
foreach pat $PDK(dont_use) {
    if {[llength [pf_cells $pat]] == 0} {
        pf_info "dont_use pattern '$pat' matches no cell"
    }
}

pf_head "Power and ground pins"
array set pgmap {}
foreach {net pins} $TECH(pg_pin_map) {
    foreach p $pins { set pgmap($p) $net }
}
array set stdpg {}
array set stdpg_cells {}
set stdlef $PDK(stdcell_lef)
foreach c [lsort [array names LEFMACRO]] {
    if {[dict get $LEFMACRO($c) file] ne $stdlef} continue
    foreach {p use} [pf_pg_pins $c] {
        set stdpg($p) $use
        lappend stdpg_cells($p) $c
    }
}
foreach p [lsort [array names stdpg]] {
    set n [llength $stdpg_cells($p)]
    set where "$n cells"
    if {$n <= 40} { set where "$n cells: [lrange $stdpg_cells($p) 0 5]" }
    if {[info exists pgmap($p)]} {
        pf_ok "standard-cell $stdpg($p) pin $p -> $pgmap($p) ($where)"
    } else {
        pf_fail "standard-cell $stdpg($p) pin '$p' has no entry in TECH(pg_pin_map) ($where)"
    }
}
foreach c $CFG(macro_cells) {
    if {![info exists LEFMACRO($c)]} {
        pf_fail "macro cell '$c' (CFG(macro_cells)) not in the LEFs"
        continue
    }
    lassign [dict get $LEFMACRO($c) size] w h
    pf_info "$c: $w x $h, class [dict get $LEFMACRO($c) class]"
    pf_info "$c signal pins by nearest edge: [pf_pin_sides $c]"
    foreach {p use} [pf_pg_pins $c] {
        set layers [dict get [dict get $LEFPINS($c) $p] layers]
        if {[info exists pgmap($p)]} {
            pf_ok "$c $use pin $p (layers $layers) -> $pgmap($p)"
        } elseif {$CFG(chip)} {
            pf_warn "$c $use pin '$p' (layers $layers) has no entry in TECH(pg_pin_map): chip-level connection needed (H-8)"
        } else {
            pf_fail "$c $use pin '$p' (layers $layers) has no entry in TECH(pg_pin_map)"
        }
    }
}
foreach p [lsort [array names pgmap]] {
    set used [info exists stdpg($p)]
    foreach c $CFG(macro_cells) {
        if {[info exists LEFPINS($c)] && [dict exists $LEFPINS($c) $p]} { set used 1 }
    }
    if {!$used} { pf_info "TECH(pg_pin_map) pin $p exists on no cell of this design (harmless)" }
}

pf_head "Design"
foreach path $CFG(preserve_insts) {
    foreach part [split $path /] {
        if {![regexp "\\m$part\\M" $rtl_text]} {
            pf_fail "preserved instance $path: '$part' does not appear in the RTL"
        }
    }
}
foreach m $CFG(macros) {
    lassign $m inst cell x y orient
    foreach part [split $inst /] {
        if {![regexp "\\m$part\\M" $rtl_text]} {
            pf_fail "macro instance $inst: '$part' does not appear in the RTL"
        }
    }
    if {![regexp "\\m$cell\\M" $rtl_text]} {
        pf_fail "macro cell $cell is not instantiated in the RTL"
    }
}
if {[llength $CFG(preserve_insts)] + [llength $CFG(macros)]} {
    pf_ok "instance names in design_config.tcl checked against the RTL"
}

if {$site_w > 0} {
    pf_head "Floorplan"
    lassign $CFG(fp_die) die_w die_h
    lassign $CFG(fp_margin) ml mb mr mt
    set core_w [expr {$die_w - $ml - $mr}]
    set core_h [expr {$die_h - $mb - $mt}]
    set ok 1
    foreach {what v grid} [list "left margin" $ml $site_w "right margin" $mr $site_w "core width" $core_w $site_w \
                                "bottom margin" $mb $site_h "top margin" $mt $site_h "core height" $core_h $site_h] {
        if {![pf_multiple $v $grid]} {
            pf_fail "$what $v is not a multiple of $grid"
            set ok 0
        }
    }
    set rows [expr {round($core_h / $site_h)}]
    if {$ok} { pf_ok "die $die_w x $die_h, core [format %.3f $core_w] x [format %.3f $core_h], $rows rows" }
    if {$rows % 2 != 0} { pf_fail "odd number of rows ($rows): with the first row flipped the core needs an even row count so that both outer edges are the same kind; change CFG(fp_margin) by one row" }
    set boxes {}
    set macro_area 0.0
    foreach m $CFG(macros) {
        lassign $m inst cell x y orient
        if {![info exists LEFMACRO($cell)]} continue
        lassign [dict get $LEFMACRO($cell) size] w h
        lassign [gf_macro_halo $inst] hx hy
        if {[string tolower $orient] ni {r0 r180 mx my}} {
            pf_fail "$inst: orientation $orient rotates the macro; FinFET macros allow r0, r180, mx, my"
        }
        set x2 [expr {$x + $w}]
        set y2 [expr {$y + $h}]
        set mok 1
        if {$x - $hx < $ml - 1e-6 || $y - $hy < $mb - 1e-6 ||
            $x2 + $hx > $die_w - $mr + 1e-6 || $y2 + $hy > $die_h - $mt + 1e-6} {
            pf_fail "$inst ($w x $h at $x $y) plus its $hx $hy halo does not fit in the core"
            set mok 0
        }
        if {![pf_multiple [expr {$x - $ml}] $site_w]} { pf_fail "$inst: x $x is not on the site grid ($site_w from the core edge)"; set mok 0 }
        if {![pf_multiple [expr {$y - $mb}] $site_h]} { pf_fail "$inst: y $y is not on the row grid ($site_h from the core edge)"; set mok 0 }
        foreach b $boxes {
            lassign $b oi ox1 oy1 ox2 oy2
            if {$x - $hx < $ox2 && $x2 + $hx > $ox1 && $y - $hy < $oy2 && $y2 + $hy > $oy1} {
                pf_fail "$inst overlaps $oi (including halos)"
                set mok 0
            }
        }
        lappend boxes [list $inst [expr {$x - $hx}] [expr {$y - $hy}] [expr {$x2 + $hx}] [expr {$y2 + $hy}]]
        set macro_area [expr {$macro_area + ($w + 2 * $hx) * ($h + 2 * $hy)}]
        if {$mok} {
            pf_ok [format "%s at (%s, %s): channels left %.2f right %.2f bottom %.2f top %.2f" $inst $x $y \
                [expr {$x - $ml}] [expr {$die_w - $mr - $x2}] [expr {$y - $mb}] [expr {$die_h - $mt - $y2}]]
        }
    }
    pf_info [format "core area %.0f um2, macros with halo %.0f um2, left for cells %.0f um2" \
        [expr {$core_w * $core_h}] $macro_area [expr {$core_w * $core_h - $macro_area}]]
}

if {$CFG(chip)} {
    pf_head "Pad ring and bumps"
    lassign $CFG(fp_die) die_w die_h
    set depth $TECH(io_pad_depth)
    set corner $TECH(io_corner_size)
    set need [list $TECH(io_corner_cell) $TECH(bump_cell)]
    foreach c $TECH(io_filler_cells) { lappend need $c }
    foreach base [list $TECH(io_signal_cell) $TECH(io_core_cell) $TECH(io_post_cell)] {
        lappend need ${base}_H ${base}_V
    }
    set ok 1
    foreach c $need {
        if {![info exists LEFMACRO($c)]} {
            pf_fail "pad ring cell '$c' not in the LEFs"
            set ok 0
        }
    }
    if {$ok} {
        pf_ok "[llength $need] pad ring and bump cells found"
        lassign [dict get $LEFMACRO($TECH(io_corner_cell)) size] w h
        if {abs($w - $corner) > 1e-6 || abs($h - $corner) > 1e-6} {
            pf_fail "$TECH(io_corner_cell) is $w x $h, TECH(io_corner_size) says $corner"
        }
        lassign [dict get $LEFMACRO($TECH(bump_cell)) size] w h
        if {abs($w - $TECH(bump_size)) > 1e-6 || abs($h - $TECH(bump_size)) > 1e-6} {
            pf_fail "$TECH(bump_cell) is $w x $h, TECH(bump_size) says $TECH(bump_size)"
        }
        lassign $TECH(io_grid) gx gy
        array unset side_boxes
        array set side_boxes {}
        set pad_ports {}
        set pad_recs {}
        foreach pad $CFG(io_pads) {
            lassign $pad side kind name pos
            if {![dict exists $TECH(io_side) $side]} {
                pf_fail "pad $name: unknown side '$side'"
                continue
            }
            set suffix [lindex [dict get $TECH(io_side) $side] 0]
            switch -- $kind {
                signal { set cell $TECH(io_signal_cell)$suffix; lappend pad_ports $name }
                core   { set cell $TECH(io_core_cell)$suffix }
                post   { set cell $TECH(io_post_cell)$suffix }
                default { pf_fail "pad $name: unknown kind '$kind'"; continue }
            }
            lassign [dict get $LEFMACRO($cell) size] w h
            if {abs($h - $depth) > 1e-6} {
                pf_fail "$cell is $h deep, TECH(io_pad_depth) says $depth"
            }
            set len [expr {$side in {bottom top} ? $die_w : $die_h}]
            set grid [expr {$side in {bottom top} ? $gx : $gy}]
            if {![pf_multiple $pos $grid]} {
                pf_fail "pad $name ($side): position $pos is not a multiple of $grid"
            }
            if {$pos < $corner - 1e-6 || $pos + $w > $len - $corner + 1e-6} {
                pf_fail "pad $name ($side): $pos to [expr {$pos + $w}] runs into a corner cell ($corner from each end of $len)"
            }
            if {[info exists side_boxes($side)]} {
                foreach b $side_boxes($side) {
                    lassign $b on o1 o2
                    if {$pos < $o2 - 1e-6 && $pos + $w > $o1 + 1e-6} {
                        pf_fail "pad $name overlaps pad $on on the $side side"
                    }
                }
            }
            lappend side_boxes($side) [list $name $pos [expr {$pos + $w}]]
            lappend pad_recs [list $side $kind $name $pos $w]
            if {$kind eq "signal"} {
                if {$suffix eq "_H"} { set hv 1 } else { set hv 0 }
                if {[regexp {^(.+)\[(\d+)\]$} $name -> base bit]} {
                    set found 0
                    if {[regexp "(input|output|inout)\\s+(wire\\s+|logic\\s+)?\\\[(\\d+):(\\d+)\\\]\\s*$base\\M" $rtl_text -> d t hi lo]} {
                        scan $bit %d bit
                        set found [expr {$bit >= min($hi, $lo) && $bit <= max($hi, $lo)}]
                    }
                    if {!$found} {
                        pf_fail "pad $name: no port bit of that name in the RTL"
                    }
                    set param H_[string toupper $base]
                    if {$found && [regexp "$param\\s*=\\s*\\d+'\[sS\]?(\[bBhHdDoO\])(\[0-9a-fA-F_\]+)\\s*;" $rtl_text -> radix digits]} {
                        set val [expr {([pf_const $radix $digits] >> $bit) & 1}]
                        if {$val != $hv} {
                            pf_fail "pad $name is on the $side side, which takes $cell, but bit $bit of $param in the RTL is $val"
                        }
                    } elseif {$found && [regexp "$param\\M" $rtl_text]} {
                        pf_info "pad $name: $param in the RTL is not a plain sized literal, so its pad variant is checked in P&R only"
                    }
                } else {
                    if {![regexp "(input|output|inout)\\s+(wire\\s+|logic\\s+)?$name\\M" $rtl_text]} {
                        pf_fail "pad $name: no port of that name in the RTL"
                    }
                    set param H_[string toupper $name]
                    if {[regexp "$param\\s*=\\s*1'b(\[01\])" $rtl_text -> val] && $val != $hv} {
                        pf_fail "pad $name is on the $side side, which takes $cell, but the RTL has $param = 1'b$val"
                    }
                }
            }
        }
        pf_ok "[llength $CFG(io_pads)] pads: [llength $pad_ports] signal, [expr {[llength $CFG(io_pads)] - [llength $pad_ports]}] supply"

        set half [expr {$TECH(bump_size) / 2.0}]
        set pg [concat $CFG(power_nets) $CFG(ground_nets)]
        set bump_ports {}
        set mesh_at {}
        foreach b $CFG(bumps) {
            lassign $b name x y role net
            if {$x - $half < 0 || $y - $half < 0 || $x + $half > $die_w || $y + $half > $die_h} {
                pf_fail "bump $name at ($x $y) is not inside the die"
            }
            if {$role eq "pad" && [lsearch -exact $pg $net] < 0} {
                lappend bump_ports $net
            }
            if {$role eq "mesh"} {
                if {[lsearch -exact $pg $net] < 0} {
                    pf_fail "bump $name: mesh bumps take a power or ground net, not '$net'"
                }
                lappend mesh_at "$net [format %.3f $x] [format %.3f $y]"
            }
        }
        if {[lsort $bump_ports] ne [lsort $pad_ports]} {
            pf_fail "signal pads ([lsort $pad_ports]) and signal bumps ([lsort $bump_ports]) do not match one to one"
        } else {
            pf_ok "[llength $CFG(bumps)] bumps; every signal pad has one bump"
        }
        foreach net $pg {
            set n 0
            foreach b $CFG(bumps) {
                if {[lindex $b 4] eq $net} { incr n }
            }
            if {$n == 0} { pf_fail "no bump carries $net" }
        }
        foreach m $CFG(macros) {
            lassign $m inst cell x y orient
            if {$inst ne $CFG(pll_inst)} continue
            if {[string tolower $orient] ne $TECH(pll_orient)} {
                pf_fail "the PLL is placed $orient; the supply hookup in TECH(pll_pg_*) is written for $TECH(pll_orient)"
            }
            set pll_ok 1
            foreach {net rel} $TECH(pll_pg_bumps) {
                lassign $rel rx ry
                set want "$net [format %.3f [expr {$x + $rx}]] [format %.3f [expr {$y + $ry}]]"
                if {[lsearch -exact $mesh_at $want] < 0} {
                    pf_fail "the PLL supply hookup needs a mesh bump '$want' (TECH(pll_pg_bumps) relative to the PLL at $x $y)"
                    set pll_ok 0
                }
            }
            if {$pll_ok} { pf_ok "PLL supply bumps sit where TECH(pll_pg_bumps) expects them" }
        }

        lassign $CFG(fp_margin) ml mb mr mt
        set space $TECH(ap_check_space)
        set reach [expr {1.5 * $TECH(bump_pitch)}]
        set rw [expr {$TECH(ap_route_width) / 2.0}]
        lassign $TECH(ap_pg_half) shx shy
        set core_pg $CFG(core_pg_nets)
        set shapes {}
        set pad_bumps {}
        set n_before $PF(fail)
        foreach b $CFG(bumps) {
            lassign $b name x y role net
            if {$role eq "none"} { set net "unassigned bump $name" }
            lappend shapes [list $net [pf_box [expr {$x - $half}] [expr {$y - $half}] [expr {$x + $half}] [expr {$y + $half}]] "bump $name"]
            if {$role eq "pad"} { lappend pad_bumps [list $name $x $y $net] }
            if {$role ne "mesh"} continue
            if {$x < $ml || $x > $die_w - $mr || $y < $mb || $y > $die_h - $mt} {
                pf_fail "mesh bump $name ($net) at ($x $y) is outside the core, where there is no $TECH(ap_below_layer) mesh to tie it to"
            }
            foreach {dir w off} $TECH(ap_pg_stripes) {
                set hw [expr {$w / 2.0}]
                if {$dir eq "h"} {
                    lappend shapes [list $net [pf_box [expr {$x - $shx}] [expr {$y + $off - $hw}] [expr {$x + $shx}] [expr {$y + $off + $hw}]] "stripe of bump $name"]
                } else {
                    lappend shapes [list $net [pf_box [expr {$x + $off - $hw}] [expr {$y - $shy}] [expr {$x + $off + $hw}] [expr {$y + $shy}]] "stripe of bump $name"]
                }
            }
        }
        array unset tied
        array set tied {}
        foreach tie $CFG(ap_ties) {
            lassign $tie net w x1 y1 x2 y2
            set hw [expr {$w / 2.0}]
            if {$x1 == $x2} {
                set box [pf_box [expr {$x1 - $hw}] $y1 [expr {$x1 + $hw}] $y2]
            } elseif {$y1 == $y2} {
                set box [pf_box $x1 [expr {$y1 - $hw}] $x2 [expr {$y1 + $hw}]]
            } else {
                pf_fail "AP strap {$tie} is neither horizontal nor vertical"
                continue
            }
            set on_bump {}
            set on_mesh 0
            foreach sh $shapes {
                lassign $sh snet sbox what
                if {$snet ne $net || [pf_gap $box $sbox] > 1e-6} continue
                if {[string match "stripe of *" $what]} {
                    set on_mesh 1
                } else {
                    foreach pb $pad_bumps {
                        if {"bump [lindex $pb 0]" eq $what} { lappend on_bump [lindex $pb 0] }
                    }
                }
            }
            if {[llength $on_bump] == 0} { pf_fail "AP strap {$tie} does not start on a pad-ring $net bump" }
            if {!$on_mesh} { pf_fail "AP strap {$tie} does not reach an AP stripe of a $net mesh bump" }
            foreach n $on_bump { set tied($n) 1 }
            lappend shapes [list $net $box "strap {$tie}"]
        }
        foreach net $core_pg {
            set n 0
            set t 0
            foreach pb $pad_bumps {
                if {[lindex $pb 3] ne $net} continue
                incr n
                if {[info exists tied([lindex $pb 0])]} { incr t }
            }
            if {$n > 0 && $t == 0} {
                pf_fail "$n $net bumps are routed to the pad ring but no AP strap in CFG(ap_ties) joins them to the core mesh"
            } elseif {$n > 0} {
                pf_info "$net: $t of $n pad-ring bumps are strapped to the core mesh"
            }
        }
        set supply_at {}
        foreach rec $pad_recs {
            lassign $rec side kind name pos w
            set c [expr {$pos + $w / 2.0}]
            switch -- $side {
                bottom { set px $c; set py $depth }
                top    { set px $c; set py [expr {$die_h - $depth}] }
                left   { set px $depth; set py $c }
                right  { set px [expr {$die_w - $depth}]; set py $c }
            }
            if {$kind ne "signal"} {
                lappend supply_at [list $name $kind $px $py]
                continue
            }
            foreach pb $pad_bumps {
                lassign $pb bname bx by bnet
                if {$bnet ne $name} continue
                if {$side in {bottom top}} {
                    set along [expr {abs($bx - $px)}]
                    set away  [expr {abs($by - $py)}]
                    set box [pf_box [expr {$bx - $rw}] $by [expr {$bx + $rw}] $py]
                    set want [expr {round(($bx - $w / 2.0) / $gx) * $gx}]
                } else {
                    set along [expr {abs($by - $py)}]
                    set away  [expr {abs($bx - $px)}]
                    set box [pf_box $bx [expr {$by - $rw}] $px [expr {$by + $rw}]]
                    set want [expr {round(($by - $w / 2.0) / $gy) * $gy}]
                }
                if {$along > 1.0} {
                    pf_fail [format "pad %s (%s) is %.3f off the centre of its bump %s; position %.3f would centre it" $name $side $along $bname $want]
                } elseif {$away > $reach} {
                    pf_fail [format "pad %s (%s): its bump %s is %.1f from the pad, further than the first two bump rings" $name $side $bname $away]
                } else {
                    lappend shapes [list $name $box "AP route of $name"]
                }
            }
        }
        foreach {kind net} [list core [lindex $CFG(power_nets) 0] post $TECH(io_post_net)] {
            array unset fed
            array set fed {}
            set n_pads 0
            foreach sp $supply_at {
                if {[lindex $sp 1] eq $kind} { incr n_pads }
            }
            foreach pb $pad_bumps {
                lassign $pb bname bx by bnet
                if {$bnet ne $net} continue
                set best ""
                set bd 1e30
                foreach sp $supply_at {
                    lassign $sp pname pkind px py
                    if {$pkind ne $kind} continue
                    set d [expr {hypot($bx - $px, $by - $py)}]
                    if {$d < $bd} {
                        set bd $d
                        set best $pname
                    }
                }
                if {$best eq "" || $bd > $reach} {
                    pf_fail "$net bump $bname has no $kind supply pad within [format %.0f $reach] um"
                } else {
                    set fed($best) $bname
                }
            }
            foreach sp $supply_at {
                lassign $sp pname pkind px py
                if {$pkind eq $kind && ![info exists fed($pname)]} {
                    pf_fail "supply pad $pname ($kind) is not the nearest $kind pad of any $net bump: it would get no AP route of its own"
                }
            }
            if {$n_pads} { pf_info "$n_pads $kind supply pads, each the nearest one of a $net bump" }
        }
        set close {}
        set n [llength $shapes]
        for {set i 0} {$i < $n} {incr i} {
            lassign [lindex $shapes $i] anet abox awhat
            for {set j [expr {$i + 1}]} {$j < $n} {incr j} {
                lassign [lindex $shapes $j] bnet bbox bwhat
                if {$anet eq $bnet} continue
                set g [pf_gap $abox $bbox]
                if {$g < $space - 1e-6} {
                    lappend close [format "%s (%s) and %s (%s): %.3f" $awhat $anet $bwhat $bnet $g]
                }
            }
        }
        foreach c [lrange $close 0 9] {
            pf_fail "$TECH(ap_layer) shapes of different nets closer than $space um: $c"
        }
        if {[llength $close] > 10} {
            pf_fail "[expr {[llength $close] - 10}] more $TECH(ap_layer) shape pairs closer than $space um"
        }
        if {$PF(fail) == $n_before} {
            pf_ok "$TECH(ap_layer) plan: [llength $shapes] bump, stripe, strap and straight signal-route shapes, different nets at least $space um apart; [llength $CFG(ap_ties)] straps each join a pad-ring bump to a mesh bump; the routes of the supply bumps are not modelled"
        }
    }
}

if {$TECH(lab_common_enable) && [file readable $TECH(lab_common_file)]} {
    pf_head "TSMC Lab common settings ([file tail $TECH(lab_common_file)])"
    set fh [open $TECH(lab_common_file) r]
    set text [read $fh]
    close $fh
    set defined {}
    foreach {m name} [regexp -all -inline -line {^\s*set\s+([A-Za-z_][A-Za-z0-9_:]*)} $text] { lappend defined $name }
    foreach {m name} [regexp -all -inline {foreach\s+([A-Za-z_][A-Za-z0-9_]*)} $text] { lappend defined $name }
    set used {}
    foreach {m name} [regexp -all -inline {\$\{?([A-Za-z_][A-Za-z0-9_:]*)} $text] {
        if {[lsearch -exact $used $name] < 0} { lappend used $name }
    }
    set external {}
    foreach name $used {
        if {[lsearch -exact $defined $name] < 0 && ![string match "env*" $name] && ![string match "::*" $name]} {
            lappend external $name
        }
    }
    set cmds {}
    foreach line [split $text "\n"] {
        set line [string trim $line]
        if {$line eq "" || [string index $line 0] eq "#"} continue
        set c [lindex [split $line] 0]
        if {[lsearch -exact $cmds $c] < 0} { lappend cmds $c }
    }
    pf_info "commands used: $cmds"
    if {[llength $external]} {
        pf_fail "the file reads variables it does not set: $external. Define them before the run, or set PNR_LAB_COMMON=0 and port the settings by hand"
    } else {
        pf_ok "the file is self-contained (no external variables)"
    }
} elseif {!$TECH(lab_common_enable)} {
    pf_warn "PNR_LAB_COMMON=0: the TSMC N16 place/route settings are not applied"
}

puts ""
if {$PF(fail)} {
    puts "preflight: FAIL ($PF(fail) failures, $PF(warn) warnings)"
    exit 1
}
puts "preflight: PASS ($PF(warn) warnings)"
exit 0
