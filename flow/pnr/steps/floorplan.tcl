proc pnr_tap_mode {rule bottom top} {
    set_db add_well_taps_rule $rule
    set_db add_well_taps_bottom_tap_cell $bottom
    set_db add_well_taps_top_tap_cell $top
}

proc pnr_row_check {} {
    global TECH
    set first ""
    set ys {}
    if {[catch {
        set ymin 1e30
        foreach r [get_db rows] {
            lassign [pnr_rect [get_db $r .rect]] x1 y1 x2 y2
            if {[lsearch -exact $ys $y1] < 0} {
                lappend ys $y1
            }
            if {$y1 < $ymin} {
                set ymin $y1
                set first [string tolower [get_db $r .orient]]
            }
        }
    } err] || $first eq ""} {
        gf_warn "could not read the row orientations to confirm the first row is flipped: [lindex [split $err "\n"] 0]"
        return
    }
    set n [llength $ys]
    gf_gate first_row_flipped [expr {$first eq $TECH(fp_first_row)}] "lowest row orientation $first, expected $TECH(fp_first_row)"
    gf_gate row_count_even [expr {$n % 2 == 0}] "$n rows"
}

proc pnr_step_floorplan {} {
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

    set n_blk 0
    foreach m $CFG(macros) {
        lassign $m name cell x y orient
        lassign [gf_macro_halo $name] hx hy
        set inst [get_db insts $name]
        place_inst $name $x $y $orient
        set_db $inst .place_status fixed
        create_place_halo -insts $name -halo_deltas [list $hx $hy $hx $hy] -snap_to_site
        lassign [pnr_rect [get_db $inst .bbox]] x1 y1 x2 y2
        if {$x1 - $hx < $cx1 - 0.001 || $y1 - $hy < $cy1 - 0.001 ||
            $x2 + $hx > $cx2 + 0.001 || $y2 + $hy > $cy2 + 0.001} {
            gf_die "macro $name at ($x1 $y1 $x2 $y2) with its halo is outside the core ($cx1 $cy1 $cx2 $cy2)"
        }
        if {abs($x1 - $x) > 0.002 || abs($y1 - $y) > 0.002} {
            gf_die "macro $name landed at ($x1 $y1), not at ($x $y) as CFG(macros) asks"
        }
        foreach {pat layers} $CFG(macro_route_block) {
            if {![string match $pat $cell]} continue
            set blk "rblk_[string map {/ _} $name]"
            set box [list $x1 $y1 $x2 $y2]
            gf_try \
                [list create_route_blockage -name $blk -layers $layers -rects [list $box] -except_pg_nets] \
                [list eval_legacy "createRouteBlk -name $blk -layer {$layers} -box {$box} -exceptpgnet"]
            incr n_blk
        }
        gf_note "macro_[file tail $name]" "$cell at $x1 $y1 $x2 $y2 $orient, halo $hx $hy"
    }
    if {$n_blk} {
        gf_note macro_route_block "$n_blk macros covered by a routing blockage for signal nets (CFG(macro_route_block)); supply nets excepted"
    }

    if {$CFG(chip)} {
        chip_io
    }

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
    set n_cap [llength [get_db insts ENDCAP*]]
    gf_gate endcaps [expr {$n_cap > 0}] "$n_cap boundary cells"

    set tap [gf_cells [list $TECH(tap_cell)]]
    add_well_taps -cell $tap -cell_interval $TECH(tap_interval) -checker_board -prefix WELLTAP
    set n_tap [llength [get_db insts WELLTAP*]]
    gf_gate well_taps [expr {$n_tap > 0}] "$n_tap tap cells"

    if {$CFG(chip)} {
        chip_bumps
        chip_ap_signal
        chip_port_nets
    }

    gf_soft {check_floorplan -out_file reports/floorplan/check_floorplan.rpt}
    gf_soft {eval_legacy {verifyEndCap -report reports/floorplan/verify_endcap.rpt}}
    gf_soft {eval_legacy {verifyWellTap -report reports/floorplan/verify_welltap.rpt}}
}
