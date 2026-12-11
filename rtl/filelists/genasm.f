// rtl/filelists/genasm.f -- RTL of the M1 GenASM chip (top: genasm_top).
// Paths start with $GENASM_ROOT (xrun expands it). TSMC models (SRAM, pads, PLL, standard
// cells) are not listed: simulation adds them from env/pdk.tcl, synthesis reads the libraries.
$GENASM_ROOT/rtl/pkg/genasm_pkg.sv
$GENASM_ROOT/rtl/common/sync2.sv
$GENASM_ROOT/rtl/common/reset_sync.sv
$GENASM_ROOT/rtl/common/pulse_sync.sv
$GENASM_ROOT/rtl/common/async_fifo.sv
$GENASM_ROOT/rtl/mem/sram_2p_128x64.sv
$GENASM_ROOT/rtl/io/pad_in.sv
$GENASM_ROOT/rtl/io/pad_out.sv
$GENASM_ROOT/rtl/io/spi_slave.sv
$GENASM_ROOT/rtl/io/stream_rx.sv
$GENASM_ROOT/rtl/io/stream_tx.sv
$GENASM_ROOT/rtl/dc/dc_pe.sv
$GENASM_ROOT/rtl/dc/dc_array.sv
$GENASM_ROOT/rtl/dc/dc_sram.sv
$GENASM_ROOT/rtl/dc/dc_ctrl.sv
$GENASM_ROOT/rtl/top/clk_rst_gen.sv
$GENASM_ROOT/rtl/top/genasm_core.sv
$GENASM_ROOT/rtl/top/genasm_top.sv
