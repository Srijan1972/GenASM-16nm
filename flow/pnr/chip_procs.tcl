proc chip_legacy {cmd} {
    gf_log "legacy: $cmd"
    eval_legacy $cmd
}

proc chip_fmt {v} {
    return [format %.3f $v]
}

proc chip_rect {x1 y1 x2 y2} {
    return [list [chip_fmt $x1] [chip_fmt $y1] [chip_fmt $x2] [chip_fmt $y2]]
}

proc chip_core_nets {} {
    return $::CFG(core_pg_nets)
}

proc chip_plain {name} {
    return [string map {\\ ""} [lindex $name 0]]
}

proc chip_net {name} {
    set obj {}
    catch {set obj [get_db nets $name]}
    if {[llength $obj] == 1} {
        return $obj
    }
    set obj {}
    catch {set obj [get_db nets [string map {[ \\[ ] \\]} $name]]}
    if {[llength $obj] == 1} {
        return $obj
    }
    foreach port [get_db ports] {
        if {[chip_plain [get_db $port .name]] eq $name} {
            set obj {}
            catch {set obj [get_db $port .net]}
            if {[llength $obj] == 1} {
                return $obj
            }
        }
    }
    return {}
}

proc chip_port_pad {port} {
    global TECH
    set hits {}
    foreach inst [get_db insts -if ".base_cell.name == $TECH(io_signal_cell)_*"] {
        foreach net [get_db [get_db $inst .pins -if {.base_name == PAD}] .net.name] {
            if {[chip_plain [list $net]] eq $port} {
                lappend hits $inst
                break
            }
        }
    }
    if {[llength $hits] != 1} {
        gf_die "expected one $TECH(io_signal_cell) pad with its PAD pin on port $port, found [llength $hits]"
    }
    return [lindex $hits 0]
}

proc chip_new_inst {name cell} {
    gf_try \
        [list create_inst -physical -base_cell $cell -name $name] \
        [list eval_legacy "addInst -physical -cell $cell -inst $name"] \
        [list eval_legacy "addInst -cell $cell -inst $name"]
    if {[llength [get_db insts $name]] != 1} {
        gf_die "instance $name ($cell) was not created"
    }
}

proc chip_place {name x y orient} {
    place_inst $name [chip_fmt $x] [chip_fmt $y] $orient
    set_db [get_db insts $name] .place_status fixed
}

proc chip_pad_rect {side pos w} {
    global TECH CFG
    lassign $CFG(fp_die) dw dh
    set d $TECH(io_pad_depth)
    switch -- $side {
        bottom { return [list $pos 0.0 [expr {$pos + $w}] $d] }
        top    { return [list $pos [expr {$dh - $d}] [expr {$pos + $w}] $dh] }
        left   { return [list 0.0 $pos $d [expr {$pos + $w}]] }
        right  { return [list [expr {$dw - $d}] $pos $dw [expr {$pos + $w}]] }
    }
    gf_die "unknown pad side '$side'"
}

