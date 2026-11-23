# GenASM-N16 architecture specification

| | |
|---|---|
| Version | 0.1 (template). Becomes 1.0 when frozen at the end of M0 day 5 (task E-3) |
| Status | draft |
| Section owners | §1 Srijan + Lixuan · §2 Srijan + Haseeb · §3 Srijan · §4 Srijan · §5 Lixuan · §6 Srijan + Haseeb · §7 Haseeb |

Rules: every **TBD** gets an owner's name next to it. Once frozen, changes need a
`docs/decisions.md` entry and a note to the other two members. Proposed values below come from
the execution plan; change them if the team disagrees, but write down why.

---

## 1. Parameters (single source: `rtl/pkg/genasm_pkg.sv`)

| Name | Proposed | Meaning |
|---|---|---|
| `NUM_PE` | 64 | PEs in the cyclic GenASM-DC array (PE x handles error levels d ≡ x mod NUM_PE) |
| `WORD` | 64 | bitvector word width (bits) |
| `W` | 64 | window size (text and pattern characters per window) |
| `O` | 24 | window overlap |
| `K_MAX` | 64 | largest per-window error threshold (the C code uses min(k, W)) |
| `BASE_W` | 2 | bits per base: **A=2'b00, C=2'b01, G=2'b10, T=2'b11** (matches the bitmask order A,C,G,T in `generatePatternBitmasksACGT`) |
| `TEXT_MAX`, `PAT_MAX` | TBD (Srijan) | longest text region / pattern one task accepts |

Non-ACGT input (e.g. `N`): proposed (Lixuan): not supported. A base is 2 bits, so the chip cannot
represent `N`; the host replaces or removes it before sending a task, and the model tools reject it.
What the C model does with it is in [dump_format.md](dump_format.md) §6.4.

## 2. Top-level ports and pad list

### 2.1 M0 pipe-cleaner (`rtl/pc/pc_top.sv`)
| Pad signal | Dir | Pad cell | Notes |
|---|---|---|---|
| `ref_clk` | in | PDCDG_* | 25 MHz; PLL FIN and bypass clock |
| `rst_n` | in | PDCDG_* | async assert, synchronized deassert per domain |
| `pll_bypass` | in | PDCDG_* | 1 = core runs on `ref_clk` (CKMUX2) |
| `pll_pd` | in | PDCDG_* | PLL power-down |
| `spi_sclk`, `spi_cs_n`, `spi_mosi` | in | PDCDG_* | SPI mode 0 |
| `spi_miso` | out | PDCDG_* | |
| `pll_lock` | out | PDCDG_* | PLL LD |
| `heartbeat` | out | PDCDG_* | core-clock divided by 2^N, proves the core clock runs |
| `VDD`/`VSS`, `VDDPST`, PLL `AVDD`/`DVDD` | power | PVDD1CDGM_* / PVDD2CDGM_* / bumps | counts TBD (Haseeb) |

Pad tie-offs (TSMC `Lab/Design/top/rtl/IO_PAD.v`): input `I=0 OEN=1 IE=1`, read `C`;
output `OEN=0 IE=0`, drive `I`. `_H` vs `_V` variant: by pad-ring side (Haseeb decides in the floorplan).

### 2.2 GenASM chip (M1+)
TBD (Srijan): SPI (4), stream in (8 data + valid + ready + clock), stream out (8 + valid +
ready), ref clock, reset, PLL control and lock, test/bypass pins. Total signal pads: TBD.

## 3. SPI protocol and register map

Proposed (D-008): mode 0, MSB first, 44-bit message `{op[1:0], addr[9:0], data[31:0]}`,
`op = 2'b10` read, `2'b11` write. Reads return data during the **next** transaction.
TBD (Srijan): exact timing, what a read returns in the first transaction after reset, and what
happens on a malformed transaction.

### 3.1 M0 pipe-cleaner register map
| Addr | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x000–0x0FF | `SRAM` | RW | X | 128 × 64-bit SRAM as 256 × 32-bit halves: `addr[7:1]` = row, `addr[0]` = half (BWEB masks the other half) |
| 0x100 | `ID` | RO | `32'h4745_4E30` ("GEN0") | sanity check |
| 0x101 | `SCRATCH` | RW | 0 | read-back test |
| 0x102 | `LFSR` | RO | – | snapshot of the core-clock LFSR, taken on read request |
| 0x103 | `STATUS` | RO | – | bit 0 `pll_lock` (synchronized), bit 1 `bypass`, bit 2 `busy`, bit 3 `done` |
| 0x104 | `CTRL` | RW | 0 | bit 0 `lfsr_en`; bit 1 `fill` (write all 128 rows from the LFSR at core speed); bit 2 `checksum` (read all rows at core speed, XOR into CHECKSUM); bits 7:4 heartbeat divider select |
| 0x105 | `CHECKSUM_LO` | RO | 0 | bits 31:0 of the 64-bit checksum |
| 0x106 | `CHECKSUM_HI` | RO | 0 | bits 63:32 |

`fill` and `checksum` exist to exercise the SRAM write and read paths at 1 GHz, the same path
type that limits M1/M2 timing, and to give the gate-level simulation an at-speed test.

### 3.2 GenASM register map (M1+)
TBD (Srijan): k, W/O (if programmable), mode (filter / align), start, busy/done, error counters.

## 4. Stream format (M1+)
TBD (Srijan): framing of a task (header with lengths and k, then text bases, then pattern bases,
4 bases per byte), output (edit distance; then CIGAR characters in M2), and backpressure.

## 5. Golden-model dump format (contract between model and testbenches)
[dump_format.md](dump_format.md), draft 1.0 (Lixuan), frozen once Srijan approves (task L-2).
It defines the text records (per window, text iteration i and error level d: R[d], oldR[d] and
the M/S/D/I bitvectors; the hit; every traceback step ⟨patternI, textI, curError, op⟩; the
CIGAR and result), the `$readmemh` files the testbenches load, and the file naming. Its §6
lists behavior of the C model that the paper does not describe and that the RTL must match;
§6.2 is an open question for M1.

## 6. Clocks, resets and CDC
| Clock | Source | Frequency | Domain contents |
|---|---|---|---|
| `clk_core` | PLL (R=0, F=39, OD=3'b001) or `ref_clk` in bypass | 1 GHz (bypass: 25 MHz) | DC/TB datapath, SRAMs, core regfile |
| `spi_sclk` | pad | ≤ 25 MHz | SPI shift registers |
| `clk_stream` (M1) | pad | ~100 MHz | stream FIFOs (write/read side) |

Crossings: TBD (Srijan) lists each signal crossing, its synchronizer type and its SDC constraint.

## 7. Physical constraints
TBD (Haseeb): die size, pad-ring side assignment, bump map, PLL placement, macro placement rules,
power-grid layers, keep-outs. Floorplan study result (task H-9) goes here.
