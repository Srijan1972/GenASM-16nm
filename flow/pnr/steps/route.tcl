proc pnr_hold_short {} {
    set short {}
    foreach view [lindex [gf_views pnr] 1] {
        lassign [gf_wns hold $view] slack why
        if {$slack eq "NA"} {
            gf_warn "no hold slack for $view after routing ($why)"
        }
        if {$slack ne "NA" && ($slack < 0.0 || [string index [string trim $slack] 0] eq "-")} {
            lappend short "$view $slack"
        }
    }
    return $short
}

proc pnr_size_lock {} {
    set insts [get_db insts]
    set values [get_db $insts .dont_touch]
    if {[llength $values] != [llength $insts]} {
        gf_die "dont_touch was read for [llength $values] of [llength $insts] instances"
    }
    set saved [dict create]
    set lock {}
    foreach inst $insts value $values {
        if {$value eq "true"} {
            continue
        }
        dict lappend saved $value $inst
        lappend lock $inst
    }
    if {[llength $lock]} {
        set_db $lock .dont_touch true
    }
    return $saved
}

proc pnr_size_unlock {saved} {
    dict for {value insts} $saved {
        set_db $insts .dont_touch $value
    }
}

proc pnr_step_route {} {
    global PDK TECH CFG

    set_db route_design_with_timing_driven true
    set_db route_design_with_si_driven true
    set diodes [gf_cells $TECH(antenna_cells) 0]
    if {[llength $diodes]} {
        gf_soft {set_db route_design_antenna_diode_insertion true}
        gf_soft [list set_db route_design_antenna_cell_name $diodes]
    } else {
        gf_warn "no antenna diode cell matches TECH(antenna_cells): antenna repair is by layer hopping only"
    }

    if {[catch {pnr_size_unlock [pnr_size_lock]} err]} {
        gf_die "cannot lock and release the cell sizes (dont_touch on instances): [lindex [split $err "\n"] 0]"
    }

    route_design

    set_db extract_rc_engine post_route
    gf_soft [list set_db extract_rc_effort_level [gf_env PNR_RC_EFFORT medium]]
    set_db delaycal_enable_si true

    set margin [gf_env PNR_DRV_MARGIN $TECH(drv_margin)]
    set_db opt_drv_margin $margin
    gf_note route_drv_margin "slew and load limits tightened by a factor of [expr {1.0 - $margin}] for the post-route repair (opt_drv_margin $margin)"

    opt_design -post_route -setup -hold

    set round 0
    set short [pnr_hold_short]
    while {1} {
        incr round
        if {[llength $short]} {
            gf_note route_hold_round$round "hold negative ([join $short {, }]): opt_design -post_route -hold with the cell sizes locked"
            set saved [pnr_size_lock]
            set failed [catch {opt_design -post_route -hold} err]
            pnr_size_unlock $saved
            if {$failed} {
                gf_die "opt_design -post_route -hold failed: [lindex [split $err "\n"] 0]"
            }
        }
        gf_note route_drv_round$round "opt_design -post_route -drv after hold fixing"
        opt_design -post_route -drv
        set short [pnr_hold_short]
        if {![llength $short] || $round >= $TECH(route_fix_rounds)} {
            break
        }
    }
    if {[llength $short]} {
        gf_warn "hold is still negative after $round rounds of hold and slew repair ([join $short {, }])"
    }

    pnr_time post_route reports/route
}
