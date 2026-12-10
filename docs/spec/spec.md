# GenASM-N16 architecture specification

| | |
|---|---|
| Version | 1.0, frozen 2026-11-28 (task E-3) |
| Status | frozen: changes need a `docs/decisions.md` entry |
| Section owners | §1 Srijan + Lixuan · §2 Srijan + Haseeb · §3 Srijan · §4 Srijan · §5 Lixuan · §6 Srijan + Haseeb · §7 Haseeb |

Rules: every **TBD** has an owner's name and a date next to it. Since the freeze, changes need a
`docs/decisions.md` entry and a note to the other two members. Values below come from the
execution plan unless a `docs/decisions.md` entry says otherwise.

---

## 1. Parameters (single source: `rtl/pkg/genasm_pkg.sv`)

| Name | Value | Meaning |
|---|---|---|
| `NUM_PE` | 64 | PEs in the cyclic GenASM-DC array (PE x handles error levels d ≡ x mod NUM_PE) |
| `WORD` | 64 | bitvector word width (bits) |
| `W` | 64 | window size (text and pattern characters per window) |
| `O` | 24 | window overlap |
| `K_MAX` | 64 | largest per-window error threshold (the C code uses min(k, W)) |
| `BASE_W` | 2 | bits per base: **A=2'b00, C=2'b01, G=2'b10, T=2'b11** (matches the bitmask order A,C,G,T in `generatePatternBitmasksACGT`) |
| `TEXT_MAX`, `PAT_MAX` | 65535 | longest text region / pattern one task accepts: 16-bit length fields in the task header (§4). Covers the 100 bp and 250 bp short-read sets and PBSIM long reads (~10 kbp). The windowed design only buffers a few windows, so the limit is the header field, not memory. Srijan confirms it when §4 is written (M1 day 2) |