proc chip_io {} {
    global TECH CFG

    lassign $CFG(fp_die) dw dh
    set d $TECH(io_pad_depth)
    set c $TECH(io_corner_size)

    gf_soft {eval_legacy unfixAllIos}

    set placed {}
    foreach pad $CFG(io_pads) {
        lassign $pad side kind name pos
        lassign [dict get $TECH(io_side) $side] suffix o_sig o_post o_fill
        switch -- $kind {
            signal {
                set inst [chip_port_pad $name]
                set cell [get_db $inst .base_cell.name]
                if {$cell ne "$TECH(io_signal_cell)$suffix"} {
                    set param H_[string toupper $name]
                    if {[regexp {^(.+)\[(\d+)\]$} $name -> base bit]} {
                        set param "bit $bit of H_[string toupper $base]"
                    }
                    gf_die "the pad of port $name is a $cell, but the $side side takes $TECH(io_signal_cell)$suffix: move it in CFG(io_pads) or change $param in the RTL"
                }
                set iname [get_db $inst .name]
                set orient $o_sig
            }
            core {
                set iname $name
                chip_new_inst $iname $TECH(io_core_cell)$suffix
                set orient $o_sig
            }
            post {
                set iname $name
                chip_new_inst $iname $TECH(io_post_cell)$suffix
                set orient $o_post
            }
            default {
                gf_die "CFG(io_pads): unknown pad kind '$kind' for $name"
            }
        }
        lassign [chip_pad_rect $side $pos 0.0] x y
        chip_place $iname $x $y $orient
        lappend placed [list $iname $side $pos $kind]
    }

    foreach {key orient} $TECH(io_corner_orient) {
        set iname pad_corner_$key
        chip_new_inst $iname $TECH(io_corner_cell)
        switch -- $key {
            bl { chip_place $iname 0.0 0.0 $orient }
            br { chip_place $iname [expr {$dw - $c}] 0.0 $orient }
            tr { chip_place $iname [expr {$dw - $c}] [expr {$dh - $c}] $orient }
            tl { chip_place $iname 0.0 [expr {$dh - $c}] $orient }
        }
    }
    pnr_connect_pg

    set bad {}
    foreach p $placed {
        lassign $p iname side pos kind
        lassign [pnr_rect [get_db [get_db insts $iname] .bbox]] x1 y1 x2 y2
        set w [expr {$side in {bottom top} ? $x2 - $x1 : $y2 - $y1}]
        lassign [chip_pad_rect $side $pos $w] ex1 ey1 ex2 ey2
        if {abs($x1 - $ex1) > 0.002 || abs($y1 - $ey1) > 0.002 || abs($x2 - $ex2) > 0.002 || abs($y2 - $ey2) > 0.002} {
            lappend bad "$iname at ($x1 $y1 $x2 $y2), expected ([chip_rect $ex1 $ey1 $ex2 $ey2])"
        }
        gf_note "pad_[file tail $iname]_$side" "$kind [get_db [get_db insts $iname] .base_cell.name] at [chip_rect $x1 $y1 $x2 $y2] [get_db [get_db insts $iname] .orient]"
    }
    gf_gate io_pads_placed [expr {[llength $bad] == 0}] "[llength $placed] pads and 4 corners; misplaced: [join $bad {; }]"

    set fw $TECH(io_corner_filler_width)
    set off {}
    foreach {key orient} $TECH(io_corner_filler_orient) {
        set iname pad_cfill_$key
        chip_new_inst $iname $TECH(io_corner_filler)
        set x [expr {[string index $key 1] eq "l" ? 0.0 : $dw - $d}]
        set y [expr {[string index $key 0] eq "b" ? $c : $dh - $c - $fw}]
        chip_place $iname $x $y $orient
        lassign [pnr_rect [get_db [get_db insts $iname] .bbox]] x1 y1 x2 y2
        if {abs($x1 - $x) > 0.002 || abs($y1 - $y) > 0.002 || abs($x2 - $x - $d) > 0.002 || abs($y2 - $y - $fw) > 0.002} {
            lappend off "$iname at ($x1 $y1 $x2 $y2)"
        }
        gf_note "pad_cfill_$key" "$TECH(io_corner_filler) at [chip_rect $x1 $y1 $x2 $y2] [get_db [get_db insts $iname] .orient]"
    }
    gf_gate io_corner_fillers [expr {[llength $off] == 0}] "one $TECH(io_corner_filler) against each corner in the left and right columns, turned so the same cell edge faces every corner; misplaced: [join $off {; }]"
    pnr_connect_pg

    set n_before [llength [get_db insts]]
    foreach {side spec} $TECH(io_side) {
        lassign $spec suffix o_sig o_post o_fill
        add_io_fillers -cells $TECH(io_filler_cells) -prefix IOFILL_$side -side $side -filler_orient $o_fill
    }
    set n_fill [expr {[llength [get_db insts]] - $n_before}]
    gf_gate io_fillers [expr {$n_fill > 0}] "$n_fill pad filler cells"
    pnr_connect_pg
}

