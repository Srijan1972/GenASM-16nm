source [file join $::env(GENASM_ROOT) flow common setup.tcl]
source [file join $::env(GENASM_ROOT) flow pnr pnr_procs.tcl]
foreach step {init floorplan} {
    source [file join $::env(GENASM_ROOT) flow pnr steps $step.tcl]
}

proc fps_resolve {} {
    global TECH CFG

    set tb  $CFG(fp_study_tb_cell)
    set dc  $CFG(fp_study_dc_cell)
    set pll $TECH(pll_cell)
    array set have {}
    array set name_of {}
    set bad {}
    foreach cell [list $tb $dc $pll] {
        foreach inst [get_db insts -if ".base_cell.name == $cell"] {
            set name [lindex [get_db $inst .name] 0]
            set key ""
            if {$cell eq $tb} {
                if {[regexp {g_tile[^0-9]*([0-9]+).*g_mem[^0-9]*([0-9]+)} $name -> t m]} {
                    scan $t %d t
                    scan $m %d m
                    set key tile_${t}_mem_$m
                }
            } elseif {$cell eq $dc} {
                if {[regexp {g_bank[^0-9]*([0-9]+)} $name -> b]} {
                    scan $b %d b
                    set key bank_$b
                }
            } else {
                set key pll
            }
            if {$key eq ""} {
                lappend bad "$name: no tile, memory or bank index in the name"
            } elseif {[info exists have($key)]} {
                lappend bad "$name: same slot ($key) as $name_of($key)"
            } else {
                set have($key) $inst
                set name_of($key) $name
            }
        }
    }
    set macros {}
    set missing {}
    foreach slot $CFG(fp_slots) {
        lassign $slot key cell x y orient hx hy
        if {![info exists have($key)]} {
            lappend missing $key
            continue
        }
        lappend macros [list $key $have($key) $name_of($key) $cell $x $y $orient $hx $hy]
        unset have($key)
    }
    foreach key [array names have] {
        lappend bad "$name_of($key): slot $key is not in the floorplan"
    }
    if {[llength $missing] || [llength $bad]} {
        gf_die "the macros in the netlist do not match the floorplan slots. Slots without a macro ([llength $missing]): [lrange $missing 0 5]. Macros without a slot ([llength $bad]): [join [lrange $bad 0 5] {; }]"
    }
    gf_gate macros_matched 1 "[llength $macros] macros matched to floorplan slots by tile, memory and bank index (for example [lindex $macros 1 2])"
    return $macros
}

proc fps_at_slot {inst x y} {
    if {[catch {lassign [pnr_rect [get_db $inst .bbox]] x1 y1 x2 y2}]} {
        return 0
    }
    return [expr {abs($x1 - $x) <= 0.002 && abs($y1 - $y) <= 0.002}]
}

proc fps_place_macro {inst name x y orient} {
    catch {place_inst $name $x $y $orient}
    if {![fps_at_slot $inst $x $y]} {
        set_db $inst .orient $orient
        set_db $inst .location [list $x $y]
    }
    set_db $inst .place_status fixed
}

proc fps_halos {macros} {
    set pll {}
    set sram {}
    foreach m $macros {
        lassign $m key inst name cell x y orient hx hy
        if {$key eq "pll"} {
            set pll [list $name $hx $hy]
        } elseif {[llength $sram] == 0} {
            set sram [list $hx $hy]
        } elseif {$hx != [lindex $sram 0] || $hy != [lindex $sram 1]} {
            gf_die "the memory halos differ between slots ($hx $hy and $sram): one halo command cannot set them"
        }
    }
    lassign $sram hx hy
    set how [gf_try \
        [list create_place_halo -all_macros -halo_deltas [list $hx $hy $hx $hy] -snap_to_site] \
        [list eval_legacy "addHaloToBlock $hx $hy $hx $hy -snapToSite -allMacro"]]
    gf_note halo_command [string trim $how]
    if {[llength $pll]} {
        lassign $pll name hx hy
        gf_try \
            [list create_place_halo -insts $name -halo_deltas [list $hx $hy $hx $hy] -snap_to_site] \
            [list eval_legacy "addHaloToBlock $hx $hy $hx $hy -snapToSite $name"]
    }

    set objs {}
    foreach m $macros {
        lappend objs [lindex $m 1]
    }
    set read 0
    foreach attr {place_halo_left place_halo_right} {
        if {![catch {set vals [get_db $objs .$attr]}] && [llength $vals] == [llength $objs]} {
            set with 0
            set seen {}
            foreach v $vals {
                if {[string is double -strict $v] && $v > 0} {
                    incr with
                }
                if {[lsearch -exact $seen $v] < 0} {
                    lappend seen $v
                }
            }
            gf_note halos_$attr "$with of [llength $objs] macros report a placement halo; values: $seen"
            if {$with != [llength $objs]} {
                gf_warn "$attr is not positive on every macro: check the halos in dbs/floorplan.db before using the channel widths"
            }
            set read 1
        }
    }
    if {!$read} {
        set boxes "not readable"
        catch {set boxes [eval_legacy {dbGet [dbGet top.insts.cell.baseClass block -p2].pHaloBox}]}
        set n 0
        if {$boxes ne "not readable"} {
            set n [llength $boxes]
        }
        gf_warn "the placement halos could not be read back through get_db. Legacy query: $n entries, first ones: [lrange $boxes 0 2]"
    }
}

