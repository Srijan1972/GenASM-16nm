proc gf_lef_macros {file names} {
    if {![file readable $file]} {
        gf_die "LEF not readable: $file"
    }
    set out [dict create]
    set fh [open $file r]
    set cur ""
    set pin ""
    set use signal
    set bb {}
    set w 0
    set h 0
    array set n {left 0 right 0 bottom 0 top 0}
    while {[gets $fh line] >= 0} {
        set line [string trim $line]
        if {$cur eq ""} {
            if {[regexp {^MACRO\s+(\S+)} $line -> name]} {
                if {[lsearch -exact $names $name] >= 0} {
                    set cur $name
                    set pin ""
                    set w 0
                    set h 0
                    array set n {left 0 right 0 bottom 0 top 0}
                }
            }
            continue
        }
        if {$pin eq ""} {
            if {[regexp {^SIZE\s+([0-9.]+)\s+BY\s+([0-9.]+)} $line -> w h]} {
                continue
            }
            if {[regexp {^PIN\s+(\S+)} $line -> pin]} {
                set use signal
                set bb {}
                continue
            }
            if {$line eq "END $cur"} {
                if {$w <= 0 || $h <= 0} {
                    close $fh
                    gf_die "macro $cur in $file has no SIZE"
                }
                set side none
                set best 0
                foreach s {right left bottom top} {
                    if {$n($s) > $best} {
                        set best $n($s)
                        set side $s
                    }
                }
                set total [expr {$n(left) + $n(right) + $n(bottom) + $n(top)}]
                dict set out $cur [list $w $h $side $best $total]
                set cur ""
                if {[dict size $out] == [llength $names]} break
            }
            continue
        }
        if {[regexp {^USE\s+(\S+)} $line -> u]} {
            set use [string tolower $u]
            continue
        }
        if {[regexp {^RECT\s+(?:MASK\s+\d+\s+)?(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)} $line -> x1 y1 x2 y2]} {
            if {[llength $bb] == 0} {
                set bb [list $x1 $y1 $x2 $y2]
            } else {
                lassign $bb a b c d
                set bb [list [expr {min($a,$x1)}] [expr {min($b,$y1)}] [expr {max($c,$x2)}] [expr {max($d,$y2)}]]
            }
            continue
        }
        if {$line eq "END $pin"} {
            if {$use ni {power ground} && [llength $bb] == 4 && $w > 0 && $h > 0} {
                lassign $bb x1 y1 x2 y2
                set cx [expr {($x1 + $x2) / 2.0}]
                set cy [expr {($y1 + $y2) / 2.0}]
                set side left
                set dist $cx
                foreach {s dd} [list right [expr {$w - $cx}] bottom $cy top [expr {$h - $cy}]] {
                    if {$dd < $dist} {
                        set dist $dd
                        set side $s
                    }
                }
                incr n($side)
            }
            set pin ""
        }
    }
    close $fh
    foreach name $names {
        if {![dict exists $out $name]} {
            gf_die "macro $name not found in $file"
        }
    }
    return $out
}

proc gf_fp_units {value grid} {
    return [expr {int(ceil($value / double($grid) - 1e-6))}]
}

proc gf_fp_um {units grid_nm} {
    return [format %.3f [expr {$units * $grid_nm / 1000.0}]]
}

proc gf_fp_orient {pin_side face} {
    if {$pin_side ni {left right}} {
        return r0
    }
    if {$pin_side eq $face} {
        return r0
    }
    return my
}

proc gf_fp_pair_x {x0 k w chan back} {
    return [expr {$x0 + ($k / 2) * (2 * $w + $chan + $back) + ($k % 2 ? $w + $chan : 0)}]
}

