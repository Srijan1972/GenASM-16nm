proc pnr_step_export {} {
    global PDK TECH CFG

    set top $CFG(top)

    write_netlist outputs/$top.v
    gf_gate netlist_written [expr {[file exists outputs/$top.v] && [file size outputs/$top.v] > 0}] "outputs/$top.v"

    set exclude [gf_cells $TECH(lvs_exclude_cells) 0]
    if {![gf_soft [list write_netlist outputs/$top.lvs.v -top_module_first -top_module $top -phys -exclude_insts_of_cells $exclude]]} {
        gf_warn "the LVS netlist was not written; it is needed for task H-7"
    }

    gf_try [list write_def -routing outputs/$top.def.gz] [list write_def outputs/$top.def.gz]
    gf_gate def_written [file exists outputs/$top.def.gz] "outputs/$top.def.gz"

    if {$CFG(chip)} {
        gf_soft {eval_legacy {setStreamOutMode -virtualConnection false -labelAllPinShape true}}
    }
    set merge {}
    foreach key $CFG(gds_merge) {
        lappend merge $PDK($key)
    }
    set dbu $TECH(gds_unit)
    set cmd [list write_stream -mode ALL -format stream -map_file $PDK(gds_map) -merge $merge]
    gf_try [concat $cmd [list -unit $dbu outputs/$top.gds.gz]] [concat $cmd [list -units $dbu outputs/$top.gds.gz]]
    gf_gate gds_written [file exists outputs/$top.gds.gz] "outputs/$top.gds.gz, $dbu units per micron (LEF database: [gf_lef_dbu $PDK(tech_lef)])"

    gf_soft {write_sdc > outputs/$top.pnr.sdc}
}
