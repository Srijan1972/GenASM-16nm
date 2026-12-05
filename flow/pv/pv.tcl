if {![info exists ::env(GENASM_ROOT)]} {
    puts stderr "pv.tcl: GENASM_ROOT is not set"
    exit 2
}
if {[catch {source [file join $::env(GENASM_ROOT) flow common setup.tcl]} err]} {
    puts stderr "pv.tcl: $err"
    exit 1
}

proc pv_read {file} {
    set fh [open $file r]
    set text [read $fh]
    close $fh
    return $text
}

proc pv_lef_macros {lef} {
    set names {}
    foreach line [split [pv_read $lef] "\n"] {
        if {[regexp {^\s*MACRO\s+(\S+)} $line -> name]} {
            lappend names $name
        }
    }
    return $names
}

proc pv_ip_file {ip kind} {
    global PDK
    set key ${ip}_$kind
    if {![info exists PDK($key)]} {
        gf_die "pv: env/pdk.tcl has no PDK($key), needed for CFG(lvs_ips)"
    }
    if {![file readable $PDK($key)]} {
        gf_die "pv: cannot read $PDK($key)"
    }
    return $PDK($key)
}

proc pv_hcells {} {
    global CFG
    set out {}
    foreach ip $CFG(lvs_ips) {
        foreach cell [pv_lef_macros [pv_ip_file $ip lef]] {
            lappend out "$cell $cell"
        }
    }
    return $out
}

proc pv_match_any {name patterns} {
    foreach pat $patterns {
        if {[string match $pat $name]} {
            return 1
        }
    }
    return 0
}

proc pv_boxes {} {
    global CFG TECH
    set cells {}
    set origin ""
    if {[file readable $TECH(lab_lvs_runset)]} {
        foreach line [split [pv_read $TECH(lab_lvs_runset)] "\n"] {
            if {[regexp {^\s*LVS BOX\s+(\S+)\s+(\S+)} $line -> lay src] && $lay eq $src} {
                if {![pv_match_any $lay $TECH(lvs_box_drop)]} {
                    lappend cells $lay
                }
            }
        }
        set origin "[llength $cells] from the Lab runset"
    }
    if {[llength $cells] == 0} {
        foreach cell [pv_lef_macros [pv_ip_file stdcell lef]] {
            if {![pv_match_any $cell $TECH(lvs_nobox_cells)]} {
                lappend cells $cell
            }
        }
        set origin "[llength $cells] from the standard-cell LEF, the Lab runset was not readable"
    }
    set extra 0
    foreach cell $CFG(macro_cells) {
        if {[lsearch -exact $cells $cell] < 0} {
            lappend cells $cell
            incr extra
        }
    }
    set lines [list "// $origin, $extra design macros added"]
    foreach cell $cells {
        lappend lines "LVS BOX $cell $cell"
    }
    return $lines
}

proc pv_filter_spi {in out} {
    global TECH
    set logical {}
    foreach line [split [pv_read $in] "\n"] {
        if {[string index $line 0] eq "+" && [llength $logical]} {
            lset logical end [concat [lindex $logical end] [list $line]]
        } else {
            lappend logical [list $line]
        }
    }
    array set dropped {}
    set fh [open $out w]
    foreach group $logical {
        set first [lindex $group 0]
        set drop 0
        if {[string match -nocase x* $first]} {
            set text ""
            foreach line $group {
                append text " " [string trimleft $line +]
            }
            set tokens [regexp -all -inline {\S+} $text]
            set i [lsearch -exact $tokens {$PINS}]
            if {$i > 0} {
                set cell [lindex $tokens [expr {$i - 1}]]
            } else {
                set cell ""
                foreach tok $tokens {
                    if {[string first = $tok] < 0} {
                        set cell $tok
                    }
                }
            }
            if {[pv_match_any $cell $TECH(lvs_nobox_cells)]} {
                set drop 1
                if {![info exists dropped($cell)]} {
                    set dropped($cell) 0
                }
                incr dropped($cell)
            }
        }
        if {!$drop} {
            puts $fh [join $group "\n"]
        }
    }
    close $fh
    set total 0
    set kinds {}
    foreach cell [lsort [array names dropped]] {
        incr total $dropped($cell)
        lappend kinds "$cell $dropped($cell)"
    }
    return "$total instances of cells without devices left out of the source netlist: [join $kinds {, }]"
}

