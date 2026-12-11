// rtl/pkg/genasm_pkg.sv -- design parameters and shared types (docs/spec/spec.md section 1).
//
// This package is the single source of design parameters. model/tools/gen_params.py turns every
// line of the form
//     localparam int NAME = <decimal>;
// into "#define GENASM_NAME <decimal>" in runs/model/include/params.h, so the C model follows a
// change here on the next `make model`. Keep that form: one parameter per line, a plain decimal
// value, no expressions. A line written any other way is invisible to the C model.
//
// Modules that need a different PE count for P&R experiments take NUM_PE as an overridable
// parameter with this value as the default; do not edit the package for an experiment.

package genasm_pkg;

  // ---------------------------------------------------------------- GenASM algorithm
  localparam int NUM_PE = 64;    // PEs in the cyclic DC array; PE x handles d = x mod NUM_PE
  localparam int WORD = 64;      // bitvector word width (bits)
  localparam int W = 64;         // window size: text and pattern characters per window
  localparam int O = 24;         // window overlap
  localparam int K_MAX = 64;     // largest per-window error threshold (C model: min(k, W))
  localparam int BASE_W = 2;     // bits per base
  localparam int TEXT_MAX = 16384; // longest text one M1 task accepts: one DC-SRAM half (D-012, spec 8.2)
  localparam int PAT_MAX = 64;     // longest pattern one M1 task accepts: one bitvector word (D-012)

  // ---------------------------------------------------------------- SRAM macros (D-001)
  localparam int SRAM_ROWS = 128; // TS1N16ADFPCLLLVTA128X64M4SWSHOD / TS6N16ADFPCLLLVTA128X64M4FWSHOD
  localparam int SRAM_AW = 7;     // address bits
  localparam int SRAM_DW = 64;    // data bits
  localparam int DC_BANKS = 8;    // TS6 macros in the DC-SRAM (spec section 8.2)
  localparam int DC_AW = 10;      // DC-SRAM word address: bank (3 bits) and row (7 bits)

  // ---------------------------------------------------------------- streams (D-013, spec section 4)
  localparam int STREAM_W = 8;          // data bits of each stream
  localparam int STREAM_HDR_BYTES = 8;  // task header
  localparam int STREAM_RES_BYTES = 4;  // result record
  localparam int STREAM_IN_MAGIC = 165;  // 8'hA5: first byte of every task header
  localparam int STREAM_OUT_MAGIC = 90;  // 8'h5A: first byte of every result record
  localparam int RX_FIFO_DEPTH = 8;     // async FIFO entries, input stream (bytes)
  localparam int TX_FIFO_DEPTH = 8;     // async FIFO entries, output stream (bytes)

  // ---------------------------------------------------------------- SPI message (D-008, spec section 3)
  localparam int SPI_OP_W = 2;
  localparam int SPI_ADDR_W = 10;
  localparam int SPI_DATA_W = 32;
  localparam int SPI_MSG_W = 44;  // SPI_OP_W + SPI_ADDR_W + SPI_DATA_W

  // ---------------------------------------------------------------- types
  typedef logic [WORD-1:0] bv_t;

  // Base encoding; matches the bitmask order A, C, G, T of the C model and dump2hex.py.
  typedef enum logic [BASE_W-1:0] {
    BASE_A = 2'b00,
    BASE_C = 2'b01,
    BASE_G = 2'b10,
    BASE_T = 2'b11
  } base_t;

  // Traceback operation (M2). Same codes as tracebackMatrix[..][..][0..3] in the C model and the
  // op field of tb.hex (docs/spec/dump_format.md section 5).
  typedef enum logic [1:0] {
    TB_OP_M = 2'd0,
    TB_OP_S = 2'd1,
    TB_OP_D = 2'd2,
    TB_OP_I = 2'd3
  } tb_op_t;

  // SPI message opcode (D-008). The other two codes are no-ops (spec section 3).
  typedef enum logic [SPI_OP_W-1:0] {
    SPI_OP_NONE  = 2'b00,
    SPI_OP_READ  = 2'b10,
    SPI_OP_WRITE = 2'b11
  } spi_op_t;

  // DC start value (D-012, task header FLAGS bit 0): R[d] before the first text character.
  //   DC_FILTER: all ones << d, as upstream genasm_filter.c (genasm_filter_dump)
  //   DC_WINDOW: all ones, as the aligner's DC of one window (genasm_dump, window 0)
  localparam logic DC_FILTER = 1'b0;
  localparam logic DC_WINDOW = 1'b1;

  // Kind of a token from stream_rx to dc_ctrl (spec section 4.4).
  typedef enum logic [1:0] {
    TOK_HDR = 2'd0,  // task header: the hdr_* fields are valid
    TOK_PAT = 2'd1,  // one pattern base, first to last
    TOK_TXT = 2'd2   // one text base, first to last
  } tok_kind_t;

  // Result status (spec section 4.3, byte 2 of the result record).
  typedef enum logic [1:0] {
    RES_HIT    = 2'd0,  // ED is the edit distance
    RES_MISS   = 2'd1,  // no match within k
    RES_REJECT = 2'd2,  // header rejected; the task's payload was skipped
    RES_LIMIT  = 2'd3   // only builds with NUM_PE < PAT_MAX: more levels needed than the array has
  } res_status_t;

endpackage
