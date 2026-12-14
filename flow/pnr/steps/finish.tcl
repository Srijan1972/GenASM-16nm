proc pnr_step_finish {} {
    global PDK TECH CFG

    set fillers [gf_cells $TECH(filler_cells)]
    set sites {}
    set objs {}
    foreach name $fillers {
        lappend objs {*}[get_db base_cells $name]
    }
    if {![gf_soft {set sites [lsort -unique [get_db $objs .site.name]]}]} {
        gf_warn "could not read the sites of the filler cells; no $TECH(filler_site) rows added"
    }
    gf_note filler_sites $sites
    if {[llength $sites] > 1 || ([llength $sites] == 1 && [lindex $sites 0] ne $TECH(site))} {
        gf_log "some filler cells use site $TECH(filler_site): adding rows of that site over the core"
        gf_soft {create_row -site $TECH(filler_site) -area [pnr_rect [get_db designs .core_bbox]]}
    }
    add_fillers -base_cells $fillers -prefix FILLER
    pnr_connect_pg
    gf_note fillers "[llength [get_db insts FILLER*]] filler and decap instances"

    lassign [pnr_check_drc reports/finish/drc.rpt] parsed markers
    set n [pnr_violations $parsed $markers]
    if {$n ne "unknown" && $n != 0} {
        gf_log "$n DRC violations after filler insertion: running route_eco -fix_drc"
        gf_soft {route_eco -fix_drc}
        lassign [pnr_check_drc reports/finish/drc.rpt] parsed markers
    }
    pnr_count_gate drc reports/finish/drc.rpt $parsed $markers

    set file reports/finish/connectivity.rpt
    pnr_connectivity_gate connectivity $file [pnr_check_connectivity $file -type all]

    lassign [pnr_check_antenna reports/finish/antenna.rpt] parsed markers
    set n_ant [pnr_violations $parsed $markers]
    if {$n_ant eq "unknown" || $n_ant == 0} {
        pnr_count_gate antenna reports/finish/antenna.rpt $parsed $markers
    } else {
        gf_note antenna "$n_ant violations by the LEF antenna data (reports/finish/antenna.rpt)"
        gf_warn "Innovus reports $n_ant process antenna violations that the router could not remove (the library has no diode cell). The Calibre antenna deck in make drc is the signoff check for these"
    }
    gf_soft {delete_drc_markers}

    check_place reports/finish/check_place.rpt
    set unplaced [get_db insts -if {.place_status == unplaced}]
    gf_gate all_placed [expr {[llength $unplaced] == 0}] "[llength $unplaced] unplaced instances"

    pnr_time post_route reports/finish
    lassign [gf_views pnr] setup_views hold_views
    foreach view $setup_views {
        gf_soft [list report_timing -late -view $view -max_paths 20 > reports/finish/timing_setup_$view.rpt]
    }
    foreach view $hold_views {
        gf_soft [list report_timing -early -view $view -max_paths 20 > reports/finish/timing_hold_$view.rpt]
    }
    gf_timing_gates pnr $setup_views $hold_views

    gf_soft {report_constraint -all_violators > reports/finish/all_violators.rpt}
    gf_drv_gates pnr reports/finish/all_violators.rpt [concat $setup_views $hold_views] 0
    gf_soft {report_area > reports/finish/area.rpt}
    gf_soft {report_power > reports/finish/power.rpt}
    gf_soft {report_summary -out_dir reports/finish/summary}
    gf_soft {report_clock_trees -summary > reports/finish/clock_trees.rpt}
    gf_soft {report_skew_groups -summary > reports/finish/skew_groups.rpt}
    gf_note instances "[llength [get_db insts]] instances including physical cells"
}
