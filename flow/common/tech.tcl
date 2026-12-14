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
    VDD    {VDD VDDM VPP TVDD}
    VSS    {VSS VBB AHVSS DVSS}
    VDDPST {VDDPST}
    AVDD   {AHVDD}
    DVDD   {DVDD}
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
set TECH(fp_first_row) r0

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
set TECH(cts_source_max_cap) {clk_pll 0.027}

set TECH(hold_cells) {
    BUFFD1BWP20P90 BUFFD2BWP20P90 BUFFD1BWP20P90LVT BUFFD2BWP20P90LVT
    DEL025*BWP20P90 DEL050*BWP20P90 DEL075*BWP20P90
    DEL025*BWP20P90LVT DEL050*BWP20P90LVT DEL075*BWP20P90LVT
}

set TECH(hold_margin) 0.010
set TECH(drv_margin) 0.22
set TECH(route_fix_rounds) 4

set TECH(antenna_cells) {ANTENNABWP16P90*}

set TECH(filler_cells) {
    DCAP*BWP16P90 DCAP*BWP16P90LVT DCAP*BWP20P90 DCAP*BWP20P90LVT
    FILL*BWP16P90 FILL*BWP16P90LVT FILL*BWP20P90 FILL*BWP20P90LVT
}

set TECH(lvs_exclude_cells) {FILL*BWP16P90 FILL*BWP16P90LVT FILL*BWP20P90 FILL*BWP20P90LVT PFILLER* PCORNER}

set TECH(gds_unit)          1000
set TECH(pr_boundary_layer) 108.250
set TECH(lab_lvs_runset)    $ADFP_LAB/Work/top/03_signoff/03_pv/02_lvs/scr/runset.cmd
set TECH(lvs_box_drop)      {BoomTile}
set TECH(lvs_nobox_cells)   {BOUNDARY_* FILL* TAPCELL*}

set TECH(preflight_required_cells) {
    CKMUX2D8BWP16P90 CKLNQD1BWP16P90LVT
}

set TECH(chip_pg_mesh_top) {
    {M10 2.7  9.216 pll  {VDD 6.714 VSS 2.106} M9 M10}
    {M11 7.2  20.0  pll  {VSS 18.94 VDD 8.94}  M10 M11}
}
set TECH(chip_pg_mesh_low) {
    {M9  0.45 14.4  core {VDD 9.6 VSS 10.95}   M1 M10}
}
set TECH(pg_rail_via_range) {M1 M2}

set TECH(io_pad_depth)    49.968
set TECH(io_corner_size)  78.864
set TECH(io_corner_cell)  PCORNER
set TECH(io_signal_cell)  PDCDG
set TECH(io_core_cell)    PVDD1CDGM
set TECH(io_post_cell)    PVDD2CDGM
set TECH(io_post_net)     VDDPST
set TECH(io_filler_cells) {PFILLER10080 PFILLER01008 PFILLER00048 PFILLER00001}
set TECH(io_ring_cells)   {PDCDG_* PVDD1CDGM_* PVDD2CDGM_* PCORNER PFILLER* PRCUT_*}
set TECH(io_side) {
    bottom {_V r0   my   r0}
    right  {_H r90  my90 r90}
    top    {_V r180 mx   r180}
    left   {_H r270 mx90 r270}
}
set TECH(io_corner_orient) {bl r0 br my tr r180 tl mx}
set TECH(io_grid)          {0.09 0.576}
set TECH(fill_seam_cells)  {*Cell3WiIMP}
set TECH(fill_seam_gap)    0.672
set TECH(fill_seam_reach)  0.48
set TECH(fill_seam_step)   0.48
set TECH(io_corner_filler)        PFILLER10080
set TECH(io_corner_filler_width)  10.08
set TECH(io_corner_filler_orient) {bl mx90 br r90 tr my90 tl r270}

set TECH(bump_cell)       PAD80APB_LF_BU
set TECH(bump_size)       84.0
set TECH(bump_pitch)      214.0
set TECH(bump_rv_layer)   RV
set TECH(ap_layer)        AP
set TECH(ap_below_layer)  M11
set TECH(ap_route_width)  10
set TECH(ap_route_style)  45DegreeRoute
set TECH(ap_check_space)  2.0
set TECH(ap_pg_half)      {106.0 52.0}
set TECH(ap_pg_stripes) {
    h 24 -13
    h 24 13
    h 12 -46
    h 12 46
    v 4  -20
    v 4  20
}

set TECH(pll_cell)        N16ADFP_PLL
set TECH(pll_orient)      r180
set TECH(pll_halo)        {10.08 10.368}
set TECH(pll_pg_islands) {
    AVDD {-3.96 -4.77 119.34 80.73}   {-1.26 -2.07 115.74 78.93}
    DVDD {-3.96 188.73 119.34 296.73} {-1.26 191.43 115.74 294.93}
}
set TECH(pll_pg_via_strip)  {0.0 0.0 5.0 360.0}
set TECH(pll_pg_via_layers) {M10 M3}
set TECH(pll_pg_via_swaps)      {VIA7 VIA78_4cut VIA8 VIA89_4cut}
set TECH(pll_pg_via_swap_names) {VIAGEN78_2 VIA78_4cut VIAGEN89_2 VIA89_4cut}
set TECH(pll_pg_bumps) {
    AVDD {9.3 27.684}
    DVDD {9.3 241.684}
    VSS  {116.3 134.684}
    VSS  {116.3 348.684}
}

set TECH(power_input_activity)      0.2
set TECH(power_sequential_activity) 0.2
set TECH(power_cpus)                8
