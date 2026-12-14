namespace eval ::gf {
    variable warnings {}
    variable failures {}
    variable gates {}
    variable t0 [clock seconds]
    variable step_t0 [clock seconds]
}

proc gf_env {name default} {
    if {[info exists ::env($name)] && $::env($name) ne ""} {
        return $::env($name)
    }
    return $default
}

proc gf_log {msg} {
    puts "FLOW: $msg"
}

proc gf_warn {msg} {
    lappend ::gf::warnings $msg
    puts "FLOW_WARN: $msg"
}

proc gf_fail {msg} {
    lappend ::gf::failures $msg
    puts "FLOW_FAIL: $msg"
}

proc gf_die {msg} {
    return -code error $msg
}

proc gf_soft {script} {
    if {[catch {uplevel 1 $script} err]} {
        set first [string trim [lindex [split [string trim $script] "\n"] 0]]
        gf_warn "optional command failed: $first :: [lindex [split $err "\n"] 0]"
        return 0
    }
    return 1
}

proc gf_try {args} {
    set errs {}
    foreach script $args {
        if {![catch {uplevel 1 $script} err]} {
            return $script
        }
        lappend errs "[string trim $script] :: [lindex [split $err "\n"] 0]"
    }
    gf_die "none of the alternatives worked: [join $errs " | "]"
}

proc gf_gate {name ok detail} {
    lappend ::gf::gates [list $name [expr {$ok ? "PASS" : "FAIL"}] $detail]
    if {$ok} {
        puts "FLOW_GATE: PASS $name: $detail"
    } else {
        gf_fail "$name: $detail"
    }
}

proc gf_note {name detail} {
    lappend ::gf::gates [list $name "INFO" $detail]
    puts "FLOW_INFO: $name: $detail"
}

proc gf_step_begin {name} {
    set ::gf::step_t0 [clock seconds]
    puts "FLOW: ==== step $name begin [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
}

proc gf_step_end {name} {
    set dt [expr {[clock seconds] - $::gf::step_t0}]
    gf_note "runtime_$name" "${dt} s"
    puts "FLOW: ==== step $name end (${dt} s)"
}

proc gf_finish {summary_file} {
    set fh [open $summary_file w]
    puts $fh "design   $::CFG(design)"
    puts $fh "top      $::CFG(top)"
    puts $fh "ms       $::CFG(ms)"
    puts $fh "date     [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
    puts $fh "runtime  [expr {[clock seconds] - $::gf::t0}] s"
    puts $fh ""
    foreach g $::gf::gates {
        lassign $g name status detail
        puts $fh [format "%-5s %-28s %s" $status $name $detail]
    }
    puts $fh ""
    puts $fh "warnings [llength $::gf::warnings]"
    foreach w $::gf::warnings {
        puts $fh "  WARN $w"
    }
    puts $fh "failures [llength $::gf::failures]"
    foreach f $::gf::failures {
        puts $fh "  FAIL $f"
    }
    set status [expr {[llength $::gf::failures] == 0 ? "PASS" : "FAIL"}]
    puts $fh ""
    puts $fh "result   $status"
    close $fh
    puts "FLOW: summary written to $summary_file"
    puts "FLOW_RESULT: $status ([llength $::gf::failures] failures, [llength $::gf::warnings] warnings)"
    return [expr {$status eq "PASS" ? 0 : 1}]
}

proc gf_subst_env {text} {
    set out $text
    while {[regexp {\$\{?([A-Za-z_][A-Za-z0-9_]*)\}?} $out match name]} {
        if {![info exists ::env($name)]} {
            gf_die "file list references \$$name, which is not set in the environment"
        }
        set idx [string first $match $out]
        set out [string replace $out $idx [expr {$idx + [string length $match] - 1}] $::env($name)]
    }
    return $out
}

