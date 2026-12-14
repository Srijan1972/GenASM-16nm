# M1 results: filter chip `genasm_top`

**Status: draft, 2026-12-13. Not the sign-off.** This is E1-3 step 3
([docs/milestones/M1.md](../../docs/milestones/M1.md)) filled in from a trial run in a working
clone, to show where the chip stands and what the final run has to replace. The sign-off run comes
from a fresh clone at the final commit; until then there is no `genasm_top.gds.md5` and no tag `m1`.
The routed netlist has changed since this run: PR #30 (2026-12-14) repairs the slews and limits the
load on the PLL output. Its results are in M1.md section 1 (setup +44 ps, hold +7 ps); the
implementation, timing and power numbers below are still those of the run in the next table.

## The run these numbers come from

| | |
|---|---|
| Commit | `2f0e47d` (`main`); RTL and SDC are those of tag `m1-rtl-v1` |
| Where | `ecs04`, user `sg9109`, working clone in the home directory, `THREADS=16`, 2026-12-13 |
| Commands | `make model-test`, `make regress` for `unit` and `chip`; `make syn pnr lec rc sta fill drc lvs power`, each with `MS=m1 DESIGN=genasm_top` |
| Not run | `make gls` in this clone: it had no `genasm_top` lines in `gls.list` and no vectors then. Rows 12 and 13 below are from Lixuan's clone (`ecs05`, user `lx2349`), rebuilt at `9da33cf` (the slew fix, new routed netlist) on 2026-12-14 |

## Exit checklist

| # | Item | Result in this run | Owner |
|---|---|---|---|
| 1 | `make check-env`, all users | passes for all three in bash and tcsh (ak13118 on 2026-12-14) | All |
| 2 | `make model-test` | PASS | Lixuan |
| 3 | Spec v1.1 frozen; D-012, D-013, D-014 accepted | done on 2026-12-14 | All |
| 4 | `regress SUITE=unit` | PASS, 12 of 12 | Lixuan |
| 5 | `regress SUITE=chip` | PASS, 11 of 11 | Lixuan |
| 6 | `syn` | PASS: 0 unresolved, 0 latches, +286 ps worst setup slack over 3 setup views | Haseeb |
| 7 | `pnr` | PASS: 0 Innovus DRC violations, 0 real connectivity problems, setup and hold met in all 7 P&R views | Haseeb |
| 8 | `lec` | PASS: rtl2syn 10,207 equivalent points (82 module pairs), syn2route 10,207; 0 non-equivalent, aborted or uncompared. The same in Lixuan's clone at `9da33cf` | Lixuan |
| 9 | `rc sta` | PASS in all 8 views (table below). This run had 812 pins over the library's slew limit and a gate that missed most unconstrained endpoints; both are closed by PR #30 (M1.md H1-4) | Haseeb |
| 10 | `fill drc` | PASS: 0 results in 2299 DRC checks, 0 in 48 antenna checks, none waived | Haseeb |
| 11 | `lvs` | PASS: CORRECT, ERC 0 results | Haseeb |
| 12 | `gls` | PASS in Lixuan's clone: `m1_smoke`, a short `m1_dc_regress` (244 results), `m1_pll` (1 GHz, 376 results) and `m1_reset` (24 resets) at `setup_ssm40` and `hold_ff125`; 0 timing violations in operation; 8 runs in 1 h 23 min, on the routed netlist of PR #30 with the tests of `f31b080` | Lixuan |
| 13 | `power` | open: the final run makes the number of record. With the activity of `make gls ACTIVITY=1`: 34.9 mW in Lixuan's clone at `9da33cf` (below) | Haseeb, Lixuan |
| 14 | This file; layout path and md5 | draft; no md5 | All |

## Implementation

| | |
|---|---|
| Die / core | 1685.52 × 1684.224 µm / 1285.92 × 1287.936 µm, 2236 rows (spec §7.4) |
| I/O | 31 signal pads (10 `PDCDG_H`, 21 `PDCDG_V`), 2 `PVDD1CDGM` + 3 `PVDD2CDGM`, 4 corners, 1163 pad fillers; 98 bumps, 34 AP routes |
| Macros | 8 × `TS6N16ADFPCLLLVTA128X64M4FWSHOD`, 1 × `N16ADFP_PLL` |
| Instances | 48,888 logical; 702,270 with physical cells |
| Core density | 1.57 % standard cells, 12 % with the macros (Innovus, post-route, without fillers) |

Cell area after routing, per block:

| Block | Area (µm²) |
|---|---|
| DC array (64 PEs) | 17,029 |
| DC-SRAM (8 macros and their registers) | 47,550 |
| `dc_ctrl` | 2,361 |
| Streams: `stream_rx`, `stream_tx` with their FIFOs | 481, 288 |
| SPI slave | 432 |
| Clocks and resets (the PLL is ≈ 129,600) | 129,613 |
| Signal pads, 31 × 1,650 | 51,154 |
| Total | 249,790 |

### Timing, Tempus with Quantus SPEF (worst slack, ns)

| View | func | bypass |
|---|---|---|
| setup `ss0p72vm40c` | +0.075 | +0.558 |
| setup `ss0p72v125c` | +0.045 | +0.542 |
| hold `ff0p88v125c` | +0.014 | +0.008 |
| hold `ff0p88vm40c` | +0.011 | +0.005 |

The critical path is in the task loader: `stream_rx` state → token kind → `dc_ctrl` `tok_ready` →
load enable of the 512 bitmask flops. `pc_top` had +0.097 ns.

### Power, Voltus, vectorless (`func_typ_tt25`, input and sequential activity 0.2)

92.6 mW in total, against the 312 mW budget: DC array 43.1, DC-SRAM 36.7, `dc_ctrl` 5.2, pads 2.8,
`stream_rx` 0.7, `stream_tx` 0.6, SPI 0.5, and 3.0 outside these blocks. The PLL's library model
reports 0.01 mW, so the PLL is not really in this number.

### Cycles and throughput (1 GHz core, 100 MHz stream)

A DC run takes n + 70 core cycles (`LAST_CYCLES`, all 32 tasks of `m1_smoke`). Loading takes
8 + ⌈m/4⌉ + ⌈n/4⌉ stream cycles of 10 ns, and overlaps the previous task's run:

| Task | Load | DC run | Limit |
|---|---|---|---|
| m = 64, n = 100 | 490 ns | 170 ns | stream: 2.0 M tasks/s |
| m = 64, n = 127 (the bases that decide the result, D-012) | 560 ns | 197 ns | stream: 1.8 M tasks/s |
| `m1_dc_regress`, 845 tasks back to back | 408 ns on average | – | measured: 440 ns per task |

With gate-level activity (Lixuan's clone, `make gls ACTIVITY=1`, then `make power` with
`POWER_ACTIVITY` and `POWER_SCOPE=tb/h/dut`), on the netlist of `9da33cf`: 34.87 mW, with 49,758
of 49,758 nets annotated from the SAIF (34.86 mW on the netlist before the slew fix). DC array 25.30, `dc_ctrl` 3.11, DC-SRAM 2.56, pads 0.69, `stream_rx` 0.43, `stream_tx`
0.39, SPI 0.25. The workload is the first pass of `m1_pll`: 188 tasks back to back at 1 GHz
without stalls, 162.4 us, recorded with the `setup_ssm40` delays.

In that regression the array works about a third of the time (163 ns per task on average): the
8-bit stream is the limit, as D-013 accepted.

### Runtimes (wall clock)

| Stage | Time | Stage | Time |
|---|---|---|---|
| `model-test` | 78 s | `lec` | 441 s |
| `regress unit` | 45 s | `fill` | 292 s |
| `regress chip` | 112 s | `drc` (DRC + antenna) | 1,246 s |
| `syn` | 790 s | `lvs` | 49 s |
| `pnr` | 4,269 s | `power` | 52 s |
| `rc` | 218 s | gate level, 4 runs (private) | 1,480 s |
| `sta` | 70 s | | |

The stages of `make signoff` add up to 2 h 3 min.

### The M0 chip on the M1 flow