# Tile order: the (row, column) of tiles 0 .. n-1 in the tile grid.
#   snake: row 0 left to right, row 1 right to left, and so on. The last tile ends up
#          (rows - 1) rows away from tile 0 when there are more than two rows.
#   ring:  a closed loop, so that every link of the cyclic PE array, the last tile -> tile 0
#          included, joins neighboring tiles: row 0 left to right, a snake over columns
#          1 .. cols-1 of rows 1 .. rows-1, then back down column 0. Needs an even row count.
#          With two rows, ring and snake are the same.
proc gf_fp_tile_order {order trows tcols} {
    set pos {}
    switch -- $order {
        snake {
            for {set t 0} {$t < $trows * $tcols} {incr t} {
                set r [expr {$t / $tcols}]
                set i [expr {$t % $tcols}]
                lappend pos [list $r [expr {$r % 2 ? $tcols - 1 - $i : $i}]]
            }
        }
        ring {
            if {$trows % 2 || $tcols < 2} {
                gf_die "floorplan study: tile order 'ring' needs an even number of tile rows and at least two columns ($tcols x $trows)"
            }
            for {set c 0} {$c < $tcols} {incr c} {
                lappend pos [list 0 $c]
            }
            for {set r 1} {$r < $trows} {incr r} {
                if {$r % 2} {
                    for {set c [expr {$tcols - 1}]} {$c >= 1} {incr c -1} { lappend pos [list $r $c] }
                } else {
                    for {set c 1} {$c < $tcols} {incr c} { lappend pos [list $r $c] }
                }
            }
            for {set r [expr {$trows - 1}]} {$r >= 1} {incr r -1} {
                lappend pos [list $r 0]
            }
        }
        default {
            gf_die "floorplan study: unknown tile order '$order' (snake|ring)"
        }
    }
    return $pos
}

