set MS [gf_env MS m0]

array unset CFG_DEFAULT_DESIGN
array set CFG_DEFAULT_DESIGN {
    m0 pc_top
}
if {![info exists CFG_DEFAULT_DESIGN($MS)]} {
    gf_die "design_config: no designs defined for MS=$MS"
}
set DESIGN [gf_env DESIGN $CFG_DEFAULT_DESIGN($MS)]

array unset CFG
array set CFG {}

set CFG(ms)      $MS
set CFG(design)  $DESIGN
set CFG(root)    $::env(GENASM_ROOT)
set CFG(runs)    $CFG(root)/runs/$MS
set CFG(threads) [gf_env THREADS 16]

set CFG(corners) {
    setup_ssm40 ss0p72vm40c worst -40 setup
    setup_ss125 ss0p72v125c worst 125 setup
    hold_ff125  ff0p88v125c best  125 hold
    hold_ffm40  ff0p88vm40c best  -40 hold
    typ_tt25    tt0p8v25c   worst 25  typ
}

set CFG(unconstrained_ok) {}
set CFG(preserve_insts) {}
set CFG(macro_cells)    {}
set CFG(macros)         {}
set CFG(macro_halo)     2.0
set CFG(macro_halos)    {}
set CFG(core_pg_nets)   {VDD VSS}
set CFG(io_pads)        {}
set CFG(bumps)          {}
set CFG(ap_ties)        {}
set CFG(power_nets)     {VDD}
set CFG(ground_nets)    {VSS}
set CFG(gds_merge)      {stdcell_gds sram_gds}
set CFG(lvs_ips)        {stdcell sram}
set CFG(fp_study)       0

