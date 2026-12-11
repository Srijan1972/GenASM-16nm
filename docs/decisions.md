# Design decision log

One entry per decision that constrains more than one person's work. Append new entries; never
rewrite an accepted one. Supersede it with a new entry instead. Status: **proposed** →
**accepted** (by all three at a sync meeting) → **superseded by D-xxx**.

D-001…D-009 were accepted on 2026-11-28 (task E-2 in [milestones/M0.md](milestones/M0.md)).
From now on they change only through a new entry that supersedes them. The evidence for each is in the execution plan
([plan/GenASM_N16_Execution_Plan.pdf](plan/GenASM_N16_Execution_Plan.pdf)), sections 6 and 7.

---

### D-001  SRAM macro map
**Status:** accepted 2026-11-28  **Owner:** Srijan, Haseeb
- TB-SRAM: 3 × `TS1N16ADFPCLLLVTA128X64M4SWSHOD` per PE (M, I, D; 64 of 128 rows used), 192 total.
  The PDK has no SRAM compiler, and the 64-bit macro width means write bandwidth (192 bits per
  PE per cycle) sets the count.
- DC-SRAM: 8 × `TS6N16ADFPCLLLVTA128X64M4FWSHOD` (1R1W), 8 KB.
- Pipe-cleaner (M0): one TS1 128×64 instance, reached through `rtl/mem/sram_sp_128x64.sv`.
- Tie-offs, from TSMC's `Lab/Work/sub_block/01_rtl_to_netlist/scr/sram_replace.pl`:
  TS1 `RTSEL=2'b01 WTSEL=2'b01`; TS6 `RCT=2'b01 WCT=2'b01 KP=3'b011`; both `SLP=0 DSLP=0 SD=0`,
  `PUDELAY` unconnected.

### D-002  Reset style
**Status:** accepted 2026-11-28  **Owner:** Srijan
- The library has no asynchronous-**set** flip-flops (only DFCNQ/DFCNQN async clear). Genus
  fails with MAP-2 on an async reset to 1 (seen in a smoke test).
- Datapath registers (R, oldR, bitvectors that reset to all ones) use a **synchronous** reset.
- Control registers that reset to 0 may use async assert / sync deassert through `reset_sync`.

### D-003  Clocking
**Status:** accepted 2026-11-28  **Owner:** Srijan
- `clk_core`: from `N16ADFP_PLL`. FREF = FIN/(R+1), FVCO = FREF·2(F+1) (must be 1486.5–3027 MHz),
  FOUT = FVCO/((1+OD0)(1+OD1)(1+OD2)). With a 25 MHz pad reference: **R = 0, F = 39,
  OD = 3'b001 → FVCO = 2 GHz, FOUT = 1 GHz**. A CKMUX2 selects the pad clock instead (bypass) for
  bring-up and gate-level simulation, as in TSMC's `Lab/Design/top/rtl/CLK_GEN.v`.
- Unused PLL pins as in TSMC's `N16_ADFP.v`: `VOPT[2:0]=0 RCON_S[2:0]=0 N25POFF=0 N25PON=0 N50PON=0 F7=0 OD1=0 OD2=0 R[4:0]=0`.
- I/O runs on separate slow clocks: SPI `sclk` (≤ 25 MHz), and in M1 a stream clock (~100 MHz).
  The pads are ~100 MHz class (0.6–2.3 ns output delay at SS).
- Crossings use `rtl/common` synchronizers and async FIFOs only, and the SDC declares the clock
  groups asynchronous.

