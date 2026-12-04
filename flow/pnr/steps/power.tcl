proc pnr_step_power {} {
    global PDK TECH CFG

    pnr_connect_pg
    set nets $CFG(core_pg_nets)

    set rails [list route_special -connect {core_pin} -nets $nets -core_pin_target {none} -allow_jogging 0 -allow_layer_change 0]
    if {$CFG(chip)} {
        set how [gf_try [concat $rails [list -crossover_via_layer_range $TECH(pg_rail_via_range)]] $rails]
        if {[lsearch -exact $how -crossover_via_layer_range] < 0} {
            gf_warn "route_special did not take -crossover_via_layer_range: the rails may have been tied to the $TECH(ap_layer) bump routes above them with full via stacks"
        }
        chip_pg_mesh $TECH(chip_pg_mesh_top)
        chip_pll_pg
        chip_pg_mesh $TECH(chip_pg_mesh_low)
        chip_ap_pg
    } else {
        {*}$rails
        set n_layers [expr {[llength $TECH(pg_mesh)] / 5}]
        set i 0
        set below ""
        set below_dir horizontal
        foreach {layer width spacing pitch offset} $TECH(pg_mesh) {
            incr i
            set dir [pnr_layer_dir $layer]
            if {$dir eq $below_dir} {
                gf_die "PG mesh layer $layer is $dir, the same direction as what lies under it: TECH(pg_mesh) must start with a vertical layer and alternate"
            }
            if {$below eq ""} {
                set bottom $TECH(pg_rail_layer)
            } else {
                set bottom $below
            }
            set_db add_stripes_stacked_via_bottom_layer $bottom
            set_db add_stripes_stacked_via_top_layer $layer
            add_stripes -nets $nets -layer $layer -direction $dir \
                -width $width -spacing $spacing -set_to_set_distance $pitch -start_offset $offset \
                -extend_to design_boundary -create_pins [expr {$i == $n_layers}]
            gf_note "pg_mesh_$layer" "$dir width $width spacing $spacing pitch $pitch offset $offset, vias $bottom to $layer"
            set below $layer
            set below_dir $dir
        }
    }

    set all [pnr_pg_nets]
    foreach net $all {
        set inv {}
        gf_soft {
            array unset cnt
            foreach w [get_db [get_db nets $net] .special_wires] {
                incr cnt([get_db $w .layer.name]/[get_db $w .width])
            }
            foreach k [lsort [array names cnt]] {
                lappend inv "$k x$cnt($k)"
            }
        }
        gf_note "pg_wires_$net" "layer/width: [join $inv {, }]"
    }

    set file reports/power/pg_connectivity.rpt
    pnr_connectivity_gate pg_connectivity $file [pnr_check_connectivity $file -nets $all -type special]
    lassign [pnr_check_drc reports/power/pg_drc.rpt] parsed markers
    gf_note pg_drc "$parsed violations reported, $markers markers (reports/power/pg_drc.rpt)"
}