PR #26 changed the flow scripts that both chips use, and `pc_top` was not rerun with it. `make signoff
MS=m0 DESIGN=pc_top` on the same commit and day passes every stage: the worst slack in each of the
8 timing views is the one in [results/m0/summary.md](../m0/summary.md), DRC and antenna have 0
results and LVS is CORRECT. `make gls` and `make power` were not run for it.

## Open before the `m1` tag

1. Done on 2026-12-14: D-014 and the v1.1 freeze (E1-2).
2. Done on 2026-12-14: the slews and the unconstrained-endpoint gate (PR #30, M1.md H1-4).
3. Done on 2026-12-14: `make lec` and `make gls` again on the routed netlist of PR #30 (`9da33cf`); both
   pass (M1.md L1-6, L1-7). Open: `make power` for the number of record, with the activity of the
   final run's own `make gls`.
4. The fresh-clone run at the final commit. Its numbers replace the ones above.

## Lessons for M2

Srijan:
- The critical path runs through a combinational handshake between two blocks (`tok_ready` depends
  on the token's own kind and enables 512 flops). It closed with +45 ps, and the last two buffers
  before the bitmask flops, with fanouts of 38 and 75, take 0.21 ns of it. Put a register stage on
  the token interface before M2 adds to the loader.
- A control bit that enables a whole PE (`c_act`: 63 loads and more) is the net P&R breaks first.
  Duplicate such flops in the RTL where M2 adds the TB write enables.
- Synthesis says little about the final slack: +286 ps became +45 ps. Judge M2's RTL on a placed
  netlist.
- The registers without a reset (D-012) work at gate level: no X reached a result in `m1_smoke`
  or `m1_pll`, in bypass or PLL mode.

Haseeb:
- The pads and their bumps set the die, not the logic: M1 already has a die of M2's size.
- An SRAM gets `VDD` only where an M9 stripe crosses its pins, so macro x positions follow the
  stripes. The M0 study had no power grid and ignored this; its arrangements cannot be used in M2
  as generated (D-014). The cells in the channel between two facing macros need stripes of their
  own as well: a channel narrower than the 14.4 µm stripe pitch can end up with none (M1.md H1-1).
- Hold in bypass mode has 7 ps. After any RTL change, look there first.
- Gate on every limit we sign off on. Three things passed every gate until someone read a report:
  812 pins over the slew limit, an endpoint check that read 2 of 683 pins, and the PLL output of
  `pc_top` at its load limit since M0. All three are gates now (`docs/flow_notes.md` section 4).
- Innovus and Tempus do not read the same slew: up to 19 % apart on a PE enable with 68 loads
  (NLDM in P&R, CCS and the Quantus SPEF in `sta`). The route step repairs to 78 % of the limit
  to cover it. For M2, time P&R with the CCS libraries and measure the gap again; the margin
  costs area and hold work.
- Hold fixing and slew repair undo each other on an enable with many loads: one makes the buffer
  small, the other large. The flow now locks cell sizes during the late hold passes. Duplicating
  such flops in the RTL (Srijan's second point) removes the cause.
- A tool builds to a limit from its estimate before routing, so a limit met exactly is a
  violation after routing. Give each one a margin from a measured number.
- A run restarted with `FROM=` is not the run from `syn` in one go: my restarted `genasm_top` had
  another clock tree and +65 ps of setup slack where the run in one go has +44 ps, and I first
  put the difference down to a flow change that had nothing to do with it. Use `FROM=` to work on
  a step, and take every number of record, and every comparison between two flow versions, from
  runs in one go. For M2, find out what a restored database loses and make the restart equal.
- When the flow reads a tool's report, check its count against the report's own summary. That
  check would have caught the endpoint gate on the first `pc_top` run.

Lixuan:
- A test's `prep.sh` is part of the test: every runner has to call it. `make gls` did not, because
  the `pc_*` tests had none, and every `m1_*` test failed there for lack of vectors. A new runner
  in M2 should go through the same entry point as `verif/run_sim.sh`.
- Size the gate-level subset by simulated time. 8 runs took 1 h 21 min, and `m1_reset` alone took
  16 to 20 minutes per corner, because it spends milliseconds in bypass mode. The M2 netlist is
  larger: keep bypass-mode traffic short at gate level and put the volume in PLL mode.
- `make lec COMPARE=rtl2syn` needs only the synthesized netlist, so it can run while P&R does. The
  routed comparison takes under a minute.
- The activity window is a flag in the testbench (`tb.gls_activity`), so the workload is named in
  the test, not in the flow. With it the power is 34.9 mW, against 92.6 mW vectorless: use the
  recorded activity for M2's budget, and record the traceback there too.
- Stopping the PLL in reset leaves one short clock pulse (19,729 `$width` reports in `m1_reset`
  at the slow corner, none in operation). The reset expression in `gls.list` separates them, as
  in M0. Any M2 block that must keep state across a PLL stop would need more than that.
- For WINDOW tasks the reference is the model's window, not an edit-distance oracle: they differ
  when the text ends before the pattern (dump_format §6 item 9). M2's traceback vectors have to
  come from the same model run as the DC vectors.
- No functional RTL bug was found in M1; 31 injected faults were all caught. The (w, i, d)
  scoreboard needs no change for M2's window loop.
