set MS [gf_env MS m0]

array unset CFG_DEFAULT_DESIGN
array set CFG_DEFAULT_DESIGN {
    m0 pc_top
    m1 genasm_top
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
set CFG(macro_route_block) {}
set CFG(power_blocks)   {}
set CFG(power_budget_mw) 312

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
            u_clk_rst_gen/u_rst_core_sync/rst_sync_q?_reg/CDN
            u_clk_rst_gen/u_rst_core_sync/rst_sync_q1_reg/D
            {u_pc_core/u_spi/hold_addr_reg\[*\]/CDN}
            {u_pc_core/u_spi/hold_data_reg\[*\]/CDN}
            {u_pc_core/u_spi/hold_op_reg\[*\]/CDN}
            u_pc_core/u_spi/u_req_sync/src_tgl_reg/CDN
            {u_pc_core/u_spi/u_ack_sync/data_sync_q?_reg\[*\]/CDN}
            {u_pc_core/u_spi/u_ack_sync/data_sync_q1_reg\[*\]/D}
            {u_pc_core/u_spi/u_req_sync/u_sync/data_sync_q1_reg\[*\]/D}
            {u_pc_core/u_status_sync/data_sync_q1_reg\[*\]/D}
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
    m1/genasm_top {
        set CFG(top)         genasm_top
        set CFG(chip)        1
        set CFG(filelist)    $CFG(root)/rtl/filelists/genasm.f
        set CFG(modes)       {func bypass}
        set CFG(sdc,func)    [list $CFG(root)/flow/syn/constraints/genasm_top.sdc \
                                   $CFG(root)/flow/syn/constraints/genasm_top_func.sdc]
        set CFG(sdc,bypass)  [list $CFG(root)/flow/syn/constraints/genasm_top.sdc \
                                   $CFG(root)/flow/syn/constraints/genasm_top_bypass.sdc]

        set CFG(pnr_setup_views) {func_setup_ssm40 func_setup_ss125 bypass_setup_ssm40}
        set CFG(pnr_hold_views)  {func_hold_ff125 func_hold_ffm40 bypass_hold_ff125 bypass_hold_ffm40}

        set CFG(preserve_insts) {u_clk_rst_gen/u_clk_mux}
        set CFG(macro_cells)    {TS6N16ADFPCLLLVTA128X64M4FWSHOD N16ADFP_PLL PDCDG_H PDCDG_V}
        set CFG(power_nets)     {VDD VDDPST AVDD DVDD}
        set CFG(ground_nets)    {VSS}
        set CFG(gds_merge)      {stdcell_gds sram_gds io_gds pll_gds bump_gds}
        set CFG(lvs_ips)        {stdcell sram io pll}

        set CFG(fp_die)    {1685.52 1684.224}
        set CFG(fp_margin) {199.8 198.144 199.8 198.144}
        set CFG(macros) {
            {u_clk_rst_gen/u_pll                 N16ADFP_PLL                     244.98 225.792 r180}
            {u_genasm_core/u_dc_sram/u_bank0/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 241.47 605.952 r0}
            {u_genasm_core/u_dc_sram/u_bank1/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 293.4  605.952 my}
            {u_genasm_core/u_dc_sram/u_bank2/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 342.27 605.952 r0}
            {u_genasm_core/u_dc_sram/u_bank3/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 394.2  605.952 my}
            {u_genasm_core/u_dc_sram/u_bank4/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 241.47 825.408 r0}
            {u_genasm_core/u_dc_sram/u_bank5/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 293.4  825.408 my}
            {u_genasm_core/u_dc_sram/u_bank6/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 342.27 825.408 r0}
            {u_genasm_core/u_dc_sram/u_bank7/u_mem TS6N16ADFPCLLLVTA128X64M4FWSHOD 394.2  825.408 my}
        }
        set CFG(macro_halos) [list u_clk_rst_gen/u_pll $TECH(pll_halo)]
        set CFG(pll_inst)    u_clk_rst_gen/u_pll
        set CFG(macro_route_block) {TS6N16ADFPCLLLVTA128X64M4FWSHOD {M4}}
        set CFG(power_blocks) {
            dc_array  hier  u_genasm_core/u_dc_array
            dc_ctrl   hier  u_genasm_core/u_dc_ctrl
            dc_sram   hier  u_genasm_core/u_dc_sram
            stream_rx hier  u_genasm_core/u_stream_rx
            stream_tx hier  u_genasm_core/u_stream_tx
            spi       hier  u_genasm_core/u_spi
            pll       inst  u_clk_rst_gen/u_pll
            pads      hier  u_pad_*
        }

        set CFG(io_pads) {
            {left   signal pll_pd       343.872}
            {left   signal pll_bypass   558.144}
            {left   signal ref_clk      664.704}
            {left   signal rst_n        771.84}
            {left   signal pll_lock     878.976}
            {left   signal heartbeat    986.112}
            {left   post   pad_post_l   1178.496}
            {left   core   pad_core_l   1397.376}
            {right  signal spi_miso     343.872}
            {right  signal spi_mosi     451.008}
            {right  signal spi_cs_n     558.144}
            {right  signal spi_sclk     664.704}
            {right  post   pad_post_r   857.664}
            {right  core   pad_core_r   1076.544}
            {bottom signal si_valid     344.88}
            {bottom signal si_data[0]   558.72}
            {bottom signal si_data[1]   666}
            {bottom signal si_data[2]   772.56}
            {bottom signal si_data[3]   879.84}
            {bottom signal stream_clk   987.12}
            {bottom signal si_data[4]   1093.68}
            {bottom signal si_data[5]   1200.96}
            {bottom signal si_data[6]   1307.52}
            {bottom signal si_data[7]   1414.8}
            {bottom signal si_ready     1522.08}
            {top    signal so_ready     344.88}
            {top    signal so_valid     451.44}
            {top    signal so_data[0]   558.72}
            {top    signal so_data[1]   666}
            {top    signal so_data[2]   772.56}
            {top    signal so_data[3]   879.84}
            {top    signal so_data[4]   987.12}
            {top    signal so_data[5]   1093.68}
            {top    signal so_data[6]   1200.96}
            {top    signal so_data[7]   1307.52}
            {top    post   pad_post_t   1500.48}
        }

        set CFG(bump_origin) {A {147.28 146.476} B {254.28 253.476}}
        set CFG(bump_array)  {7 7}
        set CFG(bump_assign) {
            A_1_1 none -
            A_1_2 pad  si_valid
            A_1_3 pad  si_data[0]
            A_1_4 pad  si_data[2]
            A_1_5 pad  stream_clk
            A_1_6 pad  si_data[5]
            A_1_7 pad  si_data[7]
            A_2_1 pad  pll_pd
            A_2_2 mesh VSS
            A_2_3 mesh VSS
            A_2_4 mesh VSS
            A_2_5 mesh VSS
            A_2_6 mesh VSS
            A_2_7 pad  spi_miso
            A_3_1 pad  pll_bypass
            A_3_2 mesh VSS
            A_3_3 mesh VSS
            A_3_4 mesh VSS
            A_3_5 mesh VSS
            A_3_6 mesh VSS
            A_3_7 pad  spi_cs_n
            A_4_1 pad  rst_n
            A_4_2 mesh VSS
            A_4_3 mesh VSS
            A_4_4 mesh VSS
            A_4_5 mesh VSS
            A_4_6 mesh VSS
            A_4_7 mesh VSS
            A_5_1 pad  heartbeat
            A_5_2 mesh VSS
            A_5_3 mesh VSS
            A_5_4 mesh VSS
            A_5_5 mesh VSS
            A_5_6 mesh VSS
            A_5_7 pad  VDDPST
            A_6_1 pad  VSS
            A_6_2 mesh VSS
            A_6_3 mesh VSS
            A_6_4 mesh VSS
            A_6_5 mesh VSS
            A_6_6 mesh VSS
            A_6_7 none -
            A_7_1 pad  VDD
            A_7_2 pad  so_ready
            A_7_3 pad  so_data[0]
            A_7_4 pad  so_data[2]
            A_7_5 pad  so_data[4]
            A_7_6 pad  so_data[6]
            A_7_7 pad  VDDPST
            B_1_1 mesh AVDD
            B_1_2 mesh VDD
            B_1_3 pad  si_data[1]
            B_1_4 pad  si_data[3]
            B_1_5 pad  si_data[4]
            B_1_6 pad  si_data[6]
            B_1_7 pad  si_ready
            B_2_1 mesh DVDD
            B_2_2 mesh VDD
            B_2_3 mesh VDD
            B_2_4 mesh VDD
            B_2_5 mesh VDD
            B_2_6 mesh VDD
            B_2_7 pad  spi_mosi
            B_3_1 pad  ref_clk
            B_3_2 mesh VDD
            B_3_3 mesh VDD
            B_3_4 mesh VDD
            B_3_5 mesh VDD
            B_3_6 mesh VDD
            B_3_7 pad  spi_sclk
            B_4_1 pad  pll_lock
            B_4_2 mesh VDD
            B_4_3 mesh VDD
            B_4_4 mesh VDD
            B_4_5 mesh VDD
            B_4_6 mesh VDD
            B_4_7 pad  VSS
            B_5_1 pad  VDDPST
            B_5_2 mesh VDD
            B_5_3 mesh VDD
            B_5_4 mesh VDD
            B_5_5 mesh VDD
            B_5_6 mesh VDD
            B_5_7 pad  VDD
            B_6_1 mesh VDD
            B_6_2 mesh VDD
            B_6_3 mesh VDD
            B_6_4 mesh VDD
            B_6_5 mesh VDD
            B_6_6 mesh VDD
            B_6_7 none -
            B_7_1 none -
            B_7_2 pad  so_valid
            B_7_3 pad  so_data[1]
            B_7_4 pad  so_data[3]
            B_7_5 pad  so_data[5]
            B_7_6 pad  so_data[7]
            B_7_7 pad  VSS
        }
        set CFG(unconstrained_ok) {
            pll_lock
            heartbeat
            u_clk_rst_gen/u_rst_core_sync/rst_sync_q?_reg/CDN
            u_clk_rst_gen/u_rst_core_sync/rst_sync_q1_reg/D
            u_rst_stream_sync/rst_sync_q?_reg/CDN
            u_rst_stream_sync/rst_sync_q1_reg/D
            {u_genasm_core/u_dc_sram/u_bank?/u_mem/BWEB\[*\]}
            {u_genasm_core/u_dc_sram/u_bank?/u_mem/KP\[*\]}
            {u_genasm_core/u_dc_sram/u_bank?/u_mem/RCT\[*\]}
            {u_genasm_core/u_dc_sram/u_bank?/u_mem/WCT\[*\]}
            u_genasm_core/u_dc_sram/u_bank?/u_mem/SLP
            u_genasm_core/u_dc_sram/u_bank?/u_mem/DSLP
            u_genasm_core/u_dc_sram/u_bank?/u_mem/SD
            u_genasm_core/u_dc_sram/u_bank?/u_mem/CLKR
            u_genasm_core/u_dc_sram/u_bank?/u_mem/CLKW
            {u_genasm_core/u_spi/hold_addr_reg\[*\]/CDN}
            {u_genasm_core/u_spi/hold_data_reg\[*\]/CDN}
            {u_genasm_core/u_spi/hold_op_reg\[*\]/CDN}
            u_genasm_core/u_spi/u_req_sync/src_tgl_reg/CDN
            {u_genasm_core/u_spi/u_ack_sync/data_sync_q?_reg\[*\]/CDN}
            {u_genasm_core/u_spi/u_ack_sync/data_sync_q1_reg\[*\]/D}
            {u_genasm_core/u_spi/u_req_sync/u_sync/data_sync_q1_reg\[*\]/D}
            {u_genasm_core/u_status_sync/data_sync_q1_reg\[*\]/D}
            {u_genasm_core/u_stream_?x/u_fifo/u_?ptr_sync/data_sync_q1_reg\[*\]/D}
        }
        set CFG(ap_ties) {
            {VDD 10 154.28 1369.476 154.28 1430.476}
            {VSS 10 147.28 1229.476 265.28 1229.476}
            {VSS 10 1531.28 834.476 1531.28 895.476}
            {VDD 10 1420.28 1122.476 1538.28 1122.476}
        }
        set CFG(bumps) [gf_bump_table $CFG(bump_origin) $CFG(bump_array) $TECH(bump_pitch) $CFG(bump_assign)]
    }
    default {
        gf_die "design_config: unknown design '$DESIGN' for MS=$MS (m0: pc0_core, pc_top, fp_study_top; m1: genasm_top)"
    }
}

set CFG(syn_dir) $CFG(runs)/syn/$DESIGN
set CFG(pnr_dir) $CFG(runs)/pnr/$DESIGN
set CFG(rc_dir)  $CFG(runs)/rc/$DESIGN
set CFG(sta_dir) $CFG(runs)/sta/$DESIGN
