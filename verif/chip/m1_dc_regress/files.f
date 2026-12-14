// verif/chip/m1_dc_regress: genasm_top RTL, the M1 chip harness and the test.
+incdir+$GENASM_ROOT/verif/common
-f $GENASM_ROOT/rtl/filelists/genasm.f
$GENASM_ROOT/verif/common/genasm_tb_pkg.sv
$GENASM_ROOT/verif/common/dc_sram_check.sv
$GENASM_ROOT/verif/common/genasm_chip_harness.sv
$GENASM_ROOT/verif/chip/m1_dc_regress/tb_m1_dc_regress.sv
