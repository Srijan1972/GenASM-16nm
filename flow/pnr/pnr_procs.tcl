proc pnr_settings {} {
    global PDK TECH CFG

    set_multi_cpu_usage -local_cpu $CFG(threads)

    if {$TECH(lab_common_enable)} {
        gf_log "applying the TSMC Lab N16 settings: $TECH(lab_common_file)"
        if {[catch {eval_legacy [list source $TECH(lab_common_file)]} err]} {
            gf_die "the TSMC Lab common settings failed: [lindex [split $err "\n"] 0]. Fix the cause, or rerun with PNR_LAB_COMMON=0 and port the settings by hand"
        }
    } else {
        gf_warn "PNR_LAB_COMMON=0: the TSMC Lab N16 place/route settings are not applied"
    }

    set_db design_process_node $TECH(process_node)
    gf_try [list set_db design_bottom_routing_layer $TECH(route_bottom)] \
             [list set_db route_design_bottom_routing_layer $TECH(route_bottom_num)]
    gf_try [list set_db design_top_routing_layer $TECH(route_top)] \
             [list set_db route_design_top_routing_layer $TECH(route_top_num)]
    pnr_qrc_map
    set_db timing_analysis_type ocv
    set_db timing_analysis_cppr both
    gf_soft {set_db opt_hold_target_slack $TECH(hold_margin)}
    pnr_cell_policy
}

proc pnr_qrc_map {} {
    if {[gf_env PNR_QRC_MAP 0]} {
        set_db extract_rc_lef_tech_file_map [gf_qrc_map]
        return
    }
    set current ""
    gf_soft {set current [get_db extract_rc_lef_tech_file_map]}
    if {$current ne ""} {
        gf_log "clearing extract_rc_lef_tech_file_map ($current): layers are matched to the qrcTechFile by name"
        gf_soft {set_db extract_rc_lef_tech_file_map ""}
    }
}

proc pnr_cell_policy {} {
    global PDK TECH

    set n [gf_dont_use $PDK(dont_use) true]
    set allow {}
    foreach key {tie_cells cts_inverters cts_buffers cts_gates cts_logic hold_cells antenna_cells} {
        lappend allow {*}[gf_cells $TECH($key) 0]
    }
    set m [gf_dont_use $allow false]
    gf_log "cell policy: $n library cells on TSMC's dont_use list, $m re-enabled for tie-off, clock tree, hold fixing and antenna repair"
}

proc pnr_pg_nets {} {
    return [concat $::CFG(power_nets) $::CFG(ground_nets)]
}

proc pnr_connect_pg {} {
    global TECH CFG
    set have [pnr_pg_nets]
    foreach {net pins} $TECH(pg_pin_map) {
        if {[lsearch -exact $have $net] < 0} continue
        foreach pin $pins {
            connect_global_net $net -type pg_pin -pin_base_name $pin -all
        }
    }
    set vdd [lindex $CFG(power_nets) 0]
    set vss [lindex $CFG(ground_nets) 0]
    if {[catch {connect_global_net $vdd -type tie_hi -all}]} {
        gf_soft [list connect_global_net $vdd -type tiehi -all]
    }
    if {[catch {connect_global_net $vss -type tie_lo -all}]} {
        gf_soft [list connect_global_net $vss -type tielo -all]
    }
}

proc pnr_layer_dir {layer} {
    set obj [get_db layers $layer]
    if {[llength $obj] != 1} {
        gf_die "layer '$layer' not found in the design database"
    }
    set dir [string tolower [get_db $obj .direction]]
    if {$dir ni {horizontal vertical}} {
        gf_die "layer $layer has direction '$dir'"
    }
    return $dir
}

proc pnr_rect {value} {
    set r [join $value]
    if {[llength $r] != 4} {
        gf_die "expected one rectangle, got '$value'"
    }
    return $r
}