proc chip_bump_names {role} {
    set out {}
    foreach b $::CFG(bumps) {
        lassign $b name x y r net
        if {$r eq $role} {
            lappend out $name
        }
    }
    return $out
}

proc chip_bumps {} {
    global TECH CFG

    set p $TECH(bump_pitch)
    set h [expr {$TECH(bump_size) / 2.0}]
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        create_bump -cell $TECH(bump_cell) -location [list $x $y] -location_type cell_center \
            -pitch [list $p $p] -pattern_array {1 1} -name_format $name
    }
    set have [get_db bumps .name]
    set missing {}
    foreach b $CFG(bumps) {
        if {[lsearch -exact $have [lindex $b 0]] < 0} {
            lappend missing [lindex $b 0]
        }
    }
    if {[llength $missing]} {
        gf_die "bumps not found under their names after create_bump: $missing. Names in the design: $have"
    }
    gf_gate bumps_created [expr {[llength $have] == [llength $CFG(bumps)]}] "[llength $have] bumps, [llength $CFG(bumps)] expected"

    set off {}
    set unread 0
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        if {[catch {lassign [pnr_rect [get_db [get_db bumps $name] .bbox]] x1 y1 x2 y2}]} {
            incr unread
            continue
        }
        set cx [expr {($x1 + $x2) / 2.0}]
        set cy [expr {($y1 + $y2) / 2.0}]
        if {abs($cx - $x) > 0.002 || abs($cy - $y) > 0.002} {
            lappend off "$name centre ([chip_fmt $cx] [chip_fmt $cy]), expected ($x $y)"
        }
    }
    if {$unread} {
        gf_warn "could not read the bounding box of $unread bumps to confirm their positions; check them in the GUI against CFG(bumps)"
    } else {
        gf_gate bump_positions [expr {[llength $off] == 0}] "[llength $CFG(bumps)] bump centres checked; off: [join $off {; }]"
    }

    set pg [pnr_pg_nets]
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        switch -- $role {
            pad {
                assign_signal_to_bump -net $net -bumps $name
            }
            mesh {
                if {[lsearch -exact $pg $net] < 0} {
                    gf_die "bump $name: mesh bumps take a power or ground net, not '$net'"
                }
                assign_pg_bumps -nets $net -bumps $name
            }
        }
        chip_legacy "createRouteBlk -cutLayer $TECH(bump_rv_layer) -box {[chip_rect [expr {$x - $h}] [expr {$y - $h}] [expr {$x + $h}] [expr {$y + $h}]]}"
    }
    gf_note bumps "[llength [chip_bump_names pad]] routed to pads, [llength [chip_bump_names mesh]] on the power mesh, [llength [chip_bump_names none]] unassigned"
}

proc chip_ap_wires {net} {
    global TECH
    set n 0
    set obj [chip_net $net]
    if {[llength $obj] != 1} {
        gf_die "net $net (CFG(bumps)) was not found in the design, by its name or through its port"
    }
    foreach attr {.special_wires .wires} {
        catch {
            foreach w [get_db $obj $attr] {
                if {[get_db $w .layer.name] eq $TECH(ap_layer)} {
                    incr n
                }
            }
        }
    }
    return $n
}

proc chip_ap_report {file} {
    global TECH CFG
    set fh [open $file w]
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        puts $fh "bump $name $role $net $x $y"
    }
    array set seen {}
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        if {$net eq "-" || [info exists seen($net)]} continue
        set seen($net) 1
        set obj [chip_net $net]
        if {[llength $obj] != 1} {
            puts $fh "net $net not found"
            continue
        }
        foreach attr {.special_wires .wires} {
            catch {
                foreach w [get_db $obj $attr] {
                    if {[get_db $w .layer.name] ne $TECH(ap_layer)} continue
                    set shape ""
                    catch {set shape [get_db $w .shape]}
                    puts $fh "wire $net [chip_rect {*}[pnr_rect [get_db $w .rect]]] width [get_db $w .width] $shape"
                }
            }
        }
    }
    close $fh
}

