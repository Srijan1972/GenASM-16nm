source [file join $::env(GENASM_ROOT) flow common setup.tcl]

proc pwr_total {file} {
    if {![file readable $file]} {
        return ""
    }
    set fh [open $file r]
    set text [read $fh]
    close $fh
    if {[regexp {Total Power:\s+([-+0-9.eE]+)} $text -> p]} {
        return $p
    }
    return ""
}

proc pwr_block {file kind names} {
    if {![file readable $file]} {
        return ""
    }
    set fh [open $file r]
    set text [read $fh]
    close $fh
    set col [expr {$kind eq "hier" ? 4 : 6}]
    set sum 0.0
    set n 0
    set in 0
    set head [expr {$kind eq "hier" ? "Hierarchy" : "Instance"}]
    foreach line [split $text "\n"] {
        if {[string match "$head *" $line]} {
            set in 1
            continue
        }
        if {!$in || [catch {llength $line} len] || $len <= $col} continue
        if {[lsearch -exact $names [lindex $line 0]] < 0} continue
        set v [lindex $line $col]
        if {![string is double -strict $v]} continue
        set sum [expr {$sum + $v}]
        incr n
    }
    if {$n == 0} {
        return ""
    }
    return [list [format %.4g $sum] $n]
}

proc pwr_main {} {
    global PDK TECH CFG

    set top $CFG(top)
    file mkdir reports outputs

    set netlist $CFG(pnr_dir)/outputs/$top.v
    if {![file readable $netlist]} {
        gf_die "routed netlist not found: $netlist"
    }

    set_multi_cpu_usage -local_cpu [expr {min($CFG(threads), $TECH(power_cpus))}]
    set ::env(MMMC_STDCELL_FMT) ccs
    set ::env(MMMC_VIEWSET) power
    read_mmmc [file join $CFG(root) flow common mmmc.tcl]
    gf_read_lefs $PDK(lef_list)
    read_netlist $netlist -top $top
    init_design

    foreach rc [gf_rc_corners typ] {
        set spef $CFG(rc_dir)/outputs/$top.$rc.spef.gz
        if {![file readable $spef]} {
            gf_die "SPEF not found: $spef (run make rc DESIGN=$CFG(design))"
        }
        read_spef -rc_corner $rc $spef
    }

    set_interactive_constraint_modes [all_constraint_modes -active]
    set_propagated_clock [all_clocks]
    set_interactive_constraint_modes {}

    set view [lindex [lindex [gf_views power] 0] 0]
    if {$view eq ""} {
        gf_die "no typ corner in CFG(corners) to run power at"
    }
    set_db power_method static
    set_power_output_dir outputs

    set act [gf_env POWER_ACTIVITY ""]
    if {$act ne ""} {
        set fmt [gf_env POWER_ACTIVITY_FORMAT ""]
        if {$fmt eq ""} {
            switch -glob -- [string tolower $act] {
                *.vcd - *.vcd.gz { set fmt VCD }
                *.saif - *.saif.gz { set fmt SAIF }
                *.fsdb { set fmt FSDB }
                *.tcf - *.tcf.gz { set fmt TCF }
                *.shm { set fmt SHM }
                default { gf_die "cannot tell the format of POWER_ACTIVITY=$act: set POWER_ACTIVITY_FORMAT (VCD, SAIF, FSDB, TCF or SHM)" }
            }
        }
        set scope [gf_env POWER_SCOPE ""]
        if {$scope eq ""} {
            gf_die "POWER_ACTIVITY is set but POWER_SCOPE is not: give the instance path of $top in the simulation, for example tb/dut"
        }
        set cmd [list read_activity_file -format $fmt -scope $scope]
        foreach {var opt} {POWER_START -start POWER_END -end} {
            set v [gf_env $var ""]
            if {$v ne ""} {
                lappend cmd $opt $v
            }
        }
        lappend cmd $act
        eval $cmd
        gf_note activity "$fmt file $act, scope $scope"
    } else {
        set_default_switching_activity -input_activity $TECH(power_input_activity) -sequential_activity $TECH(power_sequential_activity)
        gf_note activity "vectorless: input activity $TECH(power_input_activity), sequential activity $TECH(power_sequential_activity) (TECH(power_*_activity))"
    }
    gf_note view $view

    report_power -view $view -out_file reports/power.rpt -power_unit mW -no_wrap -print_memory_power
    set total [pwr_total reports/power.rpt]
    gf_gate power_report [expr {$total ne ""}] "reports/power.rpt, total $total mW against the $CFG(power_budget_mw) mW budget"

    foreach {label kind what} $CFG(power_blocks) {
        set file reports/power_$label.rpt
        set names $what
        if {$kind eq "hier" && [string match {*[*]*} $what]} {
            set names {}
            if {![gf_soft [list set names [get_db [get_db hinsts $what] .name]]] || [llength $names] == 0} {
                gf_warn "power block $label: no hierarchical instance matches $what"
                continue
            }
        }
        if {$kind eq "hier"} {
            set opt -hierarchical_instances
        } else {
            set opt -insts
        }
        if {![gf_soft [list report_power -view $view $opt $names -out_file $file -power_unit mW -no_wrap]]} continue
        set hit [pwr_block $file $kind $names]
        if {$hit eq ""} {
            gf_warn "power block $label: none of its [llength $names] instances found in the block table of $file"
        } else {
            lassign $hit p n
            set share ""
            if {$total ne "" && $total > 0} {
                set share ", [format %.1f [expr {100.0 * $p / $total}]] % of the total"
            }
            gf_note power_block_$label "$p mW$share, $n of [llength $names] instances ($file)"
        }
    }
}

set code 1
if {[catch {pwr_main} err]} {
    puts "FLOW_ERROR: $err"
    puts $::errorInfo
} else {
    set code [gf_finish reports/summary.rpt]
}
exit $code