### D-004  Signoff corners
**Status:** accepted 2026-11-28  **Owner:** Haseeb
| View | Library corner (`env/pdk.tcl` name) | RC | Use |
|---|---|---|---|
| `setup_ssm40` | `ss0p72vm40c` | cworst | setup (TSMC Lab's setup view) |
| `setup_ss125` | `ss0p72v125c` | cworst | setup |
| `hold_ff125`  | `ff0p88v125c` | cbest  | hold (TSMC Lab's hold view) |
| `hold_ffm40`  | `ff0p88vm40c` | cbest  | hold |
| `typ_tt25`    | `tt0p8v25c`   | cworst | power reporting only (no typical RC file exists) |

### D-005  Tool per stage
**Status:** accepted 2026-11-28  **Owner:** All
Xcelium (sim, GLS) · Genus (synthesis) · Innovus **Stylus** (P&R) · Conformal (LEC) · Quantus
(extraction) · Tempus (STA) · Voltus (power) · Calibre (fill, DRC, antenna, LVS). DC, PrimeTime,
VCS and Pegasus are installed and stay reference/fallback only, so scripts don't fork.

### D-006  SRAM models in simulation
**Status:** accepted 2026-11-28  **Owner:** Srijan, Lixuan
The wrappers instantiate the real TSMC macro in RTL simulation and in synthesis, so there is one
code path. RTL sim compiles `N16ADFP_SRAM_100a.v` with `+define+TSMC_CM_UNIT_DELAY+TSMC_CM_NO_WARNING`.
A behavioral model selected by `` `define GENASM_SRAM_BEHAV `` exists only for speed and must
match the TSMC model in `verif/unit/sram_wrap` (task L-6).

### D-007  Upstream GenASM code
**Status:** accepted 2026-11-28  **Owner:** Lixuan
`model/genasm` is a git submodule of `github.com/CMU-SAFARI/GenASM`, pinned at `ec48f8d`
(identical to the copy we started from). Never edit it. All instrumentation lives in
`model/genasm_dump/`.

### D-008  SPI protocol (pipe-cleaner and M1 configuration)
**Status:** accepted 2026-11-28  **Owner:** Srijan
Start from our ECE 9433 Lab 2 subordinate: SPI mode 0, MSB first, 44-bit message
`{op[1:0], addr[9:0], data[31:0]}`, `op = 2'b10` read and `2'b11` write. The CDC to `clk_core`
changes the read timing: read data comes back in the **next** transaction. Srijan documents the
exact protocol in `docs/spec/spec.md` §3.

### D-009  Hand-offs between members
**Status:** accepted 2026-11-28  **Owner:** Srijan (S-1)
Tool outputs (netlists, DEF, SPEF, SDF, GDS/OASIS) stay in the `runs/` of the clone that
produced them; they are never copied between users and never committed to git. A
hand-off is a pushed commit (or tag) whose hash the producer posts in the team chat; the receiver
checks it out and reruns the stages they need in their own clone. For a milestone GDS, its path
on the server and its md5 are recorded in `results/<ms>/`.
**Why:** so that no one's work depends on files in another member's account on the server.

### D-010  Macro floorplan for M1/M2
**Status:** accepted 2026-12-10 (proposed 2026-12-10)  **Owner:** Haseeb
- The TB macros are placed as an 8 × 8 grid of PE tiles, the three macros of a tile side by side,
  with the tiles numbered around a closed loop (arrangement a_ring of spec §7.3). Macros stand in
  columns that face each other in pairs across a 19.98 µm pin channel and sit back to back
  otherwise; macro rows are 14.4 µm apart. The PLL and the DC macros are in a column on the left.
- Core 1305.45 × 1274.112 µm (1.663 mm²). With the M0 pad-ring margins the die is about
  1.71 × 1.67 mm. The die size is fixed when the M1 pad and bump count is (spec §2.2: TBD,
  Srijan, M1 day 2).
- RTL: PE i sits in tile i, so the PE order around the array is the loop order. The macro
  placement rules of spec §7.2 apply to M1 and M2.
- The spine arrangement (b) and the serpentine tile order (a, c) are rejected. The same grid with
  14.94 µm channels (c_ring, core 1.500 mm²) is the fallback if area has to come down.

**Why:** measured with `make fpstudy` on the S-9 placeholder netlist (192 TB macros, 8 DC
macros, PLL, PE chain closed into a ring; 31,554 µm² of logic), placement and early global route
only, Innovus 25.1, 2026-12-07, reports in `results/m0/floorplan_study/`:

| | Core area | Tile links, longest / wrap (µm) | Early-route wire length | Overflow H / V | Worst setup slack without the core reset net (ss −40 °C / ss 125 °C) |
|---|---|---|---|---|---|
| a | 1.663 mm² | 158 / 1109 | 2.02 m | 0.00 % / 0.00 % | +0.290 / +0.216 ns |
| a_ring | 1.663 mm² | 158 / 158 | 1.86 m | 0.00 % / 0.00 % | +0.423 / +0.394 ns |
| b | 1.652 mm² | 502 / 502 | 4.28 m | 0.00 % / 0.02 % | +0.326 / +0.265 ns |
| c | 1.500 mm² | 149 / 1040 | 1.88 m | 0.00 % / 0.00 % | +0.400 / +0.366 ns |
| c_ring | 1.500 mm² | 149 / 149 | 1.72 m | 0.00 % / 0.00 % | +0.471 / +0.456 ns |

- b needs more than twice the wire of the grids for the same netlist, with no useful area gain
  (0.7 % under a, 10 % over c).
  Stacking the three macros of a tile makes the two links between the tile rows 502 µm long.
- The loop order removes the one long link of the serpentine (PE 63 back to PE 0, more than
  1 mm across the array) at no cost in area, and gives less wire and more slack in both grids.
- c_ring is slightly better than a_ring on every measured number and 0.16 mm² smaller, but it
  has no cell area between macro rows and 10.8 µm of placeable channel instead of 15.84. The
  study cannot show that this is enough: logic, boundary cells and taps together fill 11 to 14 %
  of the area outside macros and halos (the placeholder logic alone 5 to 7 %), so no arrangement
  shows congestion, and the size of the real PE,
  read-mux and traceback logic is not known yet. a_ring keeps the wider channels until it is.
  Rerun `make fpstudy` on the real netlist before narrowing to c_ring.
- The slack figures are for a placed netlist with an ideal clock and no buffering, without the
  core reset net. They compare arrangements and say nothing about timing closure. No power grid
  was built in the study.

### D-011  No hold checks on clock-domain crossings
**Status:** accepted 2026-12-07 (proposed 2026-12-05)  **Owner:** Srijan, Haseeb
- Every crossing that has a `set_max_delay -ignore_clock_latency` in the SDC also gets
  `set_false_path -hold` on the same from/to (`flow/syn/constraints/pc_top.sdc`, section 4):
  synchronizer first stages (`*_sync_q1_reg*`), SPI `hold_*` → `cap_*`, and `resp_hold` →
  `spi_miso`. M1 adds the async-FIFO storage read the same way.
- Nothing else between the asynchronous clocks gets a hold exception, so an unintended crossing
  still fails setup or hold.
- Amends spec v1.0 §6.1 (the SDC paragraph); `pc-v1` RTL is unchanged.
**Why:** `set_clock_groups -asynchronous -allow_paths` (needed so that the `set_max_delay`
limits apply, spec §6.1) leaves the crossings timed for hold against the nearest edge of the
other clock. That relation does not exist between asynchronous clocks, and hold fixing would pad
the crossings with delay cells for nothing. Added by Haseeb during `pc_top` signoff (70f1a64).

### D-012  M1 DC variant and input limits
**Status:** accepted 2026-12-11 (proposed 2026-12-10)  **Owner:** Srijan
- The M1 chip computes GenASM-DC for one-word patterns: **m ≤ 64** (`PAT_MAX`), **n ≤ 16384**
  (`TEXT_MAX`), any k from 0 to 255. Each task chooses the start value of R in its header
  (spec §4.2, FLAGS bit 0); the two modes differ by one 2:1 multiplexer per PE:
  - **FILTER** (0): `R[d]` starts at all ones << d, as upstream `genasm_filter.c`. Reference:
    `genasm_filter_dump`. This is the M1 filter: option (b) of M1.md S1-1.
  - **WINDOW** (1): `R[d]` starts at all ones, the aligner's DC. With n ≤ W = 64 the result is
    `genasm_dump`'s window 0 (`HIT 0` / `MISS 0`): option (a). M2's windows use this mode.
- Result: the smallest d ≤ k whose final `R[d]` has a 0 at bit m−1 (`RESULT ed` of the filter,
  `HIT 0 ed` of the aligner), or no match. Bit for bit, for every k: the filter does not cap k,
  and the aligner's min(k, W) gives the same answer because m ≤ 64 = W.
- **Level-m rule.** After any text base, `R[d]` has 0s in bits 0 .. d−1 (the I term shifts a 0
  into every level). So `R[m]` always has a 0 at bit m−1, and a task with k ≥ m always hits at
  some d ≤ m. The chip computes levels 0 .. min(k, m−1) only, at most 64 = `NUM_PE`, and reports
  ed = m when none of them hits and k ≥ m. The cyclic array therefore never wraps, in M1 or for
  M2's windows: no intermediate R goes through the DC-SRAM. `dc_array` keeps ports for more
  passes so that a smaller `NUM_PE` can be verified (M1.md S1-4) and tried in P&R; `dc_ctrl`
  reports `LIMIT` (spec §4.3) in such a build when a task needs more levels than it has.
- **No reset on R and oldR.** The first token of every pass makes each PE load its level's start
  value, so R, oldR, the bitmasks and the text words are written before they are used, also
  after a core-only reset (spec §6.2, §8.1). They need neither the synchronous reset of M1.md
  S1-3 nor its 8,192-flop reset net; D-002 still holds for everything that has a reset.
- **Text buffer.** DC processes the text from its last base, so the whole text is stored before
  DC starts. Two task slots, each with one DC-SRAM half (4 TS6 macros, 512 words of 32 bases =
  16384 bases): one task loads while the other runs (spec §8.2).
- Only text bases 0 .. m−1+min(k, m−1), at most 127 of them, can change the result (going one
  base further back costs a pattern bit or a level). The chip still runs over the whole text as
  the C model does, so the array reproduces the dumps' R for every (i, d) and the text-buffer
  path that M2 needs is used. The rest of the text is invisible in the results, so a chip-level
  test reads it back over SPI (spec §3.2, 0x000–0x0FF) to check the DC-SRAM banks.
- Option (c), multi-word patterns (the plan's 100 bp and 250 bp filter sets), is not in M1:
  multi-cycle PEs, a multi-word `dump2hex.py` and their tests do not fit the 10 days. Those sets
  run on M2's windowed aligner.
- Consequences. Lixuan's vectors (L1-1): `genasm_filter_dump` cases with m ≤ 64 (FILTER), and
  `genasm_dump` cases with n, m ≤ 64 compared on window 0 (WINDOW); `dump2hex.py` is unchanged.
  `dump_format.md` §6 item 2 is answered. For M2: a window whose edit distance is m_w = 64 hits
  at level 64, which a 64-PE array does not compute in one pass; the traceback from it needs a
  decision in M2 (one extra pass, or a special case).
- Supersedes the "proposed" `TEXT_MAX` = `PAT_MAX` = 65535 of spec v1.0 §1 (16-bit header
  fields stay, spec §4.2).
**Why:** (a) alone limits the chip to 64-base texts and is not a filter; (b) is the plan's M1
function, and with the WINDOW start value the same datapath is (a) and M2's DC; (c) covers the
plan's filter sets but costs more RTL and verification than M1 has. The level-m rule removes
the wrap and the K_MAX + 1 = 65th level from M1. Checked on 2026-12-10 against the C model:
every R and oldR of 99 dumps (FILTER and WINDOW, m = 1 to 64, k = 0 to 200) with `NUM_PE` = 64,
32, 16 and 8, and 119 tasks through the pads of `genasm_top` (dev testbenches, not yet L1-x).

### D-013  M1 chip interface: pads, registers, streams, DC-SRAM map
**Status:** accepted 2026-12-11 (proposed 2026-12-10)  **Owner:** Srijan
- **Pads (spec §2.2):** 31 signal pads: the 10 of M0, a stream clock `stream_clk` for both
  streams (from the host, ≤ 100 MHz), an 8-bit input stream (`si_data[7:0]`, `si_valid`,
  `si_ready`) and an 8-bit output stream (`so_data[7:0]`, `so_valid`, `so_ready`), valid/ready
  on both. Proposed sides: clock, reset and PLL pads left (next to the PLL, D-010), SPI right,
  input stream bottom, output stream top; Haseeb fixes them in D-014 (one bit per pad in
  `genasm_top.sv`).
- **Input width 8, not 16.** 8 bits at 100 MHz carry 400 Mbases/s, 2.5× less than the array
  (one base per cycle at 1 GHz) and about GenASM's per-accelerator rate (plan §7.3). 16 bits
  would add 8 pads (39) and a wider parser, while a host can already cut the text to the at most
  127 bases that decide the result (D-012, spec §4.2). Revisit in M3 with the measured
  utilization (`DC_CYCLES`, spec §3.2).
- **Registers (spec §3.2):** `ID` = "GEN1"; `SCRATCH`, `STATUS` and `CTRL` stay at their M0
  addresses; k and the mode are per task in the stream header, not registers; `CTRL.hold` stops
  new tasks; counters `TASKS_IN`, `TASKS_OUT`, `SYNC_DROPS`, `REJECTS`; `LAST_RESULT`;
  `LAST_CYCLES` (core cycles of the last DC run) and `DC_CYCLES` for the throughput numbers;
  0x000–0x0FF read one DC-SRAM bank (bring-up and tests, D-012).
- **Stream format (spec §4):** 8-byte task header (MAGIC 8'hA5, TAG, FLAGS, K, 16-bit M and N),
  then the pattern and the text, 4 bases per byte, first base in bits 1:0. A byte that is not
  MAGIC where a header must start is dropped and counted. A header with bad lengths or flags is
  rejected: its payload is skipped and its result says so, so results stay one per header and in
  order. Result record: 4 bytes, MAGIC 8'h5A, TAG, STATUS, ED.
- **DC-SRAM map (spec §8.2):** two halves of 4 banks; slot s keeps its text in half s.
- **Stream-domain reset (spec §6.2):** `reset_sync` on `stream_clk` of the core's reset request
  `rst_n & (pll_lock | pll_bypass)`, so both sides of each async FIFO reset together, also when
  the PLL loses lock; the gate-level reset expression stays that of `pc_top`.
**Why:** the plan's pad budget (§7.3) and the facts of D-012. Every field has a check in the
host's path (MAGIC, TAG, reject record), so a host error costs one task, not the stream.
