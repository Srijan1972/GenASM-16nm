# M1 results: filter chip `genasm_top`

**Status: signed off 2026-12-14.** This file is E1-3 step 3 ([docs/milestones/M1.md](../../docs/milestones/M1.md)).
The results below come from the final fresh-clone run at `d65b623`, except where a line names another
run. All 14 exit-checklist items pass. The final layout's path and md5 are in
[genasm_top.gds.md5](genasm_top.gds.md5). The `m1` tag goes on the merge commit that adds this version
of the file; nothing outside `results/m1/` changes between the run and the tag.

## The run these numbers come from

| | |
|---|---|
| Commit | `d65b623` (`main`, PR #35); RTL and SDC are those of tag `m1-rtl-v1`. `rtl/`, `flow/`, `verif/`, `model/` and `env/` have not changed since `f31b080` |
| Where | `ecs04`, user `sg9109`, fresh clone in `~/ASOC/Project/GenASM-16nm` (NFS home), `THREADS=16`, 2026-12-14, 14:29 to 18:28 |
| Commands | E1-3 step 1: `make check-env` (bash, zsh and tcsh), `make model-test`, `make regress SUITE=unit`, `make regress SUITE=chip`, then with `MS=m1 DESIGN=genasm_top`: `make signoff`, `make gls ACTIVITY=1`, and `make power` with that activity file. One pass from `syn`, no restart. Every command passed |
| Earlier runs | 2026-12-13 at `2f0e47d` in a working clone, before the slew repair of PR #30; 2026-12-14 at `8e19f57` (Srijan, `ecs04`) and `9da33cf` (Lixuan, `ecs05`), with the flow of this run. Those two have the same worst slacks as this run |

## Exit checklist

| # | Item | Result in this run | Owner |
|---|---|---|---|
| 1 | `make check-env`, all users | PASS for sg9109 in bash, zsh and tcsh in this run; lx2349 and ak13118 pass in bash and tcsh (ak13118 on 2026-12-14, `ecs03`) | All |
| 2 | `make model-test` | PASS, including the C-model checks of the M1 case sets | Lixuan |
| 3 | Spec v1.1 frozen; D-012, D-013, D-014 accepted | done on 2026-12-14 | All |
| 4 | `regress SUITE=unit` | PASS, 12 of 12 | Lixuan |
| 5 | `regress SUITE=chip` | PASS, 11 of 11 | Lixuan |
| 6 | `syn` | PASS: 0 unresolved, 0 latches, +286 ps worst setup slack over 3 setup views | Haseeb |
| 7 | `pnr` | PASS: 0 Innovus DRC violations, 0 real connectivity problems, setup and hold met in all 7 P&R views | Haseeb |
| 8 | `lec` | PASS: rtl2syn 10,207 equivalent points (82 module pairs), syn2route 10,207; 0 non-equivalent, aborted or uncompared | Lixuan |
| 9 | `rc sta` | PASS in all 8 views (table below); 0 pins over the library's slew, load or fanout limits; 683 unconstrained endpoint pins, all on the reviewed list `CFG(unconstrained_ok)` | Haseeb |
| 10 | `fill drc` | PASS: 0 results in 2299 DRC checks, 0 in 48 antenna checks, none waived | Haseeb |
| 11 | `lvs` | PASS: CORRECT, ERC 0 results | Haseeb |
| 12 | `gls` | PASS: 8 of 8, 0 timing violations in operation (table below), with `m1_pll` at 1 GHz in PLL mode | Lixuan |
| 13 | `power` | 34.87 mW at `func_typ_tt25` with the activity of this run's `make gls`, against the 312 mW budget (below) | Haseeb, Lixuan |
| 14 | This file; layout path and md5 | done: this file and [genasm_top.gds.md5](genasm_top.gds.md5) | All |

## Implementation

| | |
|---|---|
| Die / core | 1685.52 × 1684.224 µm / 1285.92 × 1287.936 µm, 2236 rows (spec §7.4) |
| I/O | 31 signal pads (10 `PDCDG_H`, 21 `PDCDG_V`), 2 `PVDD1CDGM` + 3 `PVDD2CDGM`, 4 corners, 1163 pad fillers; 98 bumps, 34 AP routes |
| Macros | 8 × `TS6N16ADFPCLLLVTA128X64M4FWSHOD`, 1 × `N16ADFP_PLL` |
| Instances | 49,115 logical; 702,429 with physical cells |
| Core density | 1.58 % standard cells, 12 % with the macros (Innovus, post-route, without fillers) |

Innovus reports 18 antenna violations by the LEF data, which its router cannot repair because the
library has no diode cell. The Calibre antenna deck decides, and it has 0 results (row 10).

Cell area after routing, per block:

| Block | Area (µm²) |
|---|---|
| DC array (64 PEs) | 17,059 |
| DC-SRAM (8 macros and their registers) | 47,567 |
| `dc_ctrl` | 2,365 |
| Streams: `stream_rx`, `stream_tx` with their FIFOs | 481, 288 |
| SPI slave | 432 |
| Clocks and resets (the PLL is ≈ 129,600) | 129,613 |
| Signal pads, 31 × 1,650 | 51,154 |
| Total | 249,841 |

### Timing, Tempus with Quantus SPEF (worst slack, ns)

| View | func | bypass |
|---|---|---|
| setup `ss0p72vm40c` | +0.074 | +0.581 |
| setup `ss0p72v125c` | +0.044 | +0.558 |
| hold `ff0p88v125c` | +0.014 | +0.008 |
| hold `ff0p88vm40c` | +0.011 | +0.007 |

func = core on the 1 GHz PLL clock, bypass = core on the 25 MHz reference. The critical path is in the
task loader: `stream_rx` state → token kind → `dc_ctrl` `tok_ready` → load enable of the 512 bitmask
flops. `pc_top` had +0.097 ns in M0.

### Gate-level simulation (SDF from Tempus)

| Test | Results checked | `setup_ssm40` (max) | `hold_ff125` (min) |
|---|---|---|---|
| `m1_smoke` | 32 | PASS | PASS |
| `m1_dc_regress`, short (4 pairs per error rate) | 244 | PASS | PASS |
| `m1_pll` (1 GHz, back to back) | 376 | PASS | PASS |
| `m1_reset` | 24 resets | PASS (19,749 timing-check violations, all inside the reset state) | PASS |

No run has a timing violation in operation. The violations of `m1_reset` are 19,743 `$width` and
6 `$setuphold` reports while the reset expression of `verif/regress/gls.list` is false: the short clock
pulse when the PLL stops, as in M0 (M1.md L1-7). In every run the 22 synchronizer first stages run
without timing checks, as intended.

### Power, Voltus, with gate-level activity (`func_typ_tt25`)

**34.87 mW** in total, against the 312 mW budget: internal 28.02, switching 6.20, leakage 0.65.

| Block | mW | Share |
|---|---|---|
| DC array | 25.30 | 72.6 % |
| `dc_ctrl` | 3.11 | 8.9 % |
| DC-SRAM | 2.56 | 7.3 % |
| Signal pads | 0.69 | 2.0 % |
| `stream_rx`, `stream_tx` | 0.43, 0.39 | 1.2 %, 1.1 % |
| SPI slave | 0.25 | 0.7 % |
| Outside these blocks, with the PLL's 0.01 | 2.14 | 6.1 % |

- The workload is the first pass of `m1_pll`: 188 tasks back to back at 1 GHz without stalls, 162.4 µs,
  recorded with the `setup_ssm40` delays. All 49,758 nets are annotated from the SAIF file.
- The PLL is not really in this number: its library model reports 0.01 mW.
- The stream limits the load on the array (next section), so this is the power at the chip's real
  throughput, not with the array always busy.
- Vectorless (input and sequential activity 0.2) the trial run of 2026-12-13 had 92.6 mW: DC array 43.1,
  DC-SRAM 36.7. This was not repeated on the final netlist.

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
| `model-test` | 78 s | `rc` | 214 s |
| `regress unit` | 45 s | `sta` | 69 s |
| `regress chip` | 111 s | `fill` | 302 s |
| `syn` | 833 s | `drc` (DRC + antenna) | 1,275 s |
| `pnr` | 5,340 s | `lvs` | 50 s |
| `lec` | 439 s | `gls` (8 simulations) | 5,502 s |
| | | `power` | 58 s |

Full `signoff` 8,522 s (2 h 22 min); the whole E1-3 sequence 3 h 59 min. The trial run of 2026-12-13 took
2 h 3 min for `signoff`. The route step of `pnr` took 1,245 s there and 2,261 s here: since PR #30 it
alternates hold fixing and slew repair, three rounds in this run.

### The M0 chip on the M1 flow

Both chips use the same flow scripts. `pc_top` was rerun from `syn` at `8e19f57`, whose `rtl/` and
`flow/` are those of this run: worst setup +235 ps, worst hold +8 ps, 0 slew, load or fanout violations,
0 DRC and 0 antenna results, LVS CORRECT (M1.md S1-8). `make gls` and `make power` were not run for it.
The M0 numbers of record stay those of [results/m0/summary.md](../m0/summary.md).

## Items closed before the `m1` tag

1. **D-014 and the spec v1.1 freeze** (E1-2): done on 2026-12-14, PR #31.
2. **Slews and the unconstrained-endpoint gate**: the trial run had 812 pins over the library's slew
   limit, and a gate that read 2 of 683 unconstrained endpoint pins. Closed by PR #30 (M1.md H1-4). This
   run has 0 such pins, and the gate reads all 683.
3. **`lec` and `gls` on the routed netlist of PR #30**: done in Lixuan's clone (M1.md L1-6, L1-7), and
   again in this run with the same counts.
4. **The fresh-clone run** and the power number of record: this file.
5. **Layout:** the final layout is the Calibre-filled `genasm_top.filled.oas.gz` in `sg9109`'s clone, and
   [genasm_top.gds.md5](genasm_top.gds.md5) records its path and md5
   (`md5sum -c results/m1/genasm_top.gds.md5`). It is not in git: it contains merged TSMC layout.

## Lessons for M2

Srijan:
- The critical path runs through a combinational handshake between two blocks (`tok_ready` depends
  on the token's own kind and enables 512 flops). It closed with +44 ps, and the last two buffers
  before the bitmask flops, with fanouts of 38 and 75, take 0.21 ns of it. Put a register stage on
  the token interface before M2 adds to the loader.
- A control bit that enables a whole PE (`c_act`: 63 loads and more) is the net P&R breaks first.
  Duplicate such flops in the RTL where M2 adds the TB write enables.
- Synthesis says little about the final slack: +286 ps became +44 ps. Judge M2's RTL on a placed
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
