proc pnr_step_place {} {
    global PDK TECH CFG

    if {!$CFG(chip)} {
        set_db place_global_place_io_pins true
    }
    gf_soft {set_db place_global_ignore_scan true}
    gf_soft {set_db place_global_reorder_scan false}
    gf_soft {check_design -type place -out_file reports/place/check_design.rpt}

    place_opt_design

    set ties {}
    foreach pat $TECH(tie_cells) {
        lappend ties [lindex [gf_cells [list $pat]] 0]
    }
    if {[llength $ties] != 2} {
        gf_die "TECH(tie_cells) must name one tie-high and one tie-low cell, got: $ties"
    }
    set_db add_tieoffs_cells $ties
    gf_soft {set_db add_tieoffs_max_fanout 8}
    add_tieoffs
    set n_tie 0
    foreach cell $ties {
        gf_soft {incr n_tie [llength [get_db insts -if ".base_cell.name == $cell"]]}
    }
    gf_note tie_cells "$n_tie instances of $ties"

    check_place reports/place/check_place.rpt
    set unplaced [get_db insts -if {.place_status == unplaced}]
    gf_gate all_placed [expr {[llength $unplaced] == 0}] "[llength $unplaced] unplaced instances"

    pnr_time pre_cts reports/place
}