The package also defines the SRAM geometry (`SRAM_ROWS` = 128, `SRAM_AW` = 7, `SRAM_DW` = 64),
the SPI message fields (`SPI_OP_W` = 2, `SPI_ADDR_W` = 10, `SPI_DATA_W` = 32, `SPI_MSG_W` = 44)
and the types `bv_t`, `base_t`, `tb_op_t` (M=0, S=1, D=2, I=3, the codes of the dump's `tb.hex`)
and `spi_op_t`. Write each parameter as `localparam int NAME = <decimal>;` on its own line:
`model/tools/gen_params.py` turns exactly that form into `runs/model/include/params.h`.

Non-ACGT input (e.g. `N`): not supported (Lixuan). A base is 2 bits, so the chip cannot
represent `N`; the host replaces or removes it before sending a task, and the model tools reject it.
What the C model does with it is in [dump_format.md](dump_format.md) §6.4.

## 2. Top-level ports and pad list

### 2.1 M0 pipe-cleaner (`rtl/pc/pc_top.sv`)
| Pad signal | Dir | Pad cell | Notes |
|---|---|---|---|
| `ref_clk` | in | PDCDG_* | 25 MHz; PLL FIN and bypass clock |
| `rst_n` | in | PDCDG_* | async assert, synchronized deassert per domain (§6.2) |
| `pll_bypass` | in | PDCDG_* | 1 = core runs on `ref_clk` (CKMUX2). Static strap: change only while `rst_n` = 0 |
| `pll_pd` | in | PDCDG_* | PLL power-down |
| `spi_sclk`, `spi_cs_n`, `spi_mosi` | in | PDCDG_* | SPI mode 0 (§3) |
| `spi_miso` | out | PDCDG_* | 0 while `spi_cs_n` = 1 |
| `pll_lock` | out | PDCDG_* | PLL LD, unsynchronized |
| `heartbeat` | out | PDCDG_* | core clock / 2^(5 + CTRL[7:4]), proves the core clock runs (§3.1) |
| `VDD`/`VSS`, `VDDPST`, PLL `AVDD`/`DVDD` | power | PVDD1CDGM_* / PVDD2CDGM_* / bumps | 2 × `PVDD1CDGM_V` (core supply) and 2 × `PVDD2CDGM_V` (I/O supply `VDDPST`), one of each on the bottom and on the top side. Bumps: 2 `VDD`, 2 `VSS` and 2 `VDDPST` routed to the pad ring; 5 `VDD` and 5 `VSS` on the core mesh; 1 `AVDD` and 1 `DVDD` on the PLL supply islands (§7.1) |

Pad tie-offs (TSMC `Lab/Design/top/rtl/IO_PAD.v`): input `I=0 OEN=1 IE=1`, read `C`;
output `OEN=0 IE=0`, drive `I`. `_H` vs `_V` variant: by pad-ring side, `_H` on the left and
right sides and `_V` on top and bottom (`TECH(io_side)` in `flow/common/tech.tcl`). In
`pc_top.sv` each pad has a `localparam bit H_<SIGNAL>` (1 = `_H`, 0 = `_V`), so a pad moves to
another side with a one-word change. The M0 floorplan (`CFG(io_pads)` in
`flow/common/design_config.tcl`) puts every signal pad on the left or right side, so all are
`_H`; P&R stops if a pad's variant does not match its side.
The top-level ports are `input`/`output` connected to the pads' bidirectional `PAD` pins, as in
TSMC's `N16_ADFP.v`; Genus reports these nets as having multiple drivers, which is expected.

### 2.2 GenASM chip (M1+)
TBD (Srijan, M1 day 2): SPI (4), stream in (8 data + valid + ready + clock), stream out (8 +
valid + ready), ref clock, reset, PLL control and lock, test/bypass pins. Total signal pads: TBD
(Srijan, M1 day 2). The M0 pads (§2.1) carry over unchanged.

## 3. SPI protocol and register map

Decision D-008; implemented in `rtl/io/spi_slave.sv`, which M1 reuses unchanged.

### 3.0 Protocol
- **Mode 0**, MSB first. `sclk` idles low. The host changes `mosi` (and `cs_n`) while `sclk` is low
  and samples `miso` on the rising edge. The chip samples `mosi` on the rising edge and changes
  `miso` after the falling edge.
- **One transaction** = `cs_n` low for at least 44 `sclk` cycles. The first 44 `mosi` bits are the
  command `{op[1:0], addr[9:0], data[31:0]}`; `op = 2'b10` read, `2'b11` write, `2'b00` and
  `2'b01` are no-ops (they still produce a response).
- **Responses come one transaction late.** While the host shifts a command in, `miso` shifts out
  the 44-bit response to the *previous* command: `{op, addr, data}` with `op` and `addr` echoed
  and `data` = the read data (read) or the write data (write), 0 for a no-op. The first `miso` bit
  is valid as soon as `cs_n` falls, before the first `sclk` edge.
- **First transaction after reset:** the response is all zeros (`op = 2'b00` means "no response").
- **Malformed transactions:** if `cs_n` rises before the 44th rising `sclk` edge, the command is
  discarded and the next response is still that of the last complete command. `sclk` cycles after
  the 44th are ignored, and `miso` is 0 for them.
- **Overrun:** a command whose 44th bit arrives while the previous command has not been
  acknowledged by the core is dropped (the SPI side compares the core's acknowledge toggle with
  its request toggle). The host sees it in the next response, which still echoes the older command.
  With the timing below this only happens while the core is held in reset (§6.2): the first
  command sent before the PLL locks is executed after lock, later ones are dropped.

| Timing (chip pins) | Value |
|---|---|
| `sclk` frequency | ≤ 25 MHz |
| `cs_n` low → first rising `sclk` edge | ≥ ½ `sclk` period, with `sclk` low when `cs_n` falls |
| last (44th) rising `sclk` edge → `cs_n` high | ≥ 0 (any time after the edge) |
| **t_GAP**: 44th rising `sclk` edge → next `cs_n` fall | ≥ 16 core-clock periods: 640 ns in bypass (25 MHz), 16 ns with the PLL. Recommended for hosts: ≥ 1 µs |
| `rst_n` high → first `cs_n` fall | ≥ 1 `sclk` period |

t_GAP covers the core's worst case: request synchronization (≤ 3 cycles), the SRAM read (4
cycles) and writing the response register, about 9 core cycles; 16 leaves margin.

