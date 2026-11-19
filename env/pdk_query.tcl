#!/usr/bin/env tclsh
# env/pdk_query.tcl -- read env/pdk.tcl from shell scripts.
#
#   tclsh env/pdk_query.tcl <key>              print PDK(<key>), e.g. calibre_drc, tech_lef
#   tclsh env/pdk_query.tcl lib <ip> <corner>  print one timing library (ip: stdcell|sram|io|pll)
#   tclsh env/pdk_query.tcl -list              print every key and its path
#   tclsh env/pdk_query.tcl -check             verify that every path and every corner library exists
#
# Example (bash): DRC_DECK=$(tclsh "$GENASM_ROOT/env/pdk_query.tcl" calibre_drc)

source [file join [file dirname [file normalize [info script]]] pdk.tcl]

proc usage {} {
    puts stderr "usage: pdk_query.tcl <key> | lib <ip> <corner> | -list | -check"
    exit 2
}

if {[llength $argv] == 0} usage
set cmd [lindex $argv 0]

switch -- $cmd {
    -list {
        foreach k [lsort [array names PDK]] { puts [format "%-20s %s" $k $PDK($k)] }
    }
    -check {
        set missing 0
        set n 0
        foreach k [lsort [array names PDK]] {
            if {$k in {dont_use lef_list gds_list}} continue
            incr n
            if {![file readable $PDK($k)]} {
                puts "  MISSING  $k -> $PDK($k)"
                incr missing
            }
        }
        foreach {name sc sr io} $PDK_CORNERS {
            foreach ip {stdcell sram io pll} {
                foreach fmt [expr {$ip eq "stdcell" ? {lib db ccs} : {lib}}] {
                    incr n
                    set f [pdk_lib $ip $name $fmt]
                    if {![file readable $f]} { puts "  MISSING  $ip/$name/$fmt -> $f"; incr missing }
                }
            }
        }
        if {$missing} {
            puts "  $missing of $n PDK files missing or unreadable"
            exit 1
        }
        puts "  ok    all $n PDK files readable ($PDK_ROOT)"
    }
    lib {
        if {[llength $argv] != 3} usage
        puts [pdk_lib [lindex $argv 1] [lindex $argv 2]]
    }
    default {
        if {![info exists PDK($cmd)]} {
            puts stderr "pdk_query.tcl: no key '$cmd' (try -list)"
            exit 1
        }
        puts $PDK($cmd)
    }
}