proc pnr_file_text {file} {
    if {![file readable $file]} {
        return ""
    }
    set fh [open $file r]
    set text [read $fh]
    close $fh
    return $text
}

proc pnr_parse_count {file count_patterns zero_patterns} {
    set text [pnr_file_text $file]
    foreach pat $count_patterns {
        if {[regexp -nocase $pat $text -> n]} {
            return $n
        }
    }
    foreach pat $zero_patterns {
        if {[regexp -nocase $pat $text]} {
            return 0
        }
    }
    return "unknown"
}

proc pnr_marker_count {} {
    if {[catch {set n [llength [get_db markers]]}]} {
        return "unknown"
    }
    return $n
}

proc pnr_violations {parsed markers} {
    if {$parsed ne "unknown"} {
        return $parsed
    }
    return $markers
}

proc pnr_count_gate {name file parsed markers} {
    set n [pnr_violations $parsed $markers]
    if {$n eq "unknown"} {
        gf_gate $name 0 "could not read a violation count from $file; read the report"
    } else {
        gf_gate $name [expr {$n == 0}] "$n violations ($file)"
    }
    return $n
}

proc pnr_check_drc {file} {
    gf_soft {delete_drc_markers}
    check_drc -limit 100000 -out_file $file
    set parsed [pnr_parse_count $file {{Total Violations\s*:\s*(\d+)} {Verification Complete\s*:\s*(\d+)\s+Viols}} {{No DRC violations were found}}]
    set markers [pnr_marker_count]
    if {$::CFG(chip) && $parsed ne "unknown" && $parsed > 0} {
        lassign [chip_drc_ignored $file] total ignored
        if {$total == $parsed && $ignored > 0} {
            gf_note drc_pll_supply_vias "$ignored of $parsed markers ignored: forced via stacks onto the PLL supply pins (through the PLL's blockage, as in the TSMC reference); Calibre decides on these"
            set parsed [expr {$parsed - $ignored}]
            set markers $parsed
        }
    }
    return [list $parsed $markers]
}

proc pnr_well_ports {} {
    global PDK TECH
    if {[info exists ::PNR_WELL_PORTS]} {
        return $::PNR_WELL_PORTS
    }
    set ports [dict create]
    set fh [open $PDK(stdcell_lef) r]
    set macro ""
    set pin ""
    set use ""
    set layer ""
    while {[gets $fh line] >= 0} {
        set line [string trim $line]
        if {[regexp {^MACRO\s+(\S+)} $line -> macro]} {
            set pin ""
            continue
        }
        if {$macro eq ""} continue
        if {$pin eq ""} {
            if {[regexp {^PIN\s+(\S+)} $line -> pin]} {
                set use ""
                set layer ""
            } elseif {$line eq "END $macro"} {
                set macro ""
            }
            continue
        }
        if {[regexp {^USE\s+(\S+)} $line -> use]} continue
        if {[regexp {^LAYER\s+(\S+)} $line -> layer]} continue
        if {[regexp {^RECT\s+(?:MASK\s+\d+\s+)?(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)\s+(-?[0-9.]+)} $line -> x1 y1 x2 y2]} {
            if {[string toupper $use] in {POWER GROUND} && [lsearch -exact $TECH(well_layers) $layer] >= 0} {
                dict lappend ports $macro [list [expr {$x2 - $x1}] [expr {$y2 - $y1}]]
            }
            continue
        }
        if {$line eq "END $pin"} {
            set pin ""
        }
    }
    close $fh
    set ::PNR_WELL_PORTS $ports
    return $ports
}

proc pnr_is_well_terminal {inst w h} {
    set obj [get_db insts $inst]
    if {[llength $obj] != 1} {
        return 0
    }
    set cell [get_db $obj .base_cell.name]
    set ports [pnr_well_ports]
    if {![dict exists $ports $cell]} {
        return 0
    }
    foreach size [dict get $ports $cell] {
        lassign $size pw ph
        if {(abs($pw - $w) < 0.002 && abs($ph - $h) < 0.002) || (abs($pw - $h) < 0.002 && abs($ph - $w) < 0.002)} {
            return 1
        }
    }
    return 0
}

