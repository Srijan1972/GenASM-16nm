array unset TECH
array set TECH {}

set TECH(process_node)      16
set TECH(site)              core
set TECH(filler_site)       gacore
set TECH(route_bottom)      M2
set TECH(route_top)         M9
set TECH(route_bottom_num)  2
set TECH(route_top_num)     9

set TECH(qrc_map_drop)      {}

set TECH(lab_common_enable) [gf_env PNR_LAB_COMMON 1]
set TECH(lab_common_file)   $ADFP_LAB/Work/top/02_netlist_to_gds/scr/aprCommonSetting_N16.tcl

set TECH(well_layers) {NW PW}

set TECH(pg_pin_map) {
    VDD {VDD VDDM VPP TVDD}
    VSS {VSS VBB}
}

set TECH(endcap) {
    left_edge          BOUNDARY_RIGHTBWP20P90LVT
    right_edge         BOUNDARY_LEFTBWP20P90LVT
    left_top_corner    BOUNDARY_PCORNERBWP20P90LVT
    left_bottom_corner BOUNDARY_NCORNERBWP20P90LVT
    top_edge           {BOUNDARY_PROW1BWP20P90LVT BOUNDARY_PROW2BWP20P90LVT BOUNDARY_PROW3BWP20P90LVT BOUNDARY_PROW4BWP20P90LVT}
    bottom_edge        {BOUNDARY_NROW1BWP20P90LVT BOUNDARY_NROW2BWP20P90LVT BOUNDARY_NROW3BWP20P90LVT BOUNDARY_NROW4BWP20P90LVT}
    left_top_edge      FILL3BWP20P90LVT
    left_bottom_edge   FILL3BWP20P90LVT
    right_top_edge     FILL3BWP20P90LVT
    right_bottom_edge  FILL3BWP20P90LVT
}

set TECH(tap_cell)        TAPCELLBWP20P90LVT
set TECH(tap_interval)    50.76
set TECH(tap_rule)        50.76
set TECH(tap_bottom_cell) BOUNDARY_NTAPBWP20P90LVT
set TECH(tap_top_cell)    BOUNDARY_PTAPBWP20P90LVT

set TECH(fp_flip)      s
set TECH(fp_first_row) mx

set TECH(tie_cells) {TIEHBWP16P90 TIELBWP16P90}

set TECH(pg_rail_layer) M1
set TECH(pg_mesh) {
    M9  0.45 0.9 14.4 9.6
    M10 1.8  1.8 14.4 3.6
    M11 1.8  1.8 14.4 3.6
}

set TECH(cts_inverters) {
    CKND2BWP16P90LVT CKND4BWP16P90LVT CKND8BWP16P90LVT CKND12BWP16P90LVT CKND16BWP16P90LVT
}
set TECH(cts_buffers)       {CKBD4BWP16P90LVT CKBD8BWP16P90LVT CKBD12BWP16P90LVT CKBD16BWP16P90LVT}
set TECH(cts_gates)         {CKLNQD*BWP16P90LVT}
set TECH(cts_logic)         {CKMUX2D*BWP16P90LVT CKMUX2D*BWP16P90 CKAN2D*BWP16P90LVT CKND2D*BWP16P90LVT CKOR2D*BWP16P90LVT CKXOR2D*BWP16P90LVT}
set TECH(cts_trunk_rule)    TrunkNDR
set TECH(cts_trunk_layers)  {M8 M9}
set TECH(cts_trunk_shield)  VSS
set TECH(cts_leaf_rule)     LeafNDR
set TECH(cts_leaf_layers)   {M4 M7}
set TECH(cts_target_skew)   0.03
set TECH(cts_max_trans)     0.08

set TECH(hold_cells) {
    BUFFD1BWP20P90 BUFFD2BWP20P90 BUFFD1BWP20P90LVT BUFFD2BWP20P90LVT
    DEL025*BWP20P90 DEL050*BWP20P90 DEL075*BWP20P90
    DEL025*BWP20P90LVT DEL050*BWP20P90LVT DEL075*BWP20P90LVT
}

set TECH(hold_margin) 0.010

set TECH(antenna_cells) {ANTENNABWP16P90*}

set TECH(filler_cells) {
    DCAP*BWP16P90 DCAP*BWP16P90LVT DCAP*BWP20P90 DCAP*BWP20P90LVT
    FILL*BWP16P90 FILL*BWP16P90LVT FILL*BWP20P90 FILL*BWP20P90LVT
}

set TECH(lvs_exclude_cells) {FILL*BWP16P90 FILL*BWP16P90LVT FILL*BWP20P90 FILL*BWP20P90LVT}

set TECH(gds_unit)          1000
set TECH(pr_boundary_layer) 108.250
set TECH(lab_lvs_runset)    $ADFP_LAB/Work/top/03_signoff/03_pv/02_lvs/scr/runset.cmd
set TECH(lvs_box_drop)      {BoomTile}
set TECH(lvs_nobox_cells)   {BOUNDARY_* FILL* TAPCELL*}

set TECH(preflight_required_cells) {
    CKMUX2D8BWP16P90 CKLNQD1BWP16P90LVT
}
