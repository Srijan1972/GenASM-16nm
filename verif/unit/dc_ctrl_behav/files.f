// verif/unit/dc_ctrl_behav: the dc_ctrl test on the behavioral SRAM models (xrun.args defines GENASM_SRAM_BEHAV).
+incdir+$GENASM_ROOT/verif/common
$GENASM_ROOT/rtl/pkg/genasm_pkg.sv
$GENASM_ROOT/rtl/mem/sram_2p_128x64.sv
$GENASM_ROOT/rtl/dc/dc_pe.sv
$GENASM_ROOT/rtl/dc/dc_array.sv
$GENASM_ROOT/rtl/dc/dc_sram.sv
$GENASM_ROOT/rtl/dc/dc_ctrl.sv
$GENASM_ROOT/verif/common/genasm_tb_pkg.sv
$GENASM_ROOT/verif/common/dc_sram_check.sv
$GENASM_ROOT/verif/unit/dc_ctrl/tb_dc_ctrl.sv