proc pnr_is_ring_inst {inst} {
    global TECH
    set obj [get_db insts $inst]
    if {[llength $obj] != 1} {
        return 0
    }
    set cell [get_db $obj .base_cell.name]
    foreach pat $TECH(io_ring_cells) {
        if {[string match $pat $cell]} {
            return 1
        }
    }
    return 0
}

proc pnr_connectivity_classify {file limit} {
    set pg [pnr_pg_nets]
    set real {}
    set n_well 0
    set n_stub 0
    set n_ring 0
    array set special {}
    set num {\(([-0-9.]+), ([-0-9.]+)\) \(([-0-9.]+), ([-0-9.]+)\)}
    foreach line [split [pnr_file_text $file] "\n"] {
        if {![regexp {^Net (\S+?)[,:]} $line -> net]} continue
        set is_pg [expr {[lsearch -exact $pg $net] >= 0}]
        if {$is_pg && [regexp "Pin: (.+)/(\[^/;\]+);.*unconnected terminal at $num" $line -> inst pin x1 y1 x2 y2]} {
            if {[pnr_is_well_terminal $inst [expr {$x2 - $x1}] [expr {$y2 - $y1}]]} {
                incr n_well
                continue
            }
            if {[pnr_is_ring_inst $inst]} {
                incr n_ring
                continue
            }
        } elseif {$is_pg && [string match "*has regular routing with opens*" $line]} {
            incr n_well
            continue
        } elseif {$is_pg && [string match "*dangling Wire*" $line]} {
            incr n_stub
            continue
        } elseif {$is_pg && [string match "*has special routes with opens*" $line]} {
            lappend special($net) $line
            continue
        }
        lappend real $line
    }
    foreach net [array names special] {
        if {[llength $special($net)] > 1} {
            lappend real {*}$special($net)
        }
    }
    set truncated 0
    if {[regexp {(\d+) total info\(s\) created} [pnr_file_text $file] -> total] && $total >= $limit} {
        set truncated 1
    }
    set fh [open $file.real w]
    foreach line $real {
        puts $fh $line
    }
    close $fh
    return [list [llength $real] $n_well $n_stub $truncated $n_ring]
}

proc pnr_check_connectivity {file args} {
    gf_soft {delete_drc_markers}
    set limit 200000
    if {[catch {check_connectivity {*}$args -error $limit -warning $limit -out_file $file}]} {
        set limit 1000
        check_connectivity {*}$args -out_file $file
    }
    return [pnr_connectivity_classify $file $limit]
}

proc pnr_connectivity_gate {name file result} {
    lassign $result n_real n_well n_stub truncated n_ring
    set detail "$n_real real problems; ignored: $n_well well-layer reports, $n_stub power stripe ends, $n_ring pad-ring supply pins ($file.real lists the real ones)"
    if {$truncated} {
        gf_gate $name 0 "the report hit its line limit, so problems may be hidden; $detail"
    } else {
        gf_gate $name [expr {$n_real == 0}] $detail
    }
}

proc pnr_check_antenna {file} {
    gf_soft {delete_drc_markers}
    check_process_antenna -out_file $file
    set parsed [pnr_parse_count $file {{Total number of process antenna violations\s*=\s*(\d+)} {(\d+)\s+process antenna violations}} {{No Violations Found} {No process antenna violations}}]
    return [list $parsed [pnr_marker_count]]
}

proc pnr_time {stage dir} {
    set flag -$stage
    gf_soft [list time_design $flag -report_dir $dir -report_prefix ${stage}_setup]
    if {$stage in {post_cts post_route}} {
        gf_soft [list time_design $flag -hold -report_dir $dir -report_prefix ${stage}_hold]
    }
}
