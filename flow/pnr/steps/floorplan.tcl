proc pnr_step_floorplan {} {
    global PDK TECH CFG

    lassign $CFG(fp_die) die_w die_h
    lassign $CFG(fp_margin) ml mb mr mt
    create_floorplan -site $TECH(site) -core_margins_by die -die_size [list $die_w $die_h $ml $mb $mr $mt]

    lassign [pnr_rect [get_db designs .core_bbox]] cx1 cy1 cx2 cy2
    gf_note core_box "$cx1 $cy1 $cx2 $cy2"

    set halo $CFG(macro_halo)
    foreach m $CFG(macros) {
        lassign $m name cell x y orient
        set inst [get_db insts $name]
        place_inst $name $x $y $orient
        set_db $inst .place_status fixed
        create_place_halo -insts $name -halo_deltas [list $halo $halo $halo $halo] -snap_to_site
        lassign [pnr_rect [get_db $inst .bbox]] x1 y1 x2 y2
        if {$x1 - $halo < $cx1 - 0.001 || $y1 - $halo < $cy1 - 0.001 ||
            $x2 + $halo > $cx2 + 0.001 || $y2 + $halo > $cy2 + 0.001} {
            gf_die "macro $name at ($x1 $y1 $x2 $y2) with its halo is outside the core ($cx1 $cy1 $cx2 $cy2)"
        }
        gf_note "macro_[file tail $name]" "$cell at $x1 $y1 $x2 $y2 $orient"
    }

    foreach {attr cells} $TECH(endcap) {
        set_db add_endcaps_$attr [gf_cells $cells]
    }
    add_endcaps -prefix ENDCAP
    set n_cap [llength [get_db insts ENDCAP*]]
    gf_gate endcaps [expr {$n_cap > 0}] "$n_cap boundary cells"

    set tap [gf_cells [list $TECH(tap_cell)]]
    add_well_taps -cell $tap -cell_interval $TECH(tap_interval) -checker_board -prefix WELLTAP
    set n_tap [llength [get_db insts WELLTAP*]]
    gf_gate well_taps [expr {$n_tap > 0}] "$n_tap tap cells"

    gf_soft {check_floorplan -out_file reports/floorplan/check_floorplan.rpt}
}