proc fps_floorplan {macros} {
    global PDK TECH CFG

    lassign $CFG(fp_die) die_w die_h
    lassign $CFG(fp_margin) ml mb mr mt
    set box [list $die_w $die_h $ml $mb $mr $mt]
    gf_try \
        [list create_floorplan -site $TECH(site) -core_margins_by die -flip $TECH(fp_flip) -die_size $box] \
        [list eval_legacy "floorPlan -site $TECH(site) -coreMarginsBy die -flip $TECH(fp_flip) -d $box"]
    pnr_row_check

    lassign [pnr_rect [get_db designs .core_bbox]] cx1 cy1 cx2 cy2
    gf_note core_box "$cx1 $cy1 $cx2 $cy2"

    set off {}
    set turned {}
    foreach m $macros {
        lassign $m key inst name cell x y orient hx hy
        fps_place_macro $inst $name $x $y $orient
        lassign [pnr_rect [get_db $inst .bbox]] x1 y1 x2 y2
        if {$x1 - $hx < $cx1 - 0.001 || $y1 - $hy < $cy1 - 0.001 ||
            $x2 + $hx > $cx2 + 0.001 || $y2 + $hy > $cy2 + 0.001} {
            gf_die "macro $name ($key) at ($x1 $y1 $x2 $y2) with its halo is outside the core ($cx1 $cy1 $cx2 $cy2)"
        }
        if {abs($x1 - $x) > 0.002 || abs($y1 - $y) > 0.002} {
            lappend off "$name at ($x1 $y1), slot $key is ($x $y)"
        }
        set got [string tolower [lindex [get_db $inst .orient] 0]]
        if {$got ne $orient} {
            lappend turned "$name is $got, slot $key wants $orient"
        }
    }
    gf_gate macros_oriented [expr {[llength $turned] == 0}] "[llength $macros] macro orientations checked; wrong: [join [lrange $turned 0 5] {; }]"
    gf_gate macros_placed [expr {[llength $off] == 0}] "[llength $macros] macros fixed at their slots; off position: [join [lrange $off 0 5] {; }]"
    fps_halos $macros

    if {[catch {
        foreach {attr cells} $TECH(endcap) {
            set_db add_endcaps_$attr [gf_cells $cells]
        }
        set tap_b [gf_cells [list $TECH(tap_bottom_cell)]]
        set tap_t [gf_cells [list $TECH(tap_top_cell)]]
        gf_try {set_db add_endcaps_boundary_tap true} {eval_legacy {setEndCapMode -boundary_tap true}}
        gf_try \
            [list pnr_tap_mode $TECH(tap_rule) $tap_b $tap_t] \
            [list eval_legacy "set_well_tap_mode -rule $TECH(tap_rule) -bottom_tap_cell $tap_b -top_tap_cell $tap_t"]
        add_endcaps -prefix ENDCAP
        set tap [gf_cells [list $TECH(tap_cell)]]
        add_well_taps -cell $tap -cell_interval $TECH(tap_interval) -checker_board -prefix WELLTAP
    } err]} {
        gf_warn "boundary cells and well taps were not completed ([lindex [split $err "\n"] 0]); the channels are slightly emptier than in a real run"
    }
    gf_soft {gf_note boundary_cells "[llength [get_db insts ENDCAP*]] boundary cells, [llength [get_db insts WELLTAP*]] well taps"}

    gf_soft {check_floorplan -out_file reports/floorplan/check_floorplan.rpt}
}

proc fps_area {objs} {
    set sum 0.0
    if {![llength $objs]} {
        return $sum
    }
    foreach a [get_db $objs .area] {
        set sum [expr {$sum + $a}]
    }
    return $sum
}

