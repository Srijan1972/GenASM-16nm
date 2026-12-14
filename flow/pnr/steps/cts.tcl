proc pnr_step_cts {} {
    global PDK TECH CFG

    set inverters [gf_cells $TECH(cts_inverters)]
    set buffers   [gf_cells $TECH(cts_buffers) 0]
    set gates     [gf_cells $TECH(cts_gates) 0]
    set logic     [gf_cells $TECH(cts_logic) 0]

    set_db cts_inverter_cells $inverters
    gf_soft {set_db cts_use_inverters true}
    if {[llength $buffers]} { gf_soft [list set_db cts_buffer_cells $buffers] }
    if {[llength $gates]}   { gf_soft [list set_db cts_clock_gating_cells $gates] }
    if {[llength $logic]}   { gf_soft [list set_db cts_logic_cells $logic] }

    lassign $TECH(cts_trunk_layers) trunk_bottom trunk_top
    lassign $TECH(cts_leaf_layers) leaf_bottom leaf_top
    set trunk [list -bottom_preferred_layer $trunk_bottom -top_preferred_layer $trunk_top -shield_net $TECH(cts_trunk_shield)]
    set leaf  [list -bottom_preferred_layer $leaf_bottom -top_preferred_layer $leaf_top]
    gf_try [list create_route_type -name rt_trunk -route_rule $TECH(cts_trunk_rule) {*}$trunk] \
             [list create_route_type -name rt_trunk -non_default_rule $TECH(cts_trunk_rule) {*}$trunk]
    gf_try [list create_route_type -name rt_leaf -route_rule $TECH(cts_leaf_rule) {*}$leaf] \
             [list create_route_type -name rt_leaf -non_default_rule $TECH(cts_leaf_rule) {*}$leaf]
    set_db cts_route_type_top   rt_trunk
    set_db cts_route_type_trunk rt_trunk
    set_db cts_route_type_leaf  rt_leaf
    set_db cts_target_skew $TECH(cts_target_skew)
    set_db cts_target_max_transition_time $TECH(cts_max_trans)

    create_clock_tree_spec
    foreach {tree cap} $TECH(cts_source_max_cap) {
        set ct [get_db clock_trees $tree]
        if {![llength $ct]} {
            gf_warn "TECH(cts_source_max_cap) names clock tree $tree, which this design does not have"
            continue
        }
        if {[catch {set_db $ct .cts_clock_tree_source_max_capacitance $cap} err]} {
            gf_die "cannot set the load limit at the source of clock tree $tree: [lindex [split $err "\n"] 0]"
        }
        gf_note cts_source_max_cap_$tree "the source of clock tree $tree may drive at most $cap pF"
    }
    if {[llength [info commands clock_opt_design]]} {
        gf_note cts_command "clock_opt_design (clock tree and post-CTS setup optimization)"
        clock_opt_design
    } else {
        gf_note cts_command "ccopt_design, then opt_design -post_cts"
        ccopt_design -report_dir reports/cts -report_prefix ccopt
        opt_design -post_cts
    }

    gf_soft {report_clock_trees -summary > reports/cts/clock_trees.rpt}
    gf_soft {report_skew_groups -summary > reports/cts/skew_groups.rpt}

    set hold_cells [gf_cells $TECH(hold_cells)]
    if {[catch {set_db opt_hold_cells $hold_cells}] && [catch {set_db opt_hold_fixing_cells $hold_cells}]} {
        if {![gf_soft [list set_db opt_fix_hold_lib_cells $hold_cells]]} {
            gf_warn "hold fixing is not restricted to TECH(hold_cells): find the attribute with 'get_db -category opt' and fix flow/pnr/steps/cts.tcl"
        }
    }
    if {[catch {opt_design -post_cts -hold} err]} {
        gf_warn "opt_design -post_cts -hold failed ([lindex [split $err "\n"] 0]); hold is left to the post-route optimization"
    }

    pnr_time post_cts reports/cts
}