proc pv_summary {file {quiet 0}} {
    set res [dict create readable 0 total -1 flat -1 rules {} not_executed 0 checks 0]
    if {![file readable $file]} {
        return $res
    }
    set rules {}
    set sum 0
    foreach line [split [pv_read $file] "\n"] {
        if {[regexp {^\s*RULECHECK\s+(\S+)\s.*TOTAL Result Count\s*=\s*(\d+)\s*\((\d+)\)} $line -> rule n flat]} {
            dict incr res checks
            if {$n > 0} {
                lappend rules [list $rule $n $flat]
            }
            incr sum $n
        } elseif {[regexp {^\s*RULECHECK\s+\S+\s.*NOT EXECUTED} $line]} {
            dict incr res not_executed
        } elseif {[regexp {TOTAL (?:DRC|ERC) Results Generated:\s*(\d+)\s*\((\d+)\)} $line -> n flat]} {
            dict set res total $n
            dict set res flat $flat
            dict set res readable 1
        }
    }
    if {![dict get $res readable] && [dict get $res checks] > 0} {
        dict set res total $sum
        dict set res readable 1
        if {!$quiet} {
            gf_warn "[file tail $file] has no TOTAL Results Generated line; using the sum of its rule checks"
        }
    }
    dict set res rules [lsort -integer -decreasing -index 1 $rules]
    return $res
}

proc pv_waivers {} {
    global CFG
    set file [file join $CFG(root) flow pv drc_waivers.txt]
    set pats {}
    if {[file readable $file]} {
        foreach line [split [pv_read $file] "\n"] {
            set line [string trim $line]
            if {$line eq "" || [string index $line 0] eq "#"} continue
            if {[string match [lindex $line 0] $CFG(design)]} {
                lappend pats [lindex $line 1]
            }
        }
    }
    return $pats
}

proc pv_gate_drc {check label} {
    set file reports/$check.rep
    set res [pv_summary $file]
    if {![dict get $res readable]} {
        gf_gate ${label}_clean 0 "cannot read a result count from $file (see logs/$check.log)"
        return {}
    }
    set waivers [pv_waivers]
    set used {}
    set open 0
    set waived 0
    set open_rules {}
    set fh [open reports/${check}_violations.rpt w]
    puts $fh [format "%-40s %10s %10s  %s" rule results flat status]
    foreach r [dict get $res rules] {
        lassign $r rule n flat
        set status open
        foreach pat $waivers {
            if {[string match $pat $rule]} {
                set status waived
                lappend used $pat
                break
            }
        }
        if {$status eq "open"} {
            incr open $n
            lappend open_rules "$rule $n"
        } else {
            incr waived $n
        }
        puts $fh [format "%-40s %10d %10d  %s" $rule $n $flat $status]
    }
    close $fh
    set detail "$open results in [llength $open_rules] rule checks, $waived waived, [dict get $res checks] checks run"
    if {[llength $open_rules]} {
        append detail "; worst: [join [lrange $open_rules 0 4] {, }] (reports/${check}_violations.rpt)"
    }
    gf_gate ${label}_clean [expr {$open == 0}] $detail
    if {[dict get $res not_executed] > 0} {
        gf_note ${label}_not_executed "[dict get $res not_executed] rule checks not executed"
    }
    return $used
}

proc pv_notes {} {
    if {![file readable reports/pv_notes.txt]} return
    foreach line [split [pv_read reports/pv_notes.txt] "\n"] {
        set i [string first | $line]
        if {$i > 0} {
            gf_note [string range $line 0 [expr {$i - 1}]] [string range $line [expr {$i + 1}] end]
        }
    }
}

proc pv_has_file {file} {
    return [expr {[file exists $file] && [file size $file] > 0}]
}