A free-running `sclk` is allowed if `cs_n` changes while `sclk` is low. A falling edge between
`cs_n` falling and the first rising edge does no harm.

**Host procedures.** Write: one transaction; its echo arrives with the next transaction. Read:
the read transaction, then any transaction (a no-op if nothing else is pending) whose `miso`
carries `{2'b10, addr, data}`. Check the echoed `op`/`addr` to detect a dropped command.

### 3.1 M0 pipe-cleaner register map
| Addr | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x000–0x0FF | `SRAM` | RW | X | 128 × 64-bit SRAM as 256 × 32-bit halves: `addr[7:1]` = row, `addr[0]` = half (0 = bits 31:0, 1 = bits 63:32; the write mask protects the other half). While busy: writes are dropped (the echo is still the write data), reads return 0. Contents are undefined after any reset (§6.2) |
| 0x100 | `ID` | RO | `32'h4745_4E30` ("GEN0") | sanity check |
| 0x101 | `SCRATCH` | RW | 0 | read-back test; also the fill seed |
| 0x102 | `LFSR` | RO | – | bits 31:0 of the LFSR when the read executes |
| 0x103 | `STATUS` | RO | – | bit 0 `pll_lock` (synchronized), bit 1 `bypass` (synchronized), bit 2 `busy`, bit 3 `done` |
| 0x104 | `CTRL` | RW | 0 | bit 0 `lfsr_en`; bit 1 `fill`; bit 2 `checksum`; bits 7:4 heartbeat select |
| 0x105 | `CHECKSUM_LO` | RO | 0 | bits 31:0 of the 64-bit checksum |
| 0x106 | `CHECKSUM_HI` | RO | 0 | bits 63:32 |
| other | – | – | – | reads return 0, writes are ignored |

- **CTRL bits 1 and 2** start an operation when written with 1 while not busy; both together run
  fill, then checksum. They read back as 1 while that operation is pending or running. Writes to
  `CTRL` while busy still update `lfsr_en` and the heartbeat select; the start bits are ignored.
- **fill:** load the LFSR with the seed `{SCRATCH, 32'hFFFF_FFFF}`, then write row r = 0 … 127
  with the LFSR value after r steps, one row per core cycle (128 cycles).
- **checksum:** clear CHECKSUM, read rows 0 … 127 one per core cycle, XOR every row into CHECKSUM
  (128 cycles plus 3 to drain the read pipeline).
- **busy** (STATUS bit 2) is 1 from the start of an operation until its last row is written or
  folded into CHECKSUM; **done** (bit 3) is set then and cleared when the next operation starts.
- **LFSR:** 64-bit Fibonacci, polynomial x^64 + x^63 + x^61 + x^60 + 1 (maximal length):
  `next = {lfsr[62:0], lfsr[63] ^ lfsr[62] ^ lfsr[60] ^ lfsr[59]}`. Steps every core cycle while
  `lfsr_en` = 1 or a fill runs. Resets to `64'h1` (synchronous reset, D-002).
- **heartbeat** = bit (4 + CTRL[7:4]) of a free-running core-clock counter, registered: frequency
  f_core / 2^(5 + CTRL[7:4]). After reset: 31.25 MHz at 1 GHz, 781.25 kHz in bypass.

`fill` and `checksum` exist to exercise the SRAM write and read paths at 1 GHz, the same path
type that limits M1/M2 timing, and to give the gate-level simulation an at-speed test. Every SRAM
input comes straight from a flop and `rdata` is registered with no logic in front.