proc fps_place {macros} {
    global PDK TECH CFG

    set_db place_global_place_io_pins true
    gf_soft {check_design -type place -out_file reports/place/check_design.rpt}

    set how [gf_try {place_design} {place_opt_design}]
    gf_note place_command [string trim $how]
    if {[string trim $how] ne "place_design"} {
        gf_warn "place_design failed and [string trim $how] ran instead: this arrangement was placed with optimization and is not comparable with the others"
    }

    gf_soft {check_place reports/place/check_place.rpt}
    set unplaced [get_db insts -if {.place_status == unplaced}]
    gf_gate all_placed [expr {[llength $unplaced] == 0}] "[llength $unplaced] unplaced instances"

    if {[catch {gf_try {route_early_global} {eval_legacy earlyGlobalRoute}} err]} {
        gf_warn "early global route did not run ([lindex [split $err "\n"] 0]); the congestion figures are those the placer printed"
    }
    if {[catch {gf_try \
            {report_congestion -hotspot -overflow > reports/place/congestion.rpt} \
            {report_congestion -hotspot > reports/place/congestion.rpt} \
            {eval_legacy {reportCongestion -hotSpot -overflow > reports/place/congestion.rpt}}} err]} {
        gf_warn "no congestion report was written ([lindex [split $err "\n"] 0]); read the overflow lines in the log"
    }

    if {[catch {
        set macro_objs {}
        foreach m $macros {
            lappend macro_objs [lindex $m 1]
        }
        set all   [fps_area [get_db insts]]
        set macro [fps_area $macro_objs]
        set phys  [expr {[fps_area [get_db insts ENDCAP*]] + [fps_area [get_db insts WELLTAP*]]}]
        set logic [expr {$all - $macro - $phys}]
        set free  [expr {[dict get $CFG(fp_info) free_mm2] * 1e6}]
        gf_note fp_cell_area [format "%.0f um2 of logic cells, %.0f um2 of boundary cells and taps" $logic $phys]
        gf_note fp_utilization [format "%.1f %% of the core area outside macros and halos" [expr {100.0 * ($logic + $phys) / $free}]]
    } err]} {
        gf_warn "cell area could not be read ([lindex [split $err "\n"] 0]); see reports/place/check_place.rpt for the placement density"
    }

    pnr_time pre_cts reports/place
    lassign [gf_views pnr] setup_views hold_views
    foreach view $setup_views {
        lassign [gf_wns setup $view] slack why
        gf_note "fp_setup_$view" "worst slack $slack $why (placed, ideal clock, no optimization: for comparing arrangements only)"
    }
    # Without optimization the core reset (u_rst_core_sync -> every tile's control flops) is a
    # single unbuffered net with hundreds of loads; its slew sets the worst slack above wherever
    # the synchronizer lands. Cut it and report the datapath (SRAM read/write, tile links) too.
    if {[catch {
        set_interactive_constraint_modes [get_db constraint_modes .name]
        set_false_path -from [get_pins u_clk_rst_gen/u_rst_core_sync/rst_sync_q2_reg/CP]
        set_interactive_constraint_modes {}
    } err]} {
        gf_warn "could not cut the core reset path ([lindex [split $err "\n"] 0])"
    } else {
        foreach view $setup_views {
            lassign [gf_wns setup $view] slack why
            gf_note "fp_setup_noreset_$view" "worst slack $slack $why without the core reset path (placed, ideal clock, no optimization)"
        }
    }
    if {[catch {fps_wrap_slack [lindex $setup_views end]} err]} {
        gf_warn "wrap link slack could not be measured ([lindex [split $err "\n"] 0])"
    }
}

# Setup slack of the wrap link of the PE chain (last tile -> tile 0, fp_study_top WRAP = 1): the
# last tile's out_q flops to tile 0's in_q flops. The link lengths come from the macro slots
# (fp_tile_links), not from the placed flops: without optimization the placer moves the link
# flops freely (in snake order it pulls tile 0's input flops most of the way to the last tile).
proc fps_wrap_slack {view} {
    global CFG
    set last [expr {$CFG(fp_study_tiles) - 1}]
    set src {}
    set dst {}
    set insts [get_db insts]
    foreach inst $insts name [get_db $insts .name] {
        if {[regexp {^g_tile\\?\[(\d+)\\?\]\.u_tile/(in|out)_q_reg} $name -> t kind]} {
            if {$kind eq "out" && $t == $last} { lappend src $inst }
            if {$kind eq "in" && $t == 0} { lappend dst $inst }
        }
    }
    set slack NA
    if {[llength $src] && [llength $dst] &&
        ![catch {set paths [report_timing -late -view $view -from $src -to $dst -max_paths 1 -collection]}] &&
        [sizeof_collection $paths] > 0} {
        set slack [get_property [index_collection $paths 0] slack]
    }
    gf_note fp_link_wrap_slack "worst slack $slack on tile $last -> tile 0 in $view (placed, ideal clock, no optimization)"
}

proc fps_main {} {
    global CFG

    if {!$CFG(fp_study)} {
        gf_die "DESIGN=$CFG(design) is not a floorplan-study design"
    }
    file mkdir dbs reports outputs
    gf_step_begin init
    file mkdir reports/init
    pnr_step_init
    foreach key {arrangement style die core core_rows core_mm2 macro_mm2 macro_halo_mm2 free_mm2 tb_array service pin_channel back_gap y_channel tile_links cells} {
        gf_note fp_$key [dict get $CFG(fp_info) $key]
    }

    foreach note [dict get $CFG(fp_info) pin_edge_notes] {
        gf_warn "$note: the arrangements assume every signal pin of a memory is on its left or right edge"
    }
    set macros [fps_resolve]
    gf_step_end init

    gf_step_begin floorplan
    file mkdir reports/floorplan
    fps_floorplan $macros
    write_db dbs/floorplan.db
    gf_step_end floorplan

    gf_step_begin place
    file mkdir reports/place
    fps_place $macros
    write_db dbs/place.db
    gf_step_end place
}

set code 1
if {[catch {fps_main} result]} {
    puts "FLOW_ERROR: $result"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