proc gf_filelist {file} {
    if {![file readable $file]} {
        gf_die "file list not readable: $file"
    }
    set files {}
    set incdirs {}
    set defines {}
    set fh [open $file r]
    set text [read $fh]
    close $fh
    foreach line [split $text "\n"] {
        regsub {//.*$} $line {} line
        regsub {^\s*#.*$} $line {} line
        set line [string trim $line]
        if {$line eq ""} continue
        set line [gf_subst_env $line]
        set toks [regexp -all -inline {\S+} $line]
        set i 0
        while {$i < [llength $toks]} {
            set t [lindex $toks $i]
            if {$t eq "-f" || $t eq "-F"} {
                incr i
                set sub [gf_filelist [lindex $toks $i]]
                lappend files {*}[dict get $sub files]
                lappend incdirs {*}[dict get $sub incdirs]
                lappend defines {*}[dict get $sub defines]
            } elseif {[string match "+incdir+*" $t]} {
                foreach d [split [string range $t 8 end] "+"] {
                    if {$d ne ""} { lappend incdirs $d }
                }
            } elseif {[string match "+define+*" $t]} {
                foreach d [split [string range $t 8 end] "+"] {
                    if {$d ne ""} { lappend defines $d }
                }
            } elseif {[string match "-*" $t] || [string match "+*" $t]} {
                gf_die "file list $file: unsupported option $t"
            } else {
                if {![file readable $t]} {
                    gf_die "file list $file: source file not readable: $t"
                }
                lappend files $t
            }
            incr i
        }
    }
    return [dict create files $files incdirs $incdirs defines $defines]
}

proc gf_cells {patterns {required 1}} {
    set names {}
    foreach pat $patterns {
        set objs [get_db base_cells $pat]
        if {[llength $objs] == 0} {
            if {$required} {
                gf_die "no library cell matches '$pat' (flow/common/tech.tcl)"
            }
            continue
        }
        foreach n [get_db $objs .name] {
            if {[lsearch -exact $names $n] < 0} {
                lappend names $n
            }
        }
    }
    return $names
}

proc gf_dont_use {patterns value} {
    set n 0
    foreach pat $patterns {
        set cells [get_db lib_cells */$pat]
        if {[llength $cells]} {
            set_dont_use $cells $value
            incr n [llength $cells]
        }
    }
    return $n
}

proc gf_read_lefs {lefs} {
    gf_try [list read_physical -lef $lefs] [list read_physical -lefs $lefs]
}

proc gf_qrc_map {} {
    global PDK TECH
    set src $PDK(qrc_layer_map)
    if {![llength $TECH(qrc_map_drop)]} {
        return $src
    }
    set fh [open $src r]
    set lines [split [read $fh] "\n"]
    close $fh
    set keep {}
    set dropped 0
    foreach line $lines {
        set hit 0
        foreach word $TECH(qrc_map_drop) {
            if {[regexp "(^|\\s)${word}(\\s|\$)" $line]} {
                set hit 1
            }
        }
        if {$hit} {
            incr dropped
        } else {
            lappend keep $line
        }
    }
    file mkdir outputs
    set out [file normalize outputs/qrc_layer.map]
    set fh [open $out w]
    puts -nonewline $fh [join $keep "\n"]
    close $fh
    gf_log "QRC layer map: $dropped line(s) naming $TECH(qrc_map_drop) dropped, written to $out"
    return $out
}

proc gf_lef_dbu {tech_lef} {
    set fh [open $tech_lef r]
    set dbu ""
    while {[gets $fh line] >= 0} {
        if {[regexp {^\s*DATABASE\s+MICRONS\s+([0-9]+)} $line -> dbu]} break
    }
    close $fh
    if {$dbu eq ""} {
        gf_die "DATABASE MICRONS not found in $tech_lef"
    }
    return $dbu
}

proc gf_views {which} {
    set setup {}
    set hold {}
    switch -- $which {
        pnr {
            set setup $::CFG(pnr_setup_views)
            set hold  $::CFG(pnr_hold_views)
        }
        sta - all {
            foreach mode $::CFG(modes) {
                foreach {view corner rc temp kind} $::CFG(corners) {
                    if {$kind eq "setup"} { lappend setup ${mode}_$view }
                    if {$kind eq "hold"}  { lappend hold  ${mode}_$view }
                }
            }
            if {$which eq "all"} {
                foreach {view corner rc temp kind} $::CFG(corners) {
                    if {$kind eq "typ"} { lappend setup [lindex $::CFG(modes) 0]_$view }
                }
            }
        }
        power {
            foreach {view corner rc temp kind} $::CFG(corners) {
                if {$kind eq "typ"} {
                    lappend setup [lindex $::CFG(modes) 0]_$view
                    lappend hold  [lindex $::CFG(modes) 0]_$view
                }
            }
        }
        default {
            gf_die "gf_views: unknown view set '$which' (pnr|sta|power|all)"
        }
    }
    return [list $setup $hold]
}

proc gf_rc_name {rc temp} {
    return "rc_${rc}_[string map {- m} $temp]"
}

proc gf_rc_corners {{kinds {setup hold typ}}} {
    set out {}
    foreach {view corner rc temp kind} $::CFG(corners) {
        if {[lsearch -exact $kinds $kind] < 0} continue
        set name [gf_rc_name $rc $temp]
        if {[lsearch -exact $out $name] < 0} {
            lappend out $name
        }
    }
    return $out
}

proc gf_wns {check view} {
    set flag [expr {$check eq "setup" ? "-late" : "-early"}]
    if {[catch {set paths [report_timing $flag -view $view -max_paths 1 -collection]} err]} {
        return [list NA [lindex [split $err "\n"] 0]]
    }
    if {[sizeof_collection $paths] == 0} {
        return [list NA "no constrained paths"]
    }
    return [list [get_property [index_collection $paths 0] slack] ""]
}

proc gf_timing_gates {prefix setup_views hold_views} {
    foreach {check views} [list setup $setup_views hold $hold_views] {
        foreach view $views {
            lassign [gf_wns $check $view] slack why
            if {$slack eq "NA"} {
                gf_gate "${prefix}_${check}_$view" 0 "no slack available ($why)"
            } else {
                set negative [expr {$slack < 0.0 || [string index [string trim $slack] 0] eq "-"}]
                gf_gate "${prefix}_${check}_$view" [expr {!$negative}] "worst slack $slack"
            }
        }
    }
}

proc gf_report_records {lines views {restvar ""}} {
    set recs {}
    set cur {}
    foreach line $lines {
        set t [string trim $line]
        if {$t eq ""} {
            continue
        }
        if {[regexp {^-+$} $t]} {
            set cur {}
            continue
        }
        foreach tok [regexp -all -inline {\S+} $t] {
            lappend cur $tok
            if {[lsearch -exact $views $tok] >= 0} {
                lappend recs $cur
                set cur {}
            }
        }
    }
    if {$restvar ne ""} {
        upvar 1 $restvar rest
        set rest $cur
    }
    return $recs
}

proc gf_unconstrained_endpoints {text views} {
    set message "Unconstrained signal arriving at end point"
    set summary 0
    regexp {uncons_endpoint\s+Unconstrained signal arriving at end point\s+(\d+)} $text -> summary
    set records 0
    set pins [dict create]
    set idx [string first "TIMING CHECK DETAIL" $text]
    if {$idx >= 0} {
        foreach rec [gf_report_records [split [string range $text $idx end] "\n"] $views] {
            if {[llength $rec] != 8 || [join [lrange $rec 1 6] " "] ne $message} {
                continue
            }
            incr records
            dict lappend pins [lindex $rec 0] [lindex $rec end]
        }
    }
    return [list $summary $records $pins]
}

proc gf_drv_violations {text views type} {
    set lines {}
    set found 0
    set in 0
    foreach line [split $text "\n"] {
        if {[regexp {^\s*Check type\s*:\s*(\S+)} $line -> name]} {
            set in [expr {$name eq $type}]
            if {$in} {
                set found 1
            }
            continue
        }
        if {$in} {
            lappend lines $line
        }
    }
    if {!$found} {
        return [list unknown "no section for $type" "" ""]
    }
    set count 0
    set skipped 0
    set worst ""
    set where ""
    foreach rec [gf_report_records $lines $views rest] {
        lassign $rec pin required actual slack view
        if {[llength $rec] != 5 || ![string is double -strict $required] || ![string is double -strict $actual] || ![string is double -strict $slack]} {
            incr skipped
            continue
        }
        incr count
        if {$worst eq "" || $slack < $worst} {
            set worst $slack
            set where "$pin, $actual against $required in $view"
        }
    }
    if {$count == 0 && ![regexp -nocase {No (Violations|violating|paths)} [join $lines "\n"]]} {
        return [list unknown "the $type section has neither violations nor a no-violations line" "" ""]
    }
    if {$skipped > 0 || ($count > 0 && [llength $rest] > 0)} {
        return [list unknown "$count rows read in the $type section, $skipped rows and [llength $rest] trailing words not understood" "" ""]
    }
    return [list $count "" $worst $where]
}

proc gf_drv_gates {prefix file views gate} {
    set text ""
    if {[file readable $file]} {
        set fh [open $file r]
        set text [read $fh]
        close $fh
    }
    foreach type {max_transition max_capacitance max_fanout} {
        lassign [gf_drv_violations $text $views $type] count why worst where
        if {$count eq "unknown"} {
            set ok 0
            set detail "could not be read from $file ($why)"
        } elseif {$count == 0} {
            set ok 1
            set detail "0 violations"
        } else {
            set ok 0
            set detail "$count violations, worst slack $worst ns ($where)"
        }
        if {$gate} {
            gf_gate "${prefix}_$type" $ok $detail
        } else {
            gf_note "${prefix}_$type" $detail
        }
    }
}

proc gf_macro_halo {name} {
    foreach {inst halo} $::CFG(macro_halos) {
        if {$inst eq $name} {
            return $halo
        }
    }
    return [list $::CFG(macro_halo) $::CFG(macro_halo)]
}

proc gf_bump_table {origins array pitch assign} {
    lassign $array rows cols
    set out {}
    array set seen {}
    foreach {name role net} $assign {
        if {![regexp {^([A-Za-z]+)_(\d+)_(\d+)$} $name -> grid r c]} {
            gf_die "bump name '$name' is not <grid>_<row>_<column>"
        }
        if {![dict exists $origins $grid]} {
            gf_die "bump $name: no origin for grid $grid"
        }
        if {$r < 1 || $r > $rows || $c < 1 || $c > $cols} {
            gf_die "bump $name is outside the $rows x $cols array"
        }
        if {[info exists seen($name)]} {
            gf_die "bump $name is listed twice"
        }
        if {$role ni {pad mesh none}} {
            gf_die "bump $name: role '$role' is not pad, mesh or none"
        }
        set seen($name) 1
        lassign [dict get $origins $grid] x0 y0
        set x [format %.3f [expr {$x0 + ($c - 1) * $pitch}]]
        set y [format %.3f [expr {$y0 + ($r - 1) * $pitch}]]
        lappend out [list $name $x $y $role $net]
    }
    set want [expr {$rows * $cols * [dict size $origins]}]
    if {[llength $out] != $want} {
        gf_die "the bump table has [llength $out] entries, the arrays hold $want"
    }
    return $out
}
