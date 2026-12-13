# M1 results: filter chip `genasm_top`

**Status: draft, 2026-12-13. Not the sign-off.** This is E1-3 step 3
([docs/milestones/M1.md](../../docs/milestones/M1.md)) filled in from a trial run in a working
clone, to show where the chip stands and what the final run has to replace. The sign-off run comes
from a fresh clone at the final commit; until then there is no `genasm_top.gds.md5` and no tag `m1`.

## The run these numbers come from

| | |
|---|---|
| Commit | `2f0e47d` (`main`); RTL and SDC are those of tag `m1-rtl-v1` |
| Where | `ecs04`, user `sg9109`, working clone in the home directory, `THREADS=16`, 2026-12-13 |
| Commands | `make model-test`, `make regress` for `unit` and `chip`; `make syn pnr lec rc sta fill drc lvs power`, each with `MS=m1 DESIGN=genasm_top` |
| Not run | `make gls` as the repository has it: no `genasm_top` lines in `gls.list` and no vectors (M1.md L1-7). The gate-level results below come from a private copy of the script |

## Exit checklist

| # | Item | Result in this run | Owner |
|---|---|---|---|
| 1 | `make check-env`, all users | passes for sg9109 in bash; the others are open | All |
| 2 | `make model-test` | PASS | Lixuan |
| 3 | Spec v1.1 frozen; D-012, D-013, D-014 accepted | open: D-014 is proposed, §7.4 written | All |
| 4 | `regress SUITE=unit` | PASS, 12 of 12 | Lixuan |
| 5 | `regress SUITE=chip` | PASS, 11 of 11 | Lixuan |
| 6 | `syn` | PASS: 0 unresolved, 0 latches, +286 ps worst setup slack over 3 setup views | Haseeb |
| 7 | `pnr` | PASS: 0 Innovus DRC violations, 0 real connectivity problems, setup and hold met in all 7 P&R views | Haseeb |
| 8 | `lec` | PASS: rtl2syn 10,207 equivalent points (82 module pairs), syn2route 10,207; 0 non-equivalent, aborted or uncompared | Lixuan |
| 9 | `rc sta` | PASS in all 8 views (table below). Open: slews over the library limit, and a gate that misses most unconstrained endpoints (M1.md H1-4) | Haseeb |
| 10 | `fill drc` | PASS: 0 results in 2299 DRC checks, 0 in 48 antenna checks, none waived | Haseeb |
| 11 | `lvs` | PASS: CORRECT, ERC 0 results | Haseeb |
| 12 | `gls` | open. Privately: `m1_smoke` and `m1_pll` pass at both corners, 0 timing violations in operation | Lixuan |
| 13 | `power` | open: vectorless only (table below); needs the activity of L1-7 | Haseeb, Lixuan |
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

1. D-014 accepted at the sync, then the v1.1 freeze (E1-2).
2. Slews and the unconstrained-endpoint gate: Haseeb's decision (M1.md H1-4).
3. `make gls` for `genasm_top` and an activity file (L1-7), then `make power` with it (H1-3).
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

Haseeb (from the notes on PR #26, to be completed):
- The pads and their bumps set the die, not the logic: M1 already has a die of M2's size.
- An SRAM gets `VDD` only where an M9 stripe crosses its pins, so macro x positions follow the
  stripes. The M0 study had no power grid and ignored this; its arrangements cannot be used in M2
  as generated (D-014).
- Hold in bypass mode has 5 ps. After any RTL change, look there first.

Lixuan: to be added.