### 3.2 GenASM register map (M1+)
TBD (Srijan, M1 day 2): k, W/O (if programmable), mode (filter / align), start, busy/done, error
counters. The ID register stays at 0x100 with a new value.

## 4. Stream format (M1+)
TBD (Srijan, M1 day 2): framing of a task (header with lengths and k, then text bases, then
pattern bases, 4 bases per byte), output (edit distance; then CIGAR characters in M2), and
backpressure. Lengths are 16-bit fields (§1 `TEXT_MAX`, `PAT_MAX`). The streams cross into the
core through `rtl/common/async_fifo.sv`.

## 5. Golden-model dump format (contract between model and testbenches)
[dump_format.md](dump_format.md), version 1.0 (Lixuan), frozen 2026-11-28 (task L-2).
It defines the text records (per window, text iteration i and error level d: R[d], oldR[d] and
the M/S/D/I bitvectors; the hit; every traceback step ⟨patternI, textI, curError, op⟩; the
CIGAR and result), the `$readmemh` files the testbenches load, and the file naming. Its §6
lists behavior of the C model that the paper does not describe and that the RTL must match;
§6.2 is an open question for M1 (Srijan, M1 day 2).

## 6. Clocks, resets and CDC

### 6.1 Clocks
| Clock | Source | Frequency | Domain contents |
|---|---|---|---|
| `clk_core` | PLL (R=0, F=39, OD=3'b001) or `ref_clk` in bypass | 1 GHz (bypass: 25 MHz) | DC/TB datapath, SRAMs, core regfile |
| `spi_sclk` | pad | ≤ 25 MHz | SPI shift registers |
| `clk_stream` (M1) | pad | ~100 MHz | stream FIFOs (write/read side) |

`rtl/top/clk_rst_gen.sv`: the PLL is `u_clk_rst_gen/u_pll`; `CKMUX2D8BWP16P90 u_clk_mux` selects
the core clock with `S = pll_bypass` (0 = PLL FOUT on I0, 1 = `ref_clk` on I1). The flow must
preserve the mux. The PLL's own `BP` pin is tied to 0.

SDC (`flow/syn/constraints/`): `pc_top.sdc` plus one mode file. Clocks `ref_clk` (40 ns, port),
`clk_pll` (1.0 ns, on `u_pll/FOUT`) and `spi_sclk` (40 ns, port), declared asynchronous with
`set_clock_groups -asynchronous -allow_paths`. **`-allow_paths` is required:** without it the
clock groups are false paths, which override the `set_max_delay` limits on the crossings below.
The crossings that have a `set_max_delay` in §6.3 also have `set_false_path -hold` (D-011): hold
between asynchronous clocks has no meaning, and checking it would make hold fixing insert delay
cells on the crossings. Any other path between the clocks is still checked for setup and hold.
Mode `func` (`pc_top_func.sdc`) sets `u_clk_mux/S` to 0, mode `bypass` (`pc_top_bypass.sdc`) to 1.
The PLL `.lib` has a zero-delay arc FIN → LD; the SDC cuts it (`set_disable_timing`) so that
`ref_clk` does not propagate as a clock into the lock synchronizer and the core reset.

### 6.2 Resets and power-up
- **Core (`clk_core`):** `rst_core_n` = `reset_sync` on `clk_core` of
  `rst_n & (pll_lock | pll_bypass)`: asynchronous assert, deassert on the second core-clock edge.
  The core is held in reset until the PLL locks (or bypass is selected). Per D-002, registers that
  reset to 0 use it asynchronously; registers that reset to other values (the LFSR) use it
  synchronously.
- **SPI (`spi_sclk`):** no free-running clock, so `rst_n` resets the SPI logic directly,
  asserting and deasserting asynchronously. `cs_n` = 1 asynchronously clears the bit counters;
  the request toggle, holding registers and acknowledge synchronizer are reset only by `rst_n`.
- **Core-only reset** (PLL loses lock while `rst_n` = 1): the core resets its acknowledge toggle
  while the SPI side keeps its request toggle, so the last accepted command may be executed once
  more when the core leaves reset (if the toggle was 1); the protocol is consistent again after it.
- **SRAM contents are undefined after any reset** (power-up, `rst_n`, or a core-only reset).
  The SRAM input registers clear asynchronously, so a reset during an access can change `CEB`,
  the address and the data inside the macro's setup/hold window: the access may hit any row, and
  the TSMC model then sets the whole array to X. Software writes an SRAM before reading it. This
  applies to every SRAM on the chip (M0 pipe-cleaner SRAM, M1 DC-SRAM, M2 TB-SRAMs); none of them
  is expected to hold data across a reset.
- **Power-up sequence:** `rst_n` = 0 and `pll_pd` = 1 for ≥ 1 µs (the PLL needs PD high for 1 µs
  to initialize), with `ref_clk` running; `rst_n` = 1; `pll_pd` = 0; wait for `pll_lock`
  (`STATUS` bit 0); the core leaves reset two core cycles after lock. Lock takes about 200 µs in
  the PLL model (3 µs with `PseudoMode = 1`, which tests set with
  `-defparam <tb>.u_clk_rst_gen.u_pll.PseudoMode=1`). In bypass, the core runs as soon as `rst_n`
  is high; `pll_pd` may stay 1.

### 6.3 Crossings
| Signal | From → to | Synchronizer | SDC |
|---|---|---|---|
| SPI request (`u_spi/u_req_sync`) | `spi_sclk` → `clk_core` | `pulse_sync`: toggle + `sync2` + edge detect | `set_max_delay 1.0 -ignore_clock_latency` to `*_sync_q1_reg*` |
| SPI command `hold_*` → `cap_*` | `spi_sclk` → `clk_core` | none: quasi-static, written at the 44th `sclk` edge, captured when the request arrives | `set_max_delay 1.0 -ignore_clock_latency -from hold_* -to cap_*` |
| SPI acknowledge (`ack_tgl` → `u_spi/u_ack_sync`) | `clk_core` → `spi_sclk` | `sync2` | the `*_sync_q1` rule |
| SPI response `resp_hold` → `spi_miso` | `clk_core` → pad | none: quasi-static, written ≥ t_GAP before it is read; combinational bit mux | `set_max_delay 10.0 -ignore_clock_latency` to the port |
| `pll_lock`, `pll_bypass` → STATUS (`u_status_sync`) | async → `clk_core` | `sync2` (2 bits, independent) | LD arc cut; `pll_bypass` port false path |
| `rst_n`, PLL lock → `rst_core_n` | async → `clk_core` | `reset_sync` | false path from the ports; LD arc cut |
| `rst_n` → SPI logic | async → `spi_sclk` | none (asynchronous reset, §6.2) | false path from the port |
| `spi_cs_n` → SPI bit counters (async clear) | pad → `spi_sclk` | none: protocol timing (§3.0) | input delay on `spi_sclk` (recovery/removal) |
| `heartbeat`, `pll_lock` pads | `clk_core` / async → pad | none: monitors | false path to the ports |
| M1 streams (`async_fifo`) | `clk_stream` ↔ `clk_core` | gray pointers through `sync2`; storage read after its pointer is synchronized | the `*_sync_q1` rule; `fifo_mem` → read side `set_max_delay` (M1) |

Synchronizer first stages are named `*_sync_q1` (`sync2`: `data_sync_q1`, `reset_sync`:
`rst_sync_q1`). Gate-level simulation must turn timing checks off on those flops (they sample
asynchronous data by design), and LEC and the SDC find them by that name.

## 7. Physical constraints

Owner: Haseeb. The floorplan values below are set in `flow/common/design_config.tcl` (`CFG(...)`)
and `flow/common/tech.tcl` (`TECH(...)`), or derived from them and the macro LEFs (§7.3:
`flow/common/fp_study.tcl`). Those files are the source; this section explains them.

### 7.1 M0 pipe-cleaner (`pc_top`), as implemented (DRC, antenna and LVS clean)

| Item | Value | Notes |
|---|---|---|
| Die | 1043.64 × 1042.56 µm | TSMC Lab die less four bump pitches, on the site (0.09) and row (0.576) grid |
| Core | 644.04 × 646.272 µm, margins 199.8 (left, right) and 198.144 (bottom, top) | 1122 rows; the lowest row is R0 and the floorplan is created with `-flip s` |
| Signal pads | left, bottom to top: `pll_pd`, `pll_bypass`, `ref_clk`, `rst_n`; right: `heartbeat`, `pll_lock`, `spi_miso`, `spi_mosi`, `spi_cs_n`, `spi_sclk` | all `PDCDG_H` (§2.1); positions in `CFG(io_pads)` |
| Supply pads | bottom and top: one `PVDD1CDGM_V` and one `PVDD2CDGM_V` each | corners `PCORNER` × 4, `PFILLER*` between the pads |
| Bumps | two 4 × 4 arrays of `PAD80APB_LF_BU` on a 214 µm pitch, centres from (147.28, 146.476) and (254.28, 253.476) | 16 routed to pads on AP (10 signals, 2 `VDD`, 2 `VSS`, 2 `VDDPST`); 12 tied down through AP stripes: 5 `VDD` and 5 `VSS` to the core mesh (two of the `VSS` are the PLL's ground bumps), `AVDD` and `DVDD` to the PLL supply islands; 4 unassigned; `CFG(bump_assign)` |
| PLL `u_clk_rst_gen/u_pll` | (244.98, 225.792), R180, keep-out 10.08 × 10.368 µm | orientation and keep-out of the TSMC Lab; its `AVDD` and `DVDD` are two islands cut out of the M10/M11 mesh over its left third |
| SRAM `u_pc_core/u_sram/u_mem` | (648.9, 497.664), R0, halo 2.0 µm | |
| Power grid | M1 rails; M9 vertical, 0.45 wide, pitch 14.4, not over the PLL; M10 horizontal, 2.7 wide, pitch 9.216; M11 vertical, 7.2 wide, pitch 20; AP stripes from the mesh bumps and three AP straps (`CFG(ap_ties)`) that join the pad-ring supplies to the core mesh | M10/M11 phase is fixed to the PLL |
| Signal routing | M2 to M9; clock trunks on M8 to M9 (`TrunkNDR`, shielded), leaves on M4 to M7 (`LeafNDR`) | |

### 7.2 Rules for placing macros (all milestones)

- Macro origins are on the site and row grid measured from the core corner; only R0, R180, MX and
  MY are allowed (FinFET macros cannot be rotated by 90°). The preflight checks both.
- The core has an even number of rows, its lowest row is R0 (`-flip s`) and the boundary tap
  cells are placed, as in the TSMC Lab. Without these Calibre reports `CCPC.R.1` and a floating
  N-well that Innovus does not see.
- SRAM halo 2.0 µm (`CFG(macro_halo)`); PLL keep-out as in §7.1 (`TECH(pll_halo)`).
- `TS1N16ADFPCLLLVTA128X64M4SWSHOD` is 25.745 × 143.856 µm and has all 210 signal pins on its
  right edge (M1 to M3), with its supply pins on M4. A macro therefore needs logic on its pin side
  only: two macros face each other across one shared pin channel (R0 on the left, MY on the
  right), and their other sides may sit back to back.
- New pads follow §2.1: `_H` on the left and right sides, `_V` on the bottom and top.
- The fill stage moves the first row of FEOL fill beside each pad-ring corner
  (`flow/pv/drv_fill_seam.tcl`). For a new die size, check that `make drc` is still clean at the
  four corners: the fill stage's `corner_fill_checked` gate only confirms that the step ran.

### 7.3 M1/M2 macro floorplan (task H-9, D-010)

The study places the macro set of the full chip (192 TB macros, 8 DC macros, the PLL) on the
placeholder netlist `rtl/pc/fp_study_top.sv`, without pads, and compares arrangements on core
area, channel width, the length of the PE-to-PE links, wire length, early global-route congestion
and the slack of the placed, unoptimized netlist. `make syn MS=m0 DESIGN=fp_study_top`, then
`make fpstudy` (`FP_ARR=a_ring` for one arrangement). The arrangements are `CFG(fp_study_arrs)`:

| | Arrangement | Core (µm) | Core area | Pin channel (placeable) | Other channel (placeable) |
|---|---|---|---|---|---|
| a, a_ring | 8 × 8 grid of PE tiles, the three macros of a tile side by side; PLL and DC macros in a column on the left | 1305.45 × 1274.112 | 1.663 mm² | 19.98 (15.84) | 14.4 (9.792) between macro rows |
| b | two rows of 32 tiles with a logic spine between them, the three macros of a tile stacked; PLL and DC macros in a strip at the bottom | 1228.5 × 1344.384 | 1.652 mm² | 19.98 (15.84) | 60.48 (55.872) spine |
| c, c_ring | as a, with narrower channels | 1244.97 × 1204.992 | 1.500 mm² | 14.94 (10.8) | 4.608 (0) between macro rows |

In all of them the macros stand in columns that face each other in pairs across a pin channel
and sit back to back (4.14 µm, no cells: twice the 2.0 µm halo after it snaps to the site grid) on
the other side. a, b and c number the tiles along a
serpentine; a_ring and c_ring number them around a closed loop, so that the link from PE 63
back to PE 0 of the cyclic array is also between neighbours. The macros alone are 0.887 mm² (TB
0.711, PLL 0.130, DC 0.047; the DC macro is 28.387 × 204.960 µm with all 221 signal pins on its
right edge, like the TB macro). If the M0 pad-ring margins (§7.1) are kept, the dies are about
1.71 × 1.67 (a), 1.63 × 1.74 (b) and 1.64 × 1.60 mm (c), all under the Lab's 1.9 × 1.9 mm; the
M1 pad and bump count (§2.2: TBD, Srijan, M1 day 2) may change the margins.

Result (2026-12-07, Innovus 25.1, placement and early global route, no optimization, no power
grid; 31,554 µm² of logic; reports and pictures in `results/m0/floorplan_study/`):

| | Tile links, mean / longest / wrap (µm) | Early-route wire length | Overflow H / V | Worst setup slack without the core reset net (ss −40 °C / ss 125 °C) |
|---|---|---|---|---|
| a | 119 / 158 / 1109 | 2.02 m | 0.00 % / 0.00 % | +0.290 / +0.216 ns |
| a_ring | 123 / 158 / 158 | 1.86 m | 0.00 % / 0.00 % | +0.423 / +0.394 ns |
| b | 46 / 502 / 502 | 4.28 m | 0.00 % / 0.02 % | +0.326 / +0.265 ns |
| c | 111 / 149 / 1040 | 1.88 m | 0.00 % / 0.00 % | +0.400 / +0.366 ns |
| c_ring | 115 / 149 / 149 | 1.72 m | 0.00 % / 0.00 % | +0.471 / +0.456 ns |

Tile links are centre to centre of the tiles' macros. The slack leaves out the unbuffered core
reset net, which otherwise sets the worst path in every arrangement (−2.1 to −9.2 ns, depending
on where the reset synchronizer lands). Decision (D-010, accepted 2026-12-10): a_ring, core
1305.45 × 1274.112 µm. Logic, boundary cells and taps together fill 11 to 14 % of the area outside
macros and halos (the placeholder logic alone 5 to 7 %), so no arrangement shows congestion and
the study does not give the minimum channel width; rerun it on the real netlist before narrowing
the channels to those of c_ring.
