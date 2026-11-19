# env/pdk.tcl -- every TSMC N16 ADFP path the project uses, defined once.
#
# Source this from every tool script (Genus, Innovus, Tempus, Voltus, Quantus wrappers):
#     source $::env(GENASM_ROOT)/env/pdk.tcl
# Shell scripts get the same values through env/pdk_query.tcl:
#     DRC_DECK=$(tclsh $GENASM_ROOT/env/pdk_query.tcl calibre_drc)
#
# Never copy PDK files into the repository. Reference them through these variables.
# Add new paths here (and nowhere else); `make check-env` verifies every entry exists.

if {[info exists ::env(PDK_ROOT)]} {
    set PDK_ROOT $::env(PDK_ROOT)
} else {
    set PDK_ROOT /ip/tsmc/tsmc16adfp
}
set ADFP_KIT  $PDK_ROOT/source/DAFP0203001_2_X/Executable_Package   ;# Collaterals/ and Lab/
set ADFP_LAB  $ADFP_KIT/Lab                                           ;# TSMC reference flow
set ADFP_DOCS $PDK_ROOT/source/DAFP0103001_3_X/Document_Package       ;# DRM, tutorials

array set PDK {}

# ---------------------------------------------------------------- technology
set PDK(tech_lef)        $PDK_ROOT/tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_11M.10a.tlef
set PDK(gds_map)         $PDK_ROOT/tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_Gdsout_11M.10a.map
set PDK(qrc_layer_map)   $PDK_ROOT/tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_Qrc_11M.10a.map
set PDK(qrc_dummy_map)   $PDK_ROOT/tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_QrcDummy_11M.10a.map
set PDK(qrc_worst)       $PDK_ROOT/tech/RC/N16ADFP_QRC/worst/qrcTechFile
set PDK(qrc_best)        $PDK_ROOT/tech/RC/N16ADFP_QRC/best/qrcTechFile
# Non-default routing rules (TrunkNDR / LeafNDR) used by the TSMC Lab clock tree.
set PDK(lab_ndr_lef)     $ADFP_LAB/Work/top/02_netlist_to_gds/scr/NDR.tlef

# ---------------------------------------------------------------- standard cells
set PDK(stdcell_lef)     $PDK_ROOT/stdcell/LEF/lef/N16ADFP_StdCell.lef
set PDK(stdcell_gds)     $PDK_ROOT/stdcell/GDS/N16ADFP_StdCell.gds
set PDK(stdcell_v)       $PDK_ROOT/stdcell/VERILOG/N16ADFP_StdCell.v
set PDK(stdcell_v_pwr)   $PDK_ROOT/stdcell/VERILOG/N16ADFP_StdCell_pwr.v
set PDK(stdcell_spice)   $PDK_ROOT/stdcell/SPICE/N16ADFP_StdCell_100b.spi
set PDK(stdcell_pgv)     $PDK_ROOT/stdcell/PGV/pgv/N16ADFP_StdCellff0p88v125c.cl

# ---------------------------------------------------------------- SRAM macros (10 fixed macros, no compiler)
set PDK(sram_lef)        $PDK_ROOT/sram/LEF/N16ADFP_SRAM_100a.lef
set PDK(sram_gds)        $PDK_ROOT/sram/GDS/N16ADFP_SRAM_100a.gds
set PDK(sram_v)          $PDK_ROOT/sram/VERILOG/N16ADFP_SRAM_100a.v
set PDK(sram_spice)      $PDK_ROOT/sram/SPICE/N16ADFP_SRAM_100a.spi
set PDK(sram_pgv)        $PDK_ROOT/sram/PGV/N16ADFP_SRAM_100a.cl

# ---------------------------------------------------------------- I/O pads, bumps, PLL
set PDK(io_lef)          $PDK_ROOT/stdio/LEF/N16ADFP_StdIO.lef
set PDK(io_gds)          $PDK_ROOT/stdio/GDS/N16ADFP_StdIO.gds
set PDK(io_v)            $PDK_ROOT/stdio/VERILOG/N16ADFP_StdIO.v
set PDK(io_spice)        $PDK_ROOT/stdio/SPICE/N16ADFP_StdIO.spi
set PDK(bump_lef)        $PDK_ROOT/bondpad/LEF/N16ADFP_BondPad.lef
set PDK(bump_gds)        $PDK_ROOT/bondpad/GDS/N16ADFP_BondPad.gds
set PDK(pll_lef)         $PDK_ROOT/pll/LEF/lef/n16adfp_pll_100a_10lm.lef
set PDK(pll_gds)         $PDK_ROOT/pll/GDS/n16adfp_pll_100a.gds
set PDK(pll_v)           $PDK_ROOT/pll/VERILOG/n16adfp_pll_100a.v
set PDK(pll_spice)       $PDK_ROOT/pll/SPICE/n16adfp_pll_100a.spi