proc pv_report_fill {} {
    global CFG
    set top $CFG(top)
    gf_gate merged_layout [pv_has_file outputs/$top.merged.oas.gz] "outputs/$top.merged.oas.gz"
    foreach kind {feol beol} {
        gf_gate dummy_$kind [file exists outputs/$top.dummy_$kind.oas.gz] "outputs/$top.dummy_$kind.oas.gz"
        set res [pv_summary reports/fill_$kind.sum]
        if {[dict get $res readable]} {
            gf_note fill_${kind}_results "[dict get $res total] results in the fill deck's summary"
        }
    }
    if {[llength $CFG(io_pads)]} {
        set moved ""
        if {[file readable logs/fill_seam.log]} {
            regexp {PV_INFO: (\d+) fill cells moved in total} [pv_read logs/fill_seam.log] -> moved
        }
        gf_gate corner_fill_checked [expr {$moved ne ""}] "logs/fill_seam.log"
    }
    gf_gate filled_layout [pv_has_file outputs/$top.filled.oas.gz] "outputs/$top.filled.oas.gz"
    if {[file readable logs/dummy_merge.log] && [regexp {PV_INFO: (\d+) dummy layouts merged} [pv_read logs/dummy_merge.log] -> n]} {
        if {$n < 2} {
            gf_warn "only $n of 2 dummy layouts had cells; check logs/fill_feol.log and logs/fill_beol.log"
        }
    }
}

proc pv_report_drc {} {
    set used [pv_gate_drc drc drc]
    if {[gf_env PV_ANTENNA 1] eq "1"} {
        set used [concat $used [pv_gate_drc ant antenna]]
    } else {
        gf_warn "the antenna deck was skipped (PV_ANTENNA=0)"
    }
    foreach pat [pv_waivers] {
        if {[lsearch -exact $used $pat] < 0} {
            gf_warn "flow/pv/drc_waivers.txt: '$pat' matched no failing rule check; remove it if it is stale"
        }
    }
}

proc pv_report_lvs {} {
    set file reports/lvs.rep
    if {![file readable $file]} {
        gf_gate lvs_correct 0 "$file was not written (see logs/lvs_compare.log)"
        return
    }
    set verdict "none"
    foreach line [split [pv_read $file] "\n"] {
        if {[regexp {#\s+(CORRECT|INCORRECT|NOT COMPARED)\s+#} $line -> v]} {
            set verdict $v
            break
        }
    }
    gf_gate lvs_correct [expr {$verdict eq "CORRECT"}] "verdict $verdict in $file"
    set res [pv_summary reports/erc.sum 1]
    if {[dict get $res readable]} {
        set n [dict get $res total]
        if {$n > 0} {
            set names {}
            foreach r [lrange [dict get $res rules] 0 4] {
                lappend names "[lindex $r 0] [lindex $r 1]"
            }
            gf_warn "ERC reports $n results (reports/erc.sum): [join $names {, }]"
        } else {
            gf_note erc "0 results"
        }
    }
}

set cmd [lindex $argv 0]
set arg [lindex $argv 1]
if {[catch {
    switch -- $cmd {
        tech {
            puts $TECH($arg)
        }
        gds_list {
            set out {}
            foreach key $CFG(gds_merge) {
                if {![file readable $PDK($key)]} {
                    gf_die "cannot read $PDK($key)"
                }
                lappend out $PDK($key)
            }
            puts [join $out " "]
        }
        quoted {
            set out {}
            foreach n $CFG($arg) {
                lappend out "\"$n\""
            }
            puts [join $out " "]
        }
        spi_includes {
            if {![file readable $PDK(calibre_lvs_added)]} {
                gf_die "cannot read $PDK(calibre_lvs_added)"
            }
            puts ".INCLUDE $PDK(calibre_lvs_added)"
            foreach ip $CFG(lvs_ips) {
                puts ".INCLUDE [pv_ip_file $ip spice]"
            }
        }
        filter_spi {
            puts [pv_filter_spi $arg [lindex $argv 2]]
        }
        hcell {
            puts [join [pv_hcells] "\n"]
        }
        box {
            puts [join [pv_boxes] "\n"]
        }
        report {
            pv_notes
            pv_report_$arg
            exit [gf_finish reports/summary.rpt]
        }
        default {
            gf_die "pv.tcl: unknown command '$cmd'"
        }
    }
} err]} {
    puts stderr "pv.tcl: $err"
    puts "FLOW_ERROR: $err"
    exit 1
}