proc chip_ap_signal {} {
    global TECH CFG

    set sel [chip_bump_names pad]
    chip_legacy "setFlipChipMode -route_style $TECH(ap_route_style) -routeWidth $TECH(ap_route_width) -layerChangeTopLayer $TECH(ap_layer) -layerChangeBotLayer $TECH(ap_layer) -connectPowerCellToBump true"
    chip_legacy "select_bump -bumps {$sel}"
    chip_legacy "fcroute -type signal -selected_bump"
    chip_legacy deselectAll

    set pg [pnr_pg_nets]
    set unrouted {}
    array set seen {}
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        if {$role ne "pad" || [info exists seen($net)]} continue
        set seen($net) 1
        set n [chip_ap_wires $net]
        if {$n == 0} {
            lappend unrouted $net
        }
        if {[lsearch -exact $pg $net] >= 0} {
            gf_note "ap_route_$net" "$n wires on $TECH(ap_layer)"
        }
    }
    gf_gate ap_routes [expr {[llength $unrouted] == 0}] "[array size seen] nets routed from bumps to pads on $TECH(ap_layer); without a wire: $unrouted"
    gf_soft {chip_ap_report reports/floorplan/ap_routes.rpt}
    gf_soft {check_io_to_bump_connectivity > reports/floorplan/io_to_bump.rpt}
}

proc chip_port_nets {} {
    set n 0
    foreach name [get_db ports .name] {
        set port [chip_plain [list $name]]
        set net [chip_net $port]
        if {[llength $net] != 1} {
            gf_die "port $port has no net of the same name"
        }
        gf_try [list set_db $net .skip_routing true] [list eval_legacy "setAttribute -skip_routing true -net {$port}"]
        gf_try [list set_db $net .dont_touch true] [list eval_legacy "set_dont_touch \[get_nets {$port}\]"]
        incr n
    }
    gf_note port_nets "$n pad nets set to dont_touch and skip_routing"
}

proc chip_pll_box {} {
    global TECH CFG
    set inst [get_db insts $CFG(pll_inst)]
    if {[llength $inst] != 1} {
        gf_die "PLL instance $CFG(pll_inst) not found"
    }
    set orient [string tolower [get_db $inst .orient]]
    if {$orient ne $TECH(pll_orient)} {
        gf_die "the PLL is placed $orient; the supply hookup in TECH(pll_pg_*) is written for $TECH(pll_orient)"
    }
    return [pnr_rect [get_db $inst .bbox]]
}

proc chip_pg_mesh {rows} {
    global TECH CFG

    lassign [pnr_rect [get_db designs .core_bbox]] cx1 cy1 cx2 cy2
    set core [chip_rect $cx1 $cy1 $cx2 $cy2]
    lassign [chip_pll_box] px1 py1 px2 py2
    lassign $TECH(pll_halo) hx hy
    set block [chip_rect [expr {$px1 - $hx}] [expr {$py1 - $hy}] [expr {$px2 + $hx}] [expr {$py2 + $hy}]]

    foreach row $rows {
        lassign $row layer width pitch ref netoffs via_bottom via_top
        set dir [pnr_layer_dir $layer]
        set_db add_stripes_stacked_via_bottom_layer $via_bottom
        set_db add_stripes_stacked_via_top_layer $via_top
        set edge [expr {$dir eq "vertical" ? $cx1 : $cy1}]
        set pll_edge [expr {$dir eq "vertical" ? $px1 : $py1}]
        foreach {net off} $netoffs {
            if {$ref eq "pll"} {
                set off [expr {fmod($pll_edge + $off - $edge, $pitch)}]
                if {$off < 0} {
                    set off [expr {$off + $pitch}]
                }
            } elseif {$ref ne "core"} {
                gf_die "chip PG mesh layer $layer: reference '$ref' is not core or pll"
            }
            set off [chip_fmt $off]
            set cmd [list add_stripes -nets $net -layer $layer -direction $dir -width $width \
                -set_to_set_distance $pitch -start_offset $off -area $core -create_pins 0]
            if {$ref eq "core"} {
                lappend cmd -area_blockage [list $block]
            }
            {*}$cmd
            gf_note "pg_mesh_${layer}_$net" "$dir width $width pitch $pitch offset $off from the core edge, vias $via_bottom to $via_top[expr {$ref eq "core" ? ", not over the PLL" : ", phase fixed to the PLL"}]"
        }
    }
}