switch -- "$MS/$DESIGN" {
    m0/pc0_core {
        set CFG(top)       pc0_core
        set CFG(chip)      0
        set CFG(filelist)  $CFG(root)/rtl/filelists/pc0.f
        set CFG(modes)     {func}
        set CFG(sdc,func)  [list $CFG(root)/flow/syn/constraints/pc0_core.sdc]

        set CFG(pnr_setup_views) {func_setup_ssm40 func_setup_ss125}
        set CFG(pnr_hold_views)  {func_hold_ff125 func_hold_ffm40}

        set CFG(macro_cells) {TS1N16ADFPCLLLVTA128X64M4SWSHOD}
        set CFG(fp_die)      {72.0 187.2}
        set CFG(fp_margin)   {6.03 5.76 6.03 6.336}
        set CFG(macros) {
            {u_sram/u_mem TS1N16ADFPCLLLVTA128X64M4SWSHOD 23.13 21.888 r0}
        }
        set CFG(unconstrained_ok) {
            {u_sram/u_mem/BWEB\[*\]}
            {u_sram/u_mem/RTSEL\[*\]}
            {u_sram/u_mem/WTSEL\[*\]}
            u_sram/u_mem/SLP
            u_sram/u_mem/DSLP
            u_sram/u_mem/SD
            u_rst_sync/rst_sync_q1_reg/D
            u_rst_sync/rst_sync_q1_reg/CDN
            u_rst_sync/rst_sync_q2_reg/CDN
        }
    }
    m0/pc_top {
        set CFG(top)         pc_top
        set CFG(chip)        1
        set CFG(filelist)    $CFG(root)/rtl/filelists/pc.f
        set CFG(modes)       {func bypass}
        set CFG(sdc,func)    [list $CFG(root)/flow/syn/constraints/pc_top.sdc \
                                   $CFG(root)/flow/syn/constraints/pc_top_func.sdc]
        set CFG(sdc,bypass)  [list $CFG(root)/flow/syn/constraints/pc_top.sdc \
                                   $CFG(root)/flow/syn/constraints/pc_top_bypass.sdc]

        set CFG(pnr_setup_views) {func_setup_ssm40 func_setup_ss125 bypass_setup_ssm40}
        set CFG(pnr_hold_views)  {func_hold_ff125 func_hold_ffm40 bypass_hold_ff125 bypass_hold_ffm40}

        set CFG(preserve_insts) {u_clk_rst_gen/u_clk_mux}
        set CFG(macro_cells)    {TS1N16ADFPCLLLVTA128X64M4SWSHOD N16ADFP_PLL PDCDG_H PDCDG_V}
        set CFG(power_nets)     {VDD VDDPST AVDD DVDD}
        set CFG(ground_nets)    {VSS}
        set CFG(gds_merge)      {stdcell_gds sram_gds io_gds pll_gds bump_gds}
        set CFG(lvs_ips)        {stdcell sram io pll}

        set CFG(fp_die)    {1043.64 1042.56}
        set CFG(fp_margin) {199.8 198.144 199.8 198.144}
        set CFG(macros) {
            {u_clk_rst_gen/u_pll    N16ADFP_PLL                     244.98 225.792 r180}
            {u_pc_core/u_sram/u_mem TS1N16ADFPCLLLVTA128X64M4SWSHOD 648.9  497.664 r0}
        }
        set CFG(macro_halos) [list u_clk_rst_gen/u_pll $TECH(pll_halo)]
        set CFG(pll_inst)    u_clk_rst_gen/u_pll

        set CFG(io_pads) {
            {left   signal pll_pd     343.872}
            {left   signal pll_bypass 558.144}
            {left   signal ref_clk    664.704}
            {left   signal rst_n      771.84}
            {right  signal heartbeat  236.736}
            {right  signal pll_lock   343.872}
            {right  signal spi_miso   451.008}
            {right  signal spi_mosi   558.144}
            {right  signal spi_cs_n   664.704}
            {right  signal spi_sclk   771.84}
            {bottom core   pad_core_b 328.32}
            {bottom post   pad_post_b 537.3}
            {top    core   pad_core_t 435.24}
            {top    post   pad_post_t 644.4}
        }

        set CFG(bump_origin) {A {147.28 146.476} B {254.28 253.476}}
        set CFG(bump_array)  {4 4}
        set CFG(bump_assign) {
            A_1_1 none -
            A_1_2 pad  VDD
            A_1_3 pad  VSS
            A_1_4 none -
            A_2_1 pad  pll_pd
            A_2_2 mesh VSS
            A_2_3 mesh VSS
            A_2_4 pad  pll_lock
            A_3_1 pad  pll_bypass
            A_3_2 mesh VSS
            A_3_3 mesh VSS
            A_3_4 pad  spi_mosi
            A_4_1 pad  rst_n
            A_4_2 mesh VSS
            A_4_3 pad  VDDPST
            A_4_4 pad  spi_sclk
            B_1_1 mesh AVDD
            B_1_2 mesh VDD
            B_1_3 pad  VDDPST
            B_1_4 pad  heartbeat
            B_2_1 mesh DVDD
            B_2_2 mesh VDD
            B_2_3 mesh VDD
            B_2_4 pad  spi_miso
            B_3_1 pad  ref_clk
            B_3_2 mesh VDD
            B_3_3 mesh VDD
            B_3_4 pad  spi_cs_n
            B_4_1 none -
            B_4_2 pad  VDD
            B_4_3 pad  VSS
            B_4_4 none -
        }
        set CFG(unconstrained_ok) {
            {u_pc_core/u_sram/u_mem/RTSEL\[*\]}
            {u_pc_core/u_sram/u_mem/WTSEL\[*\]}
            u_pc_core/u_sram/u_mem/SLP
            u_pc_core/u_sram/u_mem/DSLP
            u_pc_core/u_sram/u_mem/SD
            pll_lock
            heartbeat
        }
        set CFG(ap_ties) {
            {VDD 10 368.28 146.476 368.28 207.476}
            {VSS 10 590.28 146.476 590.28 314.476}
            {VDD 10 476.28 727.476 476.28 895.476}
        }
        set CFG(bumps) [gf_bump_table $CFG(bump_origin) $CFG(bump_array) $TECH(bump_pitch) $CFG(bump_assign)]
    }
    m0/fp_study_top {
        set CFG(top)       fp_study_top
        set CFG(chip)      0
        set CFG(filelist)  $CFG(root)/rtl/filelists/fp_study.f
        set CFG(modes)     {func}
        set CFG(sdc,func)  [list $CFG(root)/flow/syn/constraints/fp_study_top.sdc]

        set CFG(pnr_setup_views) {func_setup_ssm40 func_setup_ss125}
        set CFG(pnr_hold_views)  {func_hold_ff125 func_hold_ffm40}

        set CFG(preserve_insts) {u_clk_rst_gen/u_clk_mux}
        set CFG(macro_cells)    {TS1N16ADFPCLLLVTA128X64M4SWSHOD TS6N16ADFPCLLLVTA128X64M4FWSHOD N16ADFP_PLL}
        set CFG(pll_inst)       u_clk_rst_gen/u_pll

        set CFG(fp_study)             1
        set CFG(fp_study_tiles)       64
        set CFG(fp_study_mems)        3
        set CFG(fp_study_banks)       8
        set CFG(fp_study_tb_cell)     TS1N16ADFPCLLLVTA128X64M4SWSHOD
        set CFG(fp_study_dc_cell)     TS6N16ADFPCLLLVTA128X64M4FWSHOD
        set CFG(fp_study_edge)        {10.08 10.368}
        set CFG(fp_study_service_gap) {20.07 20.16}
        set CFG(fp_study_bank_chan)   14.4
        set CFG(fp_study_arrs) {
            a {style grid  tile_cols 8  tile_rows 8 pin_chan 19.98 row_chan 14.4  service left}
            b {style spine tile_cols 32 tile_rows 2 pin_chan 19.98 spine    60.48 service bottom}
            c {style grid  tile_cols 8  tile_rows 8 pin_chan 14.94 row_chan 4.608 service left}
            a_ring {style grid tile_cols 8 tile_rows 8 pin_chan 19.98 row_chan 14.4  service left order ring}
            c_ring {style grid tile_cols 8 tile_rows 8 pin_chan 14.94 row_chan 4.608 service left order ring}
        }
        set CFG(fp_arr_names) [dict keys $CFG(fp_study_arrs)]
        set CFG(fp_arr) [gf_env FP_STUDY_ARR [lindex $CFG(fp_arr_names) 0]]
        source [file join $CFG(root) flow common fp_study.tcl]
        set CFG(fp_info)   [gf_fp_study $CFG(fp_arr) $CFG(fp_study_arrs)]
        set CFG(fp_die)    [dict get $CFG(fp_info) die]
        set CFG(fp_margin) [dict get $CFG(fp_info) margin]
        set CFG(fp_slots)  [dict get $CFG(fp_info) slots]
    }
    default {
        gf_die "design_config: unknown design '$DESIGN' for MS=$MS (m0: pc0_core, pc_top, fp_study_top)"
    }
}

set CFG(syn_dir) $CFG(runs)/syn/$DESIGN
set CFG(pnr_dir) $CFG(runs)/pnr/$DESIGN
set CFG(rc_dir)  $CFG(runs)/rc/$DESIGN
set CFG(sta_dir) $CFG(runs)/sta/$DESIGN