# ---------------------------------------------------------------- Calibre decks (encrypted SVRF)
set PDK(calibre_drc)        $PDK_ROOT/tech/DRC/N16ADFP_DRC_Calibre/LOGIC_TopMr_DRC/N16ADFP_DRC_Calibre_11M.11_1a.encrypt
set PDK(calibre_ant)        $PDK_ROOT/tech/DRC/N16ADFP_DRC_Calibre/ANTENNA_DRC/N16ADFP_DRC_Calibre_11M_ANT.11_1a.encrypt
set PDK(calibre_lvs)        $PDK_ROOT/tech/LVS/N16ADFP_LVS_Calibre/MAIN_DECK/CCI_FLOW/N16ADFP_LVS_Calibre
set PDK(calibre_lvs_added)  $PDK_ROOT/tech/LVS/N16ADFP_LVS_Calibre/source.added
set PDK(calibre_fill_feol)  $PDK_ROOT/tech/DUMMY/N16ADFP_Dummy_Calibre/FEOL/Dummy_FEOL_CalibreYE_16nm_ADFP_FFP.10a.encrypt
set PDK(calibre_fill_beol)  $PDK_ROOT/tech/DUMMY/N16ADFP_Dummy_Calibre/BEOL/Dummy_BEOL_CalibreYE_16nm_ADFP_FFP.10a.encrypt

# ---------------------------------------------------------------- documents
set PDK(drm)             $ADFP_DOCS/Collaterals/Tech/DRM/N16ADFP_DRM/N16ADFP_DRM_V1.1_1.pdf
set PDK(lab_tutorial)    $ADFP_DOCS/Tutorial/N16ADFP_Lab_Design/TSMC_N16ADFP_Lab_Chip_20220211_wmc.pdf

# ---------------------------------------------------------------- timing corners
# Our corner name -> per-IP corner strings (each IP names its corners differently).
#   name           stdcell        sram                io / pll
set PDK_CORNERS {
    ss0p72vm40c    ss0p72vm40c    ss0p72v0p72vm40c    ss0p72v1p62vm40c
    ss0p72v125c    ss0p72v125c    ss0p72v0p72v125c    ss0p72v1p62v125c
    tt0p8v25c      tt0p8v25c      tt0p8v0p8v25c       tt0p8v1p8v25c
    ff0p88vm40c    ff0p88vm40c    ff0p88v0p88vm40c    ff0p88v1p98vm40c
    ff0p88v125c    ff0p88v125c    ff0p88v0p88v125c    ff0p88v1p98v125c
}

# pdk_lib <ip> <corner> [fmt]
#   ip     : stdcell | sram | io | pll
#   corner : one of the names in PDK_CORNERS (e.g. ss0p72vm40c)
#   fmt    : lib (default) or db; for stdcell also ccs (CCS .lib) or ccs_db
proc pdk_lib {ip corner {fmt lib}} {
    global PDK_ROOT PDK_CORNERS
    foreach {name sc sr io} $PDK_CORNERS {
        if {$name ne $corner} continue
        set ext [expr {[string match *db $fmt] ? "db" : "lib"}]
        switch -- $ip {
            stdcell {
                if {[string match ccs* $fmt]} {
                    return $PDK_ROOT/stdcell/CCS/N16ADFP_StdCell${sc}_ccs.$ext
                }
                return $PDK_ROOT/stdcell/NLDM/N16ADFP_StdCell${sc}.$ext
            }
            sram { return $PDK_ROOT/sram/NLDM/N16ADFP_SRAM_${sr}_100a.$ext }
            io   { return $PDK_ROOT/stdio/NLDM/N16ADFP_StdIO${io}.$ext }
            pll  { return $PDK_ROOT/pll/LIB/n16adfp_pll${io}.$ext }
            default { error "pdk_lib: unknown ip '$ip' (stdcell|sram|io|pll)" }
        }
    }
    error "pdk_lib: unknown corner '$corner' (see PDK_CORNERS in env/pdk.tcl)"
}

# pdk_corner_libs <corner> [stdcell_fmt] -> every timing library for one corner,
# in the order MMMC library sets want them. stdcell_fmt: lib (NLDM, synthesis) or ccs (signoff).
proc pdk_corner_libs {corner {stdcell_fmt lib}} {
    return [list [pdk_lib stdcell $corner $stdcell_fmt] [pdk_lib sram $corner] \
                 [pdk_lib io $corner] [pdk_lib pll $corner]]
}

# All physical libraries in the order read_physical wants them (tech LEF first).
set PDK(lef_list) [list $PDK(tech_lef) $PDK(lab_ndr_lef) $PDK(stdcell_lef) $PDK(sram_lef) \
                        $PDK(io_lef) $PDK(pll_lef) $PDK(bump_lef)]
set PDK(gds_list) [list $PDK(stdcell_gds) $PDK(sram_gds) $PDK(io_gds) $PDK(pll_gds) $PDK(bump_gds)]

# TSMC's synthesis dont_use list (Lab/Work/top/01_rtl_to_netlist/scr/lib.cmd): keeps tie, delay,
# clock, ECO (G*) cells and the extreme drive strengths out of synthesis.
set PDK(dont_use) {TIE* DEL* CKB* CKN* CKMU* G* BHD* DCCK* CK* *D0BWP* *D18BWP* *D20BWP* *D24BWP* *D28BWP* *D48BWP* FCICO*}
