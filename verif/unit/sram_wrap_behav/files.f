// verif/unit/sram_wrap_behav: the testbench of verif/unit/sram_wrap, run on the wrappers'
// behavioral models (xrun.args defines GENASM_SRAM_BEHAV). Both runs use the same scoreboard,
// so passing both means the behavioral models and the TSMC models agree.
+incdir+$GENASM_ROOT/verif/common
$GENASM_ROOT/rtl/mem/sram_sp_128x64.sv
$GENASM_ROOT/rtl/mem/sram_2p_128x64.sv
$GENASM_ROOT/verif/common/genasm_tb_pkg.sv
$GENASM_ROOT/verif/unit/sram_wrap/tb_sram_wrap.sv
