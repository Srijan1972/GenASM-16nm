# GenASM-N16 architecture specification

| | |
|---|---|
| Version | 1.1, frozen 2026-12-14 (M1 task E1-2). Since 1.0 (frozen 2026-11-28, task E-3): §1, §2.2, §3.2, §4, §6 and §8 for the M1 chip (D-011, D-012, D-013); the §5 note on the reference tools; §7 (D-010, D-014) |
| Status | frozen: changes need a `docs/decisions.md` entry |
| Section owners | §1 Srijan + Lixuan · §2 Srijan + Haseeb · §3 Srijan · §4 Srijan · §5 Lixuan · §6 Srijan + Haseeb · §7 Haseeb · §8 Srijan |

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
| `TEXT_MAX` | 16384 | longest text one M1 task accepts: one DC-SRAM half of 512 words × 32 bases (§8.2, D-012). The header field is 16 bits (§4.2); M2 may raise the limit with its windowed text buffer |
| `PAT_MAX` | 64 | longest pattern one M1 task accepts: one bitvector word (D-012). M2's windows take longer patterns |

The package also defines the SRAM geometry (`SRAM_ROWS` = 128, `SRAM_AW` = 7, `SRAM_DW` = 64,
`DC_BANKS` = 8, `DC_AW` = 10), the SPI message fields (`SPI_OP_W` = 2, `SPI_ADDR_W` = 10,
`SPI_DATA_W` = 32, `SPI_MSG_W` = 44), the stream constants of §4 (`STREAM_W` = 8,
`STREAM_HDR_BYTES` = 8, `STREAM_RES_BYTES` = 4, `STREAM_IN_MAGIC` = 165 = 8'hA5,
`STREAM_OUT_MAGIC` = 90 = 8'h5A, `RX_FIFO_DEPTH` = `TX_FIFO_DEPTH` = 8), the types `bv_t`,
`base_t`, `tb_op_t` (M=0, S=1, D=2, I=3, the codes of the dump's `tb.hex`), `spi_op_t`,
`tok_kind_t` (§8.3) and `res_status_t` (§4.3), and the start-value codes `DC_FILTER` = 0 and
`DC_WINDOW` = 1 (§4.2). Write each parameter as `localparam int NAME = <decimal>;` on its own line:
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

### 2.2 GenASM chip (M1+, `rtl/top/genasm_top.sv`; D-013)

31 signal pads: the 10 of M0 (§2.1, unchanged) and 21 for the streams.

| Pad signal | Dir | Side | Notes |
|---|---|---|---|
| `ref_clk`, `rst_n`, `pll_bypass`, `pll_pd` | in | left | as §2.1 |
| `pll_lock`, `heartbeat` | out | left | as §2.1 |
| `spi_sclk`, `spi_cs_n`, `spi_mosi` | in | right | as §2.1 |
| `spi_miso` | out | right | as §2.1 |
| `stream_clk` | in | bottom | clock of both streams, from the host, ≤ 100 MHz (`clk_stream`, §6.1). Must run whenever the chip leaves reset (§6.2) |
| `si_data[7:0]`, `si_valid` | in | bottom | input stream: task bytes (§4) |
| `si_ready` | out | bottom | input stream: 1 = the chip takes the byte at the next rising `stream_clk` edge if `si_valid` = 1 |
| `so_data[7:0]`, `so_valid` | out | top | output stream: result bytes (§4.3) |
| `so_ready` | in | top | output stream: 1 = the host takes the byte |
| supplies | power | left, right, top | 2 × `PVDD1CDGM_H` (core supply, left and right) and 3 × `PVDD2CDGM` (I/O supply `VDDPST`: `_H` left and right, `_V` top). PLL `AVDD`/`DVDD` come through bumps as in §2.1; bump counts in §7.4 |

All signal pads are `PDCDG_H`/`PDCDG_V` with the §2.1 tie-offs. The sides are those of D-013,
which Haseeb's pad ring kept (c12dedd, §7.4): clock, reset and PLL next to the PLL, SPI on the
right, the input stream on the bottom and the output stream on the top, so 10 pads are `_H` and 21
`_V`. `genasm_top.sv` has one `H_<SIGNAL>` bit per pad (`H_SI_DATA` and `H_SO_DATA` are 8-bit
vectors); the preflight checks each bit against the pad's side in `CFG(io_pads)`.

**Stream timing at the pins.** Both streams are synchronous to `stream_clk`: a byte moves at a
rising edge at which `valid` and `ready` are both 1. The host drives `si_data`, `si_valid` and
`so_ready` from the rising edge, valid 0.5 to 3.0 ns after it, and samples `si_ready`, `so_data`
and `so_valid` at the next rising edge with 3.0 ns setup and 0.5 ns hold
(`flow/syn/constraints/genasm_top.sdc`). The chip drives its three outputs from registers.
`si_valid` may be held at 1 for a byte until `si_ready` is 1; `so_ready` may be 0 for any time.
At 100 MHz the input stream carries 100 MB/s = 400 Mbases/s (§4.5).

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

### 3.2 GenASM register map (M1+, `rtl/top/genasm_core.sv`; D-013)

The SPI protocol of §3.0 is unchanged. Tasks come over the input stream (§4); k and the start
value are per task in the header, so there is no "start" or k register. The registers configure,
observe and count.

| Addr | Name | Access | Reset | Description |
|---|---|---|---|---|
| 0x000–0x0FF | `DC_SRAM` | RO | X | the DC-SRAM bank selected by `CTRL[10:8]` as 256 × 32-bit halves: `addr[7:1]` = row, `addr[0]` = half (0 = bits 31:0). Read only while `STATUS.idle` = 1; while `dc_busy` = 1 it reads 0. Writes are ignored (the echo is still the write data). Contents are undefined after any reset (§6.2). For bring-up and tests: text beyond base m−1+min(k, m−1) never changes a result (D-012), so only this read shows what the banks hold |
| 0x100 | `ID` | RO | `32'h4745_4E31` ("GEN1") | sanity check |
| 0x101 | `SCRATCH` | RW | 0 | read-back test |
| 0x102 | `CONFIG` | RO | `32'h4040_4000` | `{NUM_PE[7:0], PAT_MAX[7:0], TEXT_MAX[15:0]}` of this build |
| 0x103 | `STATUS` | RO | – | bit 0 `pll_lock` (synchronized), 1 `bypass` (synchronized), 2 `rx_busy` (inside a task on the input stream), 3 `dc_busy` (a task in the runner: running, draining or result pending), 4 `tx_busy` (a result record is entering the output FIFO), 5 slot 0 full, 6 slot 1 full, 7 `idle` (bits 2 to 6 all 0) |
| 0x104 | `CTRL` | RW | 0 | bit 0 `hold`: 1 = do not start a new task on the input stream (a task already started is finished; the FIFO then fills and `si_ready` goes to 0); bit 1 `clear`: write 1 to clear the five counters (reads 0); bits 7:4 heartbeat select (§3.1); bits 10:8 DC-SRAM bank for 0x000–0x0FF |
| 0x105 | `TASKS_IN` | RO | 0 | task headers received (MAGIC found), rejected ones included |
| 0x106 | `TASKS_OUT` | RO | 0 | result records handed to the output stream |
| 0x107 | `SYNC_DROPS` | RO | 0 | bytes dropped while looking for a MAGIC byte (§4.4) |
| 0x108 | `REJECTS` | RO | 0 | headers rejected (§4.4) |
| 0x109 | `LAST_RESULT` | RO | 0 | `{8'h0, TAG, 6'b0, STATUS[1:0], ED}` of the last result record |
| 0x10A | `LAST_CYCLES` | RO | 0 | core cycles of the last DC run, from its start to its result (§4.5) |
| 0x10B | `DC_CYCLES` | RO | 0 | core cycles with a task in the runner since reset or `clear` (utilization) |
| other | – | – | – | reads return 0, writes are ignored |

Counters are 32 bits and wrap. Every command is answered one core cycle after it arrives, except
a `DC_SRAM` read, which is answered when the read data returns (4 core cycles, within t_GAP).
`heartbeat` is as in §3.1. `ID`, `SCRATCH`, `STATUS` and `CTRL` keep their M0 addresses, and
`STATUS` bits 0 and 1 their meaning, so the M0 host procedures carry over.

## 4. Stream format (M1+; D-013)

`rtl/io/stream_rx.sv` and `rtl/io/stream_tx.sv`. The streams cross into the core through
`rtl/common/async_fifo.sv` (§6.3).

### 4.1 Framing and flow control
Both streams are byte streams with valid/ready on `stream_clk` (§2.2). The input stream carries
tasks back to back; the output stream carries one result record per task header, in the order
of the headers. Either side may stall at any byte: the host by dropping `si_valid` or
`so_ready`, the chip by dropping `si_ready` (its 8-byte input FIFO is full, both task slots are
taken, or `CTRL.hold` = 1). Multi-byte fields are little-endian.

### 4.2 Task
| Byte | Field | Value |
|---|---|---|
| 0 | `MAGIC` | `8'hA5` |
| 1 | `TAG` | any; echoed in the result record |
| 2 | `FLAGS` | bit 0 `MODE`: 0 = FILTER (`R[d]` starts at all ones << d, upstream `genasm_filter.c`), 1 = WINDOW (`R[d]` starts at all ones, the aligner's DC of one window; with n ≤ 64 the result is `genasm_dump`'s window 0). Bits 7:1 must be 0 |
| 3 | `K` | error threshold, 0 to 255 |
| 4, 5 | `M` | pattern length m, 1 to `PAT_MAX` = 64 |
| 6, 7 | `N` | text length n, 1 to `TEXT_MAX` = 16384 |
| 8 … | pattern | ceil(m/4) bytes |
| … | text | ceil(n/4) bytes |

Bases are packed 4 per byte in sequence order, the first in bits 1:0, then 3:2, 5:4, 7:6, with
A = 0, C = 1, G = 2, T = 3 (§1 `BASE_W`). The pattern and the text each start on a new byte;
the unused bits of their last byte are ignored. The pattern comes first so that its bitmasks are
ready when the text is stored.

The result is the C model's for the same (text, pattern, k): FILTER as `genasm_filter_dump`,
WINDOW as window 0 of `genasm_dump` (D-012). Only text bases 0 .. m−1+min(k, m−1) can change it,
so a host may send just those (at most 127) without changing any result.

### 4.3 Result record
| Byte | Field | Value |
|---|---|---|
| 0 | `MAGIC` | `8'h5A` |
| 1 | `TAG` | the task's `TAG` |
| 2 | `STATUS` | bits 1:0: 0 `HIT`, 1 `MISS` (no match within k), 2 `REJECT` (§4.4), 3 `LIMIT` (only in builds with `NUM_PE` < 64; cannot occur in the chip). Bits 7:2 are 0 |
| 3 | `ED` | the edit distance (0 to 64) for `HIT`, `8'hFF` otherwise |

M2 adds records that carry CIGAR characters; it will add a record type in byte 2's free bits.

### 4.4 Errors
- **Lost framing.** Where a header must start, a byte other than `8'hA5` is dropped and counted in
  `SYNC_DROPS`; the chip takes the next `8'hA5` as a header. A host that sees `SYNC_DROPS` move
  should stop, wait for the results of the tasks it has sent, and restart with a reset.
- **Rejected header.** m = 0, m > 64, n = 0, n > 16384 or a reserved `FLAGS` bit set: the chip
  reads and drops ceil(m/4) + ceil(n/4) payload bytes, counts the header in `REJECTS` (and
  `TASKS_IN`) and returns a `REJECT` record with the header's `TAG`, in order. Results therefore
  stay one per header.
- Data bytes are not checked: a pattern or text byte is never mistaken for a header, because the
  lengths say where the next header starts.

### 4.5 Throughput and latency
- Loading a task takes 8 + ceil(m/4) + ceil(n/4) bytes of the input stream: at 100 MHz, 10 ns per
  byte. The chip's side takes one base per core cycle.
- A DC run takes about n + 70 core cycles (`LAST_CYCLES`): about 4 to read the first text word,
  one per text base, 64 through the array and a few for the result.
- Two task slots (§8.2): a task loads while the previous one runs, so the chip runs at the rate
  of the slower of the two. At 1 GHz and 100 MHz the stream is the limit for every task: for
  m = 64 and n = 100, 490 ns to load and 170 ns to compute.
- The result record leaves the chip a few stream cycles after the run ends.

## 5. Golden-model dump format (contract between model and testbenches)
[dump_format.md](dump_format.md), version 1.0 (Lixuan), frozen 2026-11-28 (task L-2).
It defines the text records (per window, text iteration i and error level d: R[d], oldR[d] and
the M/S/D/I bitvectors; the hit; every traceback step ⟨patternI, textI, curError, op⟩; the
CIGAR and result), the `$readmemh` files the testbenches load, and the file naming. Its §6
lists behavior of the C model that the paper does not describe and that the RTL must match.

**Which tool is the reference in M1 (D-012).** The mode in a task's header (§4.2) selects it:

| Task mode | Reference | Compared | Limits of the comparison |
|---|---|---|---|
| FILTER | `genasm_filter_dump` | `RESULT`: `status=ok ed=<d>` is `HIT` with ED = d, `status=no_alignment` is `MISS` | m ≤ 64; n ≤ 16384; any k (the filter does not cap it) |
| WINDOW | `genasm_dump`, window 0 only | `HIT 0 ed=<d>` or `MISS 0` | n and m ≤ 64, so that window 0 holds the whole text and pattern. The model goes on to further windows after its traceback; the M1 chip does not |

- Bitvector level (`verif/unit/dc_array`): R and oldR of every PE against the `DC` records of
  window 0, by (i, d). The chip computes levels 0 .. min(k, m−1) only (the level-m rule, §8.1);
  the dump has 0 .. k (filter) or 0 .. min(k, 64) (aligner), and the records above the chip's
  last level are not compared. The scoreboard is `verif/common/genasm_dc_sb_pkg.sv`.
- Result level (every chip test, `verif/unit/dc_ctrl`): the result record against the table
  above, from results-only vectors (dump_format §5). When no level up to min(k, m−1) hits and
  k ≥ m, the chip answers `HIT` with ED = m, which is also what both tools report.
- The two modes give different results only when the text ends before the pattern does
  (dump_format §6 item 9): WINDOW then reports more errors than FILTER, or no match. FILTER is
  the true edit distance against the best prefix of the text (checked against the
  dynamic-programming oracle `model/tools/edit_dp.c` in `make model-test`).
- Vectors are never committed or shared: each test's `prep.sh` builds the model and writes
  them in its run directory, from fixed seeds (D-009).

## 6. Clocks, resets and CDC

### 6.1 Clocks
| Clock | Source | Frequency | Domain contents |
|---|---|---|---|
| `clk_core` | PLL (R=0, F=39, OD=3'b001) or `ref_clk` in bypass | 1 GHz (bypass: 25 MHz) | DC/TB datapath, SRAMs, core regfile |
| `spi_sclk` | pad | ≤ 25 MHz | SPI shift registers |
| `clk_stream` (M1) | pad `stream_clk` | ≤ 100 MHz (SDC 10 ns) | stream side of both stream FIFOs, `so_valid`/`so_data` registers, `rst_stream_n` |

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
M1 (`genasm_top.sdc` and its two mode files) adds `clk_stream` (10 ns, port `stream_clk`) as a
fourth asynchronous group, the async-FIFO storage reads of §6.3 (`set_max_delay` of one period of
the reading clock, with the matching `set_false_path -hold`, D-011), and the stream I/O delays of
§2.2. In bypass mode the core (on `ref_clk`) still meets `clk_stream` only through the FIFOs.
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
- **Streams (`clk_stream`, M1):** `rst_stream_n` = `reset_sync` (`u_rst_stream_sync` in
  `genasm_top`) on `clk_stream` of the same request as the core, `rst_n & (pll_lock | pll_bypass)`:
  asynchronous assert, deassert on the second `clk_stream` edge. Both sides of each async FIFO
  therefore reset together, as `async_fifo` requires, also in a core-only reset; tasks and
  results in flight are lost and the host starts again after lock. `stream_clk` must run for
  `rst_stream_n` to deassert. While it is asserted `si_ready` and `so_valid` are 0. The SPI side
  keeps its own reset (above). For gate-level simulation the reset expression stays that of
  `pc_top`, `rst_n & (pll_bypass | (pll_lock & ~pll_pd))`.
- **DC datapath (M1):** `R`, `oldR`, the bitmasks and the text words have no reset (D-002 allows
  it): each pass loads the start value with its first token and every later value is computed
  from loaded ones (§8.1), so nothing is used before it is written, also after a core-only reset.
  Valid flags and control registers clear asynchronously.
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
| Input stream (`u_stream_rx/u_fifo`, 8 × 8 bits) | `clk_stream` → `clk_core` | `async_fifo`: gray pointers through `sync2` (`u_wptr_sync`, `u_rptr_sync`); an entry is read only after its write pointer is synchronized | the `*_sync_q1` rule; `fifo_mem_reg*` → `clk_core` registers `set_max_delay 1.0 -ignore_clock_latency` and `set_false_path -hold` |
| Output stream (`u_stream_tx/u_fifo`, 8 × 8 bits) | `clk_core` → `clk_stream` | the same | the `*_sync_q1` rule; `fifo_mem_reg*` → `so_data_q` `set_max_delay 10.0 -ignore_clock_latency` and `set_false_path -hold` |
| `rst_n`, PLL lock → `rst_stream_n` (M1) | async → `clk_stream` | `reset_sync` (`u_rst_stream_sync`) | false path from the ports; LD arc cut |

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
- The `VDD` pins of both SRAMs are a strip about 5 µm wide along the pin edge, on M4 (`VSS` runs
  over the whole width). They are connected only where an M9 `VDD` stripe crosses that strip, and
  the stripes are 14.4 µm apart, 9.6 µm in from the left core edge (§7.1). So the x position of a
  macro has to follow the stripes. The preflight does not check this.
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
1.71 × 1.67 (a), 1.63 × 1.74 (b) and 1.64 × 1.60 mm (c), all under the Lab's 1.9 × 1.9 mm. M1's
31 signal pads (§2.2) did keep these margins (§7.4). On the chip the PLL is 45.18 µm from the core
edge and not 10.08 as here, so every arrangement with the PLL on the left needs 35.10 µm more.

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
the channels to those of c_ring. The study had no power grid, and the macro positions above ignore
the M9 rule of §7.2. Neither a_ring nor c_ring can be used in M2 as generated: D-014.

### 7.4 M1 chip (`genasm_top`)

Design entry `m1/genasm_top` (c12dedd). D-014 has the reasons and what they mean for the M2
floorplan of D-010.

| Item | Value | Notes |
|---|---|---|
| Die | 1685.52 × 1684.224 µm (2.839 mm²) | TSMC Lab die less one bump pitch, on the site and row grid: `pc_top`'s die plus three bump pitches |
| Core | 1285.92 × 1287.936 µm (1.656 mm²), the margins of §7.1 | 2236 rows; the lowest row is R0, `-flip s` |
| Signal pads | left, bottom to top: `pll_pd`, `pll_bypass`, `ref_clk`, `rst_n`, `pll_lock`, `heartbeat`; right: `spi_miso`, `spi_mosi`, `spi_cs_n`, `spi_sclk`; bottom, left to right: `si_valid`, `si_data[0:3]`, `stream_clk`, `si_data[4:7]`, `si_ready`; top: `so_ready`, `so_valid`, `so_data[0:7]` | 10 `PDCDG_H` and 21 `PDCDG_V`; positions in `CFG(io_pads)`, each pad centred on its bump |
| Supply pads | `PVDD1CDGM_H` left and right; `PVDD2CDGM_H` left and right, `PVDD2CDGM_V` top | corners `PCORNER` × 4, `PFILLER*` between the pads |
| Bumps | two 7 × 7 arrays of `PAD80APB_LF_BU` on a 214 µm pitch, centres from (147.28, 146.476) and (254.28, 253.476): 98 | 39 routed to pads on AP (31 signals, 2 `VDD`, 3 `VSS`, 3 `VDDPST`); 55 tied down through AP stripes: 27 `VDD` and 26 `VSS` to the core mesh, `AVDD` and `DVDD` to the PLL supply islands; 4 unassigned; `CFG(bump_assign)` |
| PLL `u_clk_rst_gen/u_pll` | (244.98, 225.792), R180, keep-out 10.08 × 10.368 µm | the position, keep-out and supply islands of §7.1 |
| DC-SRAM `u_genasm_core/u_dc_sram/u_bank<b>/u_mem` | above the PLL, banks 0–3 at y = 605.952 and banks 4–7 at y = 825.408; x = 241.47 (R0), 293.4 (MY), 342.27 (R0), 394.2 (MY) in both rows; halo 2.0 µm | pairs face each other across a 23.54 µm pin channel (19.98 after the halos); 14.5 µm between the two rows. The x positions put an M9 `VDD` stripe across the `VDD` pins of every macro (§7.2). Signal nets are kept off M4 over the macros (`CFG(macro_route_block)`): their supply pins are on M4 |
| Power grid | as §7.1: M1 rails, M9, M10, M11 and AP stripes; four AP straps (`CFG(ap_ties)`) join two of the pad ring's `VDD` and two of its `VSS` bumps to the core mesh | M10/M11 phase is fixed to the PLL |
| Logic | no regions or fences: Innovus places the 64 PEs to the right of the DC-SRAM, the chain folded once, in about 330 × 140 µm | the PEs are not in the tiles of D-010 |

## 8. GenASM-DC datapath and DC-SRAM (M1; D-012)

```
 input stream ─► stream_rx ──tokens──► dc_ctrl ──────tokens──────► dc_array (64 × dc_pe) ─┐
 (async FIFO)    header parse,         loader:  slot s ◄─┐                                 │
                 base unpack           runner:  slot r ──┼─► dc_sram (8 × TS6)             │
                                       result ◄──────────┼──────────── res_valid/found/ed ─┘
 output stream ◄─ stream_tx ◄──────────┘ (4-byte record)
```

### 8.1 The array (`rtl/dc/dc_pe.sv`, `rtl/dc/dc_array.sv`)

- **Tokens.** A token is one text base i on its way down the array: valid, `first` (i = n−1),
  `last` (i = 0), the bitmask `PM[text[i]]`, and the task's start mode, `dmax` and m−1. `dc_ctrl`
  sends the tokens of a task in the order i = n−1 .. 0, at most one per core cycle. Bubbles are
  allowed; nothing stalls.
- **Schedule.** PE x computes level d = x for the token in its input and forwards it one cycle
  later, with its two registers: `r_q` = R[d] of base i and `old_q` = R[d] of base i+1. PE x+1
  uses them as R[d−1] and oldR[d−1] (dump_format §3.1), its own `r_q` as oldR[d], and level d+1
  is one cycle behind level d. Every PE input comes from a register of its neighbour.
- **Start values.** The first token of a pass makes each PE take the start value of its level as
  oldR (FILTER: all ones << d; WINDOW: all ones), so R, oldR and the bitmasks need no reset (§6.2).
- **Levels.** `dc_ctrl` sets `dmax` = min(k, m−1). PEs above `dmax` hold their registers, and
  the bitmask is only forwarded while the next level is computed, which saves power for small k.
  Each PE decides this for the next two PEs and passes it on as two register bits (`act`,
  `act1`), so the enable of a PE's 128 R registers, its most heavily loaded net, comes straight
  from a register.
- **Level-m rule (D-012).** After any base, R[d] is 0 in bits 0 .. d−1, so R[m] is always 0 at
  bit m−1. Levels 0 .. min(k, m−1) decide the result: the lowest of them with a 0 at bit m−1 is the
  edit distance; if none, the answer is m when k ≥ m and no match otherwise. At most 64 levels, so
  with `NUM_PE` = 64 the array never wraps.
- **Hit detection.** On the last token, PE x tests level x−1 (the R[x−1] in its input) and a stage
  after PE 63 tests level 63. `found` and the level travel with the token, so the lowest hit wins,
  and `res_valid` comes one cycle after the last token leaves PE 63.
- **Passes.** With `NUM_PE` < 64 the user of `dc_array` sends the text again for levels
  `NUM_PE` .. 2·`NUM_PE`−1 and so on, feeding back R of the last level and `found` (ports
  `in_r`, `in_old`, `in_found`, `in_ed`, `in_pass`). `dc_ctrl` uses one pass: in a build with
  fewer PEs a task that needs more levels gets `LIMIT` (§4.3).
- **Unit tests.** `g_pe[x].u_pe.r_q` and `.old_q` hold R[d] and oldR[d] of the token in PE x's
  output registers (`out_valid`); compare them with `dc.hex` by (i, d), never by cycle.

### 8.2 DC-SRAM map (`rtl/dc/dc_sram.sv`, D-001)

8 × `TS6N16ADFPCLLLVTA128X64M4FWSHOD` (1R1W), 1024 words of 64 bits. Word address
`{bank[2:0], row[6:0]}`.

| Banks | Half | Holds |
|---|---|---|
| 0–3 | 0 | the text of task slot 0: word w (0 .. 511) at bank w[8:7], row w[6:0] |
| 4–7 | 1 | the text of task slot 1, the same way |

- Text word w holds bases 32w .. 32w+31; base 32w+j is in bits 2j+1 : 2j, coded as in §4.2. The
  unused bases of the last word are left as they were.
- The **loader** (`dc_ctrl`) writes a word when its 32nd base arrives or the text ends: one write
  per 32 bases. The **runner** reads words (n−1)/32 down to 0, one ahead of the base it sends. A
  slot is loaded while the other runs, so the runner's reads and the loader's writes never meet in
  one macro.
- The pattern's four bitmasks (4 × 64 bits per slot) are registers in `dc_ctrl`, not SRAM words:
  the loader clears bit m−1−j of `PM[pattern[j]]` for every pattern base j.
- Not in the DC-SRAM: intermediate R (the level-m rule makes it unnecessary); M2's traceback data
  (TB-SRAMs, D-001).
- Timing (§7.2, M0 lessons): every macro input comes straight from a register (the bank enables
  are decoded in front of their registers), every macro's Q is registered with no logic in
  front, and the bank of the read is selected one cycle later. A read takes 3 core cycles, a
  write lands at the end of the next cycle.
- SPI reads of 0x000–0x0FF (§3.2) use the read port while the runner is idle; a tag that goes
  with each read keeps their data away from `dc_ctrl`. The hardware does not stop such a read
  while the loader writes, so it can meet a write in one macro if the host reads before
  `STATUS.idle` = 1. If both use the same row, the read returns X; the write still completes (TSMC
  model, `sram_2p_128x64.sv`), so the task's result is not affected.

### 8.3 Interfaces inside `genasm_core`

| From → to | Signals | Rule |
|---|---|---|
| `stream_rx` → `dc_ctrl` | `tok_valid`/`tok_ready`, `tok_kind` (`TOK_HDR`, `TOK_PAT`, `TOK_TXT`), `tok_base`, `tok_last`; with `TOK_HDR`: `hdr_tag`, `hdr_mode`, `hdr_k`, `hdr_m`, `hdr_n`, `hdr_bad` | per task: one `TOK_HDR`, then m `TOK_PAT` and n `TOK_TXT` with `tok_last` on the last of each, unless `hdr_bad` (no payload tokens). `dc_ctrl` takes a header only into a free slot |
| `dc_ctrl` → `dc_array` | `in_valid`, `in_first`, `in_last`, `in_mode`, `in_dmax`, `in_msb` (m−1), `in_pm` | from registers; one task in the array at a time |
| `dc_array` → `dc_ctrl` | `res_valid`, `res_found`, `res_ed` | one cycle per pass |
| `dc_ctrl` → `stream_tx` | `res_valid`/`res_ready`, `res_tag`, `res_status`, `res_ed` | one per header, in order |
| `dc_ctrl` ↔ `dc_sram` | write `we`, `waddr`, `wdata`; read `re`, `raddr` → `rvalid`, `rdata` 3 cycles later | §8.2 |
