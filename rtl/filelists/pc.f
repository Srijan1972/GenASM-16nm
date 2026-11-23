// rtl/filelists/pc.f -- RTL of the M0 pipe-cleaner chip (top: pc_top).
// Paths start with $GENASM_ROOT (xrun expands it). TSMC models (SRAM, pads, PLL, standard
// cells) are not listed: simulation adds them from env/pdk.tcl, synthesis reads the libraries.
$GENASM_ROOT/rtl/pkg/genasm_pkg.sv
$GENASM_ROOT/rtl/common/sync2.sv
$GENASM_ROOT/rtl/common/reset_sync.sv
$GENASM_ROOT/rtl/common/pulse_sync.sv
$GENASM_ROOT/rtl/mem/sram_sp_128x64.sv
$GENASM_ROOT/rtl/io/pad_in.sv
$GENASM_ROOT/rtl/io/pad_out.sv
$GENASM_ROOT/rtl/io/spi_slave.sv
$GENASM_ROOT/rtl/top/clk_rst_gen.sv
$GENASM_ROOT/rtl/pc/pc_core.sv
$GENASM_ROOT/rtl/pc/pc_top.sv