proc gf_fp_study {arr table} {
    global PDK TECH CFG

    if {![dict exists $table $arr]} {
        gf_die "floorplan study: unknown arrangement '$arr'; defined: [dict keys $table]"
    }
    set p [dict get $table $arr]
    foreach key {style tile_cols tile_rows pin_chan service} {
        if {![dict exists $p $key]} {
            gf_die "floorplan study arrangement $arr: '$key' is missing"
        }
    }
    set style   [dict get $p style]
    set tcols   [dict get $p tile_cols]
    set trows   [dict get $p tile_rows]
    set service [dict get $p service]
    set order   [expr {[dict exists $p order] ? [dict get $p order] : "snake"}]
    set n_tiles $CFG(fp_study_tiles)
    set n_mems  $CFG(fp_study_mems)
    set n_banks $CFG(fp_study_banks)
    if {$tcols * $trows != $n_tiles} {
        gf_die "floorplan study arrangement $arr: $tcols x $trows tiles, the netlist has $n_tiles"
    }

    set sx_nm 90
    set sy_nm 576
    set sx [expr {$sx_nm / 1000.0}]
    set sy [expr {$sy_nm / 1000.0}]

    set ts1 $CFG(fp_study_tb_cell)
    set ts6 $CFG(fp_study_dc_cell)
    set pll $TECH(pll_cell)
    set srams [gf_lef_macros $PDK(sram_lef) [list $ts1 $ts6]]
    set plls  [gf_lef_macros $PDK(pll_lef) [list $pll]]
    lassign [dict get $srams $ts1] w1 h1 side1 on1 of1
    lassign [dict get $srams $ts6] w6 h6 side6 on6 of6
    lassign [dict get $plls $pll] wp hp sidep onp ofp

    set W1 [gf_fp_units $w1 $sx]
    set H1 [gf_fp_units $h1 $sy]
    set W6 [gf_fp_units $w6 $sx]
    set H6 [gf_fp_units $h6 $sy]
    set WP [gf_fp_units $wp $sx]
    set HP [gf_fp_units $hp $sy]

    set halo $CFG(macro_halo)
    lassign $TECH(pll_halo) pll_hx pll_hy
    set hx  [gf_fp_units $halo $sx]
    set hy  [gf_fp_units $halo $sy]
    set phx [gf_fp_units $pll_hx $sx]
    set phy [gf_fp_units $pll_hy $sy]
    set back_x [expr {2 * $hx}]
    set back_y [expr {2 * $hy}]

    lassign $CFG(fp_study_edge) edge_x edge_y
    lassign $CFG(fp_study_service_gap) gap_x gap_y
    set ex   [gf_fp_units $edge_x $sx]
    set ey   [gf_fp_units $edge_y $sy]
    set sepx [gf_fp_units $gap_x $sx]
    set sepy [gf_fp_units $gap_y $sy]
    set bank_gap [gf_fp_units $CFG(fp_study_bank_chan) $sy]
    set cp [gf_fp_units [dict get $p pin_chan] $sx]
    if {$ex < $phx || $ey < $phy} {
        gf_die "floorplan study: CFG(fp_study_edge) must be at least the PLL halo $TECH(pll_halo)"
    }
    if {$sepx < $phx + $hx || $sepy < $phy + $hy} {
        gf_die "floorplan study: CFG(fp_study_service_gap) must be at least the PLL halo plus the SRAM halo"
    }
    if {$cp < $back_x || $bank_gap < $back_y} {
        gf_die "floorplan study arrangement $arr: a channel is narrower than two macro halos"
    }

    set boxes {}

    switch -- $style {
        grid {
            if {![dict exists $p row_chan]} {
                gf_die "floorplan study arrangement $arr: 'row_chan' is missing"
            }
            set rc [gf_fp_units [dict get $p row_chan] $sy]
            if {$rc < $back_y} {
                gf_die "floorplan study arrangement $arr: row_chan is narrower than two macro halos"
            }
            set mcols [expr {$n_mems * $tcols}]
            if {$mcols % 2} {
                gf_die "floorplan study arrangement $arr: $mcols macro columns cannot be paired face to face"
            }
            set arr_w [expr {($mcols / 2) * (2 * $W1 + $cp) + ($mcols / 2 - 1) * $back_x}]
            set arr_h [expr {$trows * $H1 + ($trows - 1) * $rc}]
            set chan_y_um [gf_fp_um [expr {$rc - $back_y}] $sy_nm]
            set chan_y_name "between macro rows"
        }
        spine {
            if {![dict exists $p spine]} {
                gf_die "floorplan study arrangement $arr: 'spine' is missing"
            }
            set sp [gf_fp_units [dict get $p spine] $sy]
            if {$sp < $back_y} {
                gf_die "floorplan study arrangement $arr: the spine is narrower than two macro halos"
            }
            if {$tcols % 2} {
                gf_die "floorplan study arrangement $arr: $tcols tile columns cannot be paired face to face"
            }
            set tile_h [expr {$n_mems * $H1 + ($n_mems - 1) * $back_y}]
            set arr_w [expr {($tcols / 2) * (2 * $W1 + $cp) + ($tcols / 2 - 1) * $back_x}]
            set arr_h [expr {$trows * $tile_h + ($trows - 1) * $sp}]
            set chan_y_um [gf_fp_um [expr {$sp - $back_y}] $sy_nm]
            set chan_y_name "logic spine between the tile rows"
        }
        default {
            gf_die "floorplan study arrangement $arr: unknown style '$style' (grid|spine)"
        }
    }

    switch -- $service {
        left {
            set bank_cols 4
            if {$n_banks % $bank_cols} {
                gf_die "floorplan study: $n_banks DC macros do not fill rows of $bank_cols"
            }
            set bank_rows [expr {$n_banks / $bank_cols}]
            set bank_w [expr {($bank_cols / 2) * (2 * $W6 + $cp) + ($bank_cols / 2 - 1) * $back_x}]
            set bank_h [expr {$bank_rows * $H6 + ($bank_rows - 1) * $bank_gap}]
            set serv_w [expr {max($WP, $bank_w)}]
            set serv_h [expr {$HP + $sepy + $bank_h}]
            set pll_x $ex
            set pll_y $ey
            set bank_x0 $ex
            set bank_y0 [expr {$ey + $HP + $sepy}]
            set arr_x0 [expr {$ex + $serv_w + $sepx}]
            set arr_y0 $ey
            set core_x [expr {$arr_x0 + $arr_w + $ex}]
            set core_y [expr {$ey + max($arr_h, $serv_h) + $ey}]
        }
        bottom {
            set bank_cols $n_banks
            if {$bank_cols % 2} {
                gf_die "floorplan study: $n_banks DC macros cannot be paired face to face"
            }
            set bank_rows 1
            set bank_w [expr {($bank_cols / 2) * (2 * $W6 + $cp) + ($bank_cols / 2 - 1) * $back_x}]
            set bank_h $H6
            set serv_w [expr {$WP + $sepx + $bank_w}]
            set serv_h [expr {max($HP, $bank_h)}]
            set pll_x $ex
            set pll_y $ey
            set bank_x0 [expr {$ex + $WP + $sepx}]
            set bank_y0 $ey
            set arr_x0 $ex
            set arr_y0 [expr {$ey + $serv_h + $sepy}]
            set core_x [expr {$ex + max($arr_w, $serv_w) + $ex}]
            set core_y [expr {$arr_y0 + $arr_h + $ey}]
        }
        default {
            gf_die "floorplan study arrangement $arr: unknown service position '$service' (left|bottom)"
        }
    }
    if {$core_y % 2} {
        incr core_y
    }

    lappend boxes [list pll $pll $pll_x $pll_y $WP $HP $TECH(pll_orient) $phx $phy]

    for {set b 0} {$b < $n_banks} {incr b} {
        set k [expr {$b % $bank_cols}]
        set r [expr {$b / $bank_cols}]
        set x [gf_fp_pair_x $bank_x0 $k $W6 $cp $back_x]
        set y [expr {$bank_y0 + $r * ($H6 + $bank_gap)}]
        set face [expr {$k % 2 ? "left" : "right"}]
        lappend boxes [list bank_$b $ts6 $x $y $W6 $H6 [gf_fp_orient $side6 $face] $hx $hy]
    }

    set tile_pos [gf_fp_tile_order $order $trows $tcols]
    for {set t 0} {$t < $n_tiles} {incr t} {
        lassign [lindex $tile_pos $t] r c
        set tcx($t) 0.0
        set tcy($t) 0.0
        for {set m 0} {$m < $n_mems} {incr m} {
            if {$style eq "grid"} {
                set k [expr {$n_mems * $c + $m}]
                set y [expr {$arr_y0 + $r * ($H1 + $rc)}]
            } else {
                set k $c
                set y [expr {$arr_y0 + $r * ($tile_h + $sp) + $m * ($H1 + $back_y)}]
            }
            set x [gf_fp_pair_x $arr_x0 $k $W1 $cp $back_x]
            set face [expr {$k % 2 ? "left" : "right"}]
            lappend boxes [list tile_${t}_mem_$m $ts1 $x $y $W1 $H1 [gf_fp_orient $side1 $face] $hx $hy]
            set tcx($t) [expr {$tcx($t) + ($x + $W1 / 2.0) / $n_mems}]
            set tcy($t) [expr {$tcy($t) + ($y + $H1 / 2.0) / $n_mems}]
        }
    }

    # PE chain links between tile centres (the centre of a tile's TB macros), Manhattan: what the
    # tile order does to the links, independent of where the placer puts the link flops.
    set hops {}
    set wrap 0.0
    for {set t 0} {$t < $n_tiles} {incr t} {
        set u [expr {($t + 1) % $n_tiles}]
        set d [expr {abs($tcx($t) - $tcx($u)) * $sx + abs($tcy($t) - $tcy($u)) * $sy}]
        if {$u == 0} { set wrap $d } else { lappend hops $d }
    }
    set hop_sum 0.0
    foreach d $hops { set hop_sum [expr {$hop_sum + $d}] }

    set n [llength $boxes]
    set blocked 0
    for {set a 0} {$a < $n} {incr a} {
        lassign [lindex $boxes $a] ka ca xa ya wa ha oa hxa hya
        if {$xa - $hxa < 0 || $ya - $hya < 0 || $xa + $wa + $hxa > $core_x || $ya + $ha + $hya > $core_y} {
            gf_die "floorplan study arrangement $arr: $ka with its halo is outside the core"
        }
        incr blocked [expr {($wa + 2 * $hxa) * ($ha + 2 * $hya)}]
        for {set b [expr {$a + 1}]} {$b < $n} {incr b} {
            lassign [lindex $boxes $b] kb cb xb yb wb hb ob hxb hyb
            if {$xa - $hxa < $xb + $wb + $hxb && $xa + $wa + $hxa > $xb - $hxb &&
                $ya - $hya < $yb + $hb + $hyb && $ya + $ha + $hya > $yb - $hyb} {
                gf_die "floorplan study arrangement $arr: $ka and $kb overlap (halos included)"
            }
        }
    }

    set ml 67
    set mb 10
    set slots {}
    foreach bx $boxes {
        lassign $bx key cell x y w h orient bhx bhy
        lappend slots [list $key $cell [gf_fp_um [expr {$ml + $x}] $sx_nm] [gf_fp_um [expr {$mb + $y}] $sy_nm] $orient \
            [gf_fp_um $bhx $sx_nm] [gf_fp_um $bhy $sy_nm]]
    }

    set core_w_um [expr {$core_x * $sx}]
    set core_h_um [expr {$core_y * $sy}]
    set macro_um2 [expr {$wp * $hp + $n_banks * $w6 * $h6 + $n_tiles * $n_mems * $w1 * $h1}]
    set blocked_um2 [expr {$blocked * $sx * $sy}]

    set info [dict create]
    dict set info arrangement $arr
    dict set info style "$style, $tcols x $trows tiles in $order order, PLL and DC macros on the $service"
    dict set info die [list [gf_fp_um [expr {2 * $ml + $core_x}] $sx_nm] [gf_fp_um [expr {2 * $mb + $core_y}] $sy_nm]]
    dict set info margin [list [gf_fp_um $ml $sx_nm] [gf_fp_um $mb $sy_nm] [gf_fp_um $ml $sx_nm] [gf_fp_um $mb $sy_nm]]
    dict set info core "[gf_fp_um $core_x $sx_nm] x [gf_fp_um $core_y $sy_nm]"
    dict set info core_rows $core_y
    dict set info core_mm2 [format %.3f [expr {$core_w_um * $core_h_um / 1e6}]]
    dict set info macro_mm2 [format %.3f [expr {$macro_um2 / 1e6}]]
    dict set info macro_halo_mm2 [format %.3f [expr {$blocked_um2 / 1e6}]]
    dict set info free_mm2 [format %.3f [expr {($core_w_um * $core_h_um - $blocked_um2) / 1e6}]]
    dict set info tile_links [format "tile centre to centre: t -> t+1 mean %.0f um, longest %.0f um (%d links); wrap tile %d -> tile 0 %.0f um" \
        [expr {$hop_sum / max(1, [llength $hops])}] [tcl::mathfunc::max 0 {*}$hops] [llength $hops] [expr {$n_tiles - 1}] $wrap]
    dict set info tb_array "[gf_fp_um $arr_w $sx_nm] x [gf_fp_um $arr_h $sy_nm] at [gf_fp_um [expr {$ml + $arr_x0}] $sx_nm] [gf_fp_um [expr {$mb + $arr_y0}] $sy_nm]"
    dict set info service "[gf_fp_um $serv_w $sx_nm] x [gf_fp_um $serv_h $sy_nm]"
    dict set info pin_channel "[gf_fp_um $cp $sx_nm] between facing macros, [gf_fp_um [expr {$cp - $back_x}] $sx_nm] placeable"
    dict set info back_gap "[gf_fp_um $back_x $sx_nm] x, [gf_fp_um $back_y $sy_nm] y between macro backs, 0 placeable"
    dict set info y_channel "$chan_y_um placeable, $chan_y_name"
    dict set info cells "$ts1 $w1 x $h1 pins $side1 ($on1 of $of1); $ts6 $w6 x $h6 pins $side6 ($on6 of $of6); $pll $wp x $hp pins $sidep ($onp of $ofp)"
    set odd {}
    foreach {cell side on of} [list $ts1 $side1 $on1 $of1 $ts6 $side6 $on6 $of6] {
        if {$side ni {left right} || $on * 10 < $of * 9} {
            lappend odd "$cell has $on of $of signal pins on its $side edge"
        }
    }
    dict set info pin_edge_notes $odd
    dict set info sizes [dict create $ts1 [list $w1 $h1 $side1] $ts6 [list $w6 $h6 $side6] $pll [list $wp $hp $sidep]]
    dict set info slots $slots
    return $info
}
