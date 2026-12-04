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
set CFG(power_nets)     {VDD}
set CFG(ground_nets)    {VSS}
set CFG(gds_merge)      {stdcell_gds sram_gds}
set CFG(lvs_ips)        {stdcell sram}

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
    }
    default {
        gf_die "design_config: unknown design '$DESIGN' for MS=$MS (m0: pc0_core, pc_top)"
    }
}

set CFG(syn_dir) $CFG(runs)/syn/$DESIGN
set CFG(pnr_dir) $CFG(runs)/pnr/$DESIGN
set CFG(rc_dir)  $CFG(runs)/rc/$DESIGN
set CFG(sta_dir) $CFG(runs)/sta/$DESIGN