proc chip_drc_ignored {file} {
    global TECH CFG
    lassign [chip_pll_box] px py px2 py2
    lassign $TECH(pll_pg_via_strip) sx1 sy1 sx2 sy2
    set x1 [expr {$px + $sx1 - 0.01}]
    set y1 [expr {$py + $sy1 - 0.01}]
    set x2 [expr {$px + $sx2 + 0.01}]
    set y2 [expr {$py + $sy2 + 0.01}]
    set total 0
    set ignored 0
    set head ""
    set num {\(\s*([-0-9.]+),\s*([-0-9.]+)\s*\)\s*\(\s*([-0-9.]+),\s*([-0-9.]+)\s*\)}
    foreach line [split [pnr_file_text $file] "\n"] {
        if {[regexp {^[A-Za-z_]+\s*:\s*\(} $line] && ![string match "Bounds*" $line]} {
            set head $line
            incr total
            continue
        }
        if {$head ne "" && [regexp "^Bounds\\s*:\\s*$num" $line -> a b c d]} {
            set forced [expr {[string match "*Blockage of Cell $CFG(pll_inst) *" $head] || [string match "*in Via Master Definition*" $head]}]
            if {$forced && $a >= $x1 && $b >= $y1 && $c <= $x2 && $d <= $y2} {
                incr ignored
            }
            set head ""
        }
    }
    return [list $total $ignored]
}

proc chip_stripes {layer} {
    set out {}
    foreach net [chip_core_nets] {
        foreach w [get_db [get_db nets $net] .special_wires] {
            if {[get_db $w .layer.name] eq $layer} {
                lappend out [pnr_rect [get_db $w .rect]]
            }
        }
    }
    return $out
}

proc chip_line_hits {rects x1 y1 x2 y2} {
    set hits {}
    foreach r $rects {
        lassign $r a b c d
        if {$a <= $x2 && $c >= $x1 && $b <= $y2 && $d >= $y1} {
            lappend hits [chip_rect $a $b $c $d]
        }
    }
    return $hits
}

proc chip_strip_vias {file box} {
    global TECH
    lassign $box x1 y1 x2 y2
    set nets [pnr_pg_nets]
    file delete -force $file
    set script "set _f \[open $file w\]; foreach _n {$nets} { foreach _o \[dbGet -e top.nets.name \$_n -p\] { foreach _v \[dbGet -e \$_o.sVias\] { puts \$_f \"\$_n \[dbGet \$_v.via.name\] \[dbGet \$_v.via.cutLayer.name\] \[dbGet \$_v.pt\]\" } } }; close \$_f"
    eval_legacy $script
    if {![file exists $file]} {
        error "the via list $file was not written"
    }
    set out [dict create]
    foreach {cut to} $TECH(pll_pg_via_swaps) {
        dict set out $cut {}
    }
    set lines 0
    foreach line [split [pnr_file_text $file] "\n"] {
        if {![regexp {^(\S+)\s+(\S+)\s+(\S+)\s+\{?\s*([-0-9.]+)\s+([-0-9.]+)} $line -> net name cut x y]} continue
        incr lines
        if {![dict exists $out $cut]} continue
        if {$x < $x1 - 0.01 || $x > $x2 + 0.01 || $y < $y1 - 0.01 || $y > $y2 + 0.01} continue
        set cur [dict get $out $cut]
        dict incr cur $name
        dict set out $cut $cur
    }
    if {$lines == 0} {
        error "no via could be read from $file"
    }
    return $out
}

proc chip_pll_pg {} {
    global TECH CFG

    lassign [chip_pll_box] px py px2 py2
    set want {}
    foreach {net rel} $TECH(pll_pg_bumps) {
        lassign $rel rx ry
        lappend want "$net [chip_fmt [expr {$px + $rx}]] [chip_fmt [expr {$py + $ry}]]"
    }
    set have {}
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        if {$role eq "mesh"} {
            lappend have "$net [chip_fmt $x] [chip_fmt $y]"
        }
    }
    set missing {}
    foreach w $want {
        if {[lsearch -exact $have $w] < 0} {
            lappend missing $w
        }
    }
    gf_gate pll_bumps [expr {[llength $missing] == 0}] "[llength $want] PLL supply bumps where TECH(pll_pg_bumps) puts them relative to the PLL; missing: [join $missing {; }]"

    lassign $TECH(pll_pg_via_layers) h_layer bottom_layer
    set v_layer $TECH(ap_below_layer)
    set readable 1
    if {[catch {
        set v_rects [chip_stripes $v_layer]
        set h_rects [chip_stripes $h_layer]
    } err]} {
        set readable 0
        gf_warn "could not read the mesh stripe positions ([lindex [split $err "\n"] 0]); the PLL supply islands are cut without checking that their borders fall between stripes"
    }

    foreach {net outer inner} $TECH(pll_pg_islands) {
        lassign $outer ox1 oy1 ox2 oy2
        lassign $inner ix1 iy1 ix2 iy2
        set mx1 [expr {$px + ($ox1 + $ix1) / 2.0}]
        set my1 [expr {$py + ($oy1 + $iy1) / 2.0}]
        set mx2 [expr {$px + ($ox2 + $ix2) / 2.0}]
        set my2 [expr {$py + ($oy2 + $iy2) / 2.0}]
        if {$readable} {
            set hits {}
            foreach x [list $mx1 $mx2] {
                foreach r [chip_line_hits $v_rects $x $my1 $x $my2] {
                    lappend hits "$v_layer stripe $r on the border x=[chip_fmt $x]"
                }
            }
            foreach y [list $my1 $my2] {
                foreach r [chip_line_hits $h_rects $mx1 $y $mx2 $y] {
                    lappend hits "$h_layer stripe $r on the border y=[chip_fmt $y]"
                }
            }
            if {[llength $hits]} {
                gf_die "the $net island border runs through mesh stripes instead of between them, which would short $net to the core supplies: [join [lrange $hits 0 5] {; }]. The stripe phase in TECH(chip_pg_mesh_top) and the boxes in TECH(pll_pg_islands) have to agree"
            }
            gf_note "pll_island_${net}_border" "falls between the $v_layer and $h_layer stripes ([llength $v_rects] and [llength $h_rects] stripes checked)"
        }
        chip_legacy "editCutWire -box {[chip_rect [expr {$px + $ox1}] [expr {$py + $oy1}] [expr {$px + $ox2}] [expr {$py + $oy2}]]}"
        chip_legacy "editCutWire -box {[chip_rect [expr {$px + $ix1}] [expr {$py + $iy1}] [expr {$px + $ix2}] [expr {$py + $iy2}]]}"
        chip_legacy deselectAll
        foreach line [list \
                [chip_rect $mx1 $my1 $mx1 $my2] [chip_rect $mx2 $my1 $mx2 $my2] \
                [chip_rect $mx1 $my1 $mx2 $my1] [chip_rect $mx1 $my2 $mx2 $my2]] {
            chip_legacy "select_obj \[dbQuery -objType sWire -areas {$line}\]"
        }
        chip_legacy "editDelete -selected"
        set box [chip_rect $mx1 $my1 $mx2 $my2]
        chip_legacy "select_obj \[dbQuery -objType sWire -areas {$box}\]"
        chip_legacy "select_obj \[dbQuery -objType sViaInst -areas {$box}\]"
        chip_legacy "editChangeNet -to $net"
        chip_legacy deselectAll
        set n 0
        gf_soft {set n [llength [get_db [get_db nets $net] .special_wires]]}
        gf_gate "pll_island_$net" [expr {$n > 0}] "$n mesh wires inside $box now on $net"
    }

    lassign $TECH(pll_pg_via_strip) sx1 sy1 sx2 sy2
    set top $h_layer
    set bottom $bottom_layer
    set strip [chip_rect [expr {$px + $sx1}] [expr {$py + $sy1}] [expr {$px + $sx2}] [expr {$py + $sy2}]]
    chip_legacy "setViaGenMode -ignore_DRC 1"
    chip_legacy "editPowerVia -add_vias 1 -top_layer $top -bottom_layer $bottom -area {$strip}"
    chip_legacy "setViaGenMode -ignore_DRC 0"
    set box [list [expr {$px + $sx1}] [expr {$py + $sy1}] [expr {$px + $sx2}] [expr {$py + $sy2}]]
    set dump reports/power/pll_vias_before.txt
    if {[catch {set found [chip_strip_vias $dump $box]} err]} {
        gf_warn "could not list the vias on the PLL supply pins ([lindex [split $err "\n"] 0]); swapping by the names in TECH(pll_pg_via_swap_names) instead"
        foreach {from to} $TECH(pll_pg_via_swap_names) {
            gf_soft [list chip_legacy "editChangeVia -from $from -to $to"]
            chip_legacy deselectAll
        }
    } else {
        set swapped {}
        foreach {cut to} $TECH(pll_pg_via_swaps) {
            foreach {name n} [dict get $found $cut] {
                if {$name eq $to} continue
                chip_legacy "editChangeVia -from $name -to $to"
                chip_legacy deselectAll
                lappend swapped "$name x$n -> $to"
            }
        }
        set left {}
        set after [chip_strip_vias reports/power/pll_vias_after.txt $box]
        foreach {cut to} $TECH(pll_pg_via_swaps) {
            foreach {name n} [dict get $after $cut] {
                if {$name ne $to} {
                    lappend left "$name x$n on $cut"
                }
            }
        }
        gf_gate pll_via_swap [expr {[llength $swapped] > 0 && [llength $left] == 0}] "generated vias on the PLL supply pins replaced: [join $swapped {, }]; still generated: [join $left {, }]"
    }
    gf_note pll_supply_vias "$top to $bottom inside $strip"
}

proc chip_ap_pg {} {
    global TECH CFG

    lassign $TECH(ap_pg_half) hx hy
    set n 0
    foreach b $CFG(bumps) {
        lassign $b name x y role net
        if {$role ne "mesh"} continue
        foreach {dir w off} $TECH(ap_pg_stripes) {
            if {$dir eq "h"} {
                set seg [chip_rect [expr {$x - $hx}] [expr {$y + $off}] [expr {$x + $hx}] [expr {$y + $off}]]
            } else {
                set seg [chip_rect [expr {$x + $off}] [expr {$y - $hy}] [expr {$x + $off}] [expr {$y + $hy}]]
            }
            chip_legacy "add_shape -shape STRIPE -layer $TECH(ap_layer) -net $net -width $w -pathSeg {$seg}"
        }
        incr n
    }
    set ties 0
    foreach tie $CFG(ap_ties) {
        lassign $tie net w x1 y1 x2 y2
        chip_legacy "add_shape -shape STRIPE -layer $TECH(ap_layer) -net $net -width $w -pathSeg {[chip_rect $x1 $y1 $x2 $y2]}"
        incr ties
    }
    chip_legacy "editPowerVia -add_vias 1 -top_layer $TECH(ap_layer) -bottom_layer $TECH(ap_below_layer) -skip_via_on_pin {pad block cover standardcell physicalpin}"
    gf_note ap_pg "$n bumps tied to the $TECH(ap_below_layer) mesh with $TECH(ap_layer) stripes and vias; $ties straps join the pad ring's supply bumps to core supply bumps"
    gf_soft {chip_ap_report reports/power/ap_shapes.rpt}
}
