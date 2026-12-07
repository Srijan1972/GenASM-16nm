# M0 results: pipe-cleaner chip `pc_top`

**Status: draft, not signed off.** This file is E-4 step 3 ([docs/milestones/M0.md](../../docs/milestones/M0.md)).
The numbers below come from Srijan's fresh-clone check run. The open items at the end must be
closed, the run repeated at the commit that gets the `m0` tag, and this file updated from that run.

## The run these numbers come from

| | |
|---|---|
| Commit | `3576b33` on `rtl/m0-closeout` = `main` (`dcd7555`) + comment/doc fixes and the `fp_study_top` flow entry; `pc_top` RTL and constraints unchanged from `main` |
| Where | `ecs04`, user `sg9109`, fresh clone in `/tmp/sg9109/m0check`, `THREADS=16`, 2026-12-05 |
| Commands | E-4 step 1: `make check-env` (bash and tcsh), `model-test`, `regress SUITE=unit`, `regress SUITE=chip`, then each `make signoff` stage (`syn pnr lec rc sta fill drc lvs`) and `make gls`, all with `MS=m0 DESIGN=pc_top` |

## Exit checklist

| # | Item | Result in this run | Owner |
|---|---|---|---|
| 1 | `make check-env`, bash/zsh and tcsh | PASS for sg9109 and lx2349 (2026-12-05) in both shells; ak13118 still to run it | All |
| 2 | `make model-test` | PASS | Lixuan |
| 3 | Dump format frozen | done (81cf047) | Lixuan |
| 4 | Spec v1.0, D-001…D-009 | done (27daa02, db0eb5a). D-011 (amends §6.1) is **proposed** and needs accepting | All |
| 5 | `regress SUITE=unit` | PASS, 6 of 6 | Lixuan |
| 6 | `regress SUITE=chip` | PASS, 5 of 5 | Lixuan |
| 7 | `syn`: no unmapped/unresolved, no latches, setup met | PASS (0 unresolved, 0 latches, +450 ps over 3 setup views) | Haseeb |
| 8 | `pnr`: 0 DRC/connectivity, timing met | Design PASS (every gate). The stage fails its log check when run under `/tmp`, and passes in a home directory: open item 1 | Haseeb |
| 9 | `lec`: RTL ≡ syn ≡ routed | PASS: rtl2syn 582 equivalent points, syn2route 582, 0 non-equivalent/aborted | Lixuan |
| 10 | `rc sta`: setup and hold met, no unconstrained endpoints | PASS (table below); 0 unexpected unconstrained endpoints (9 waived in `CFG(unconstrained_ok)`) | Haseeb |
| 11 | `fill drc`: 0 DRC, 0 antenna on the filled layout | PASS: 0 results in 2299 DRC checks, 0 in 48 antenna checks | Haseeb |
| 12 | `lvs` | PASS: CORRECT, ERC 0 results | Haseeb |
| 13 | `gls`: chip tests with SDF, ss max and ff min | **FAIL** in this run, see open item 2. With the fix described there, Lixuan's run passes 10 of 10; to be confirmed in the final run | Lixuan |
| 14 | Macro floorplan study (spec §7, D-010) | not started; the S-9 netlist now synthesizes (`make syn MS=m0 DESIGN=fp_study_top`) | Haseeb (+Srijan) |
| 15 | This file; GDS path and md5 | draft; md5 not yet recorded | All |

## Implementation

| | |
|---|---|
| Die / core | 1043.64 × 1042.56 µm / 644.04 × 646.27 µm, 1122 rows |
| I/O | 10 signal pads (all `PDCDG_H`, left and right sides), 2 `PVDD1CDGM` + 2 `PVDD2CDGM`, 4 corners, 730 pad fillers; 32 bumps (4 × 4 × 2), 13 AP routes |
| Macros | 1 × `TS1N16ADFPCLLLVTA128X64M4SWSHOD`, 1 × `N16ADFP_PLL` |
| Cell area (post-route) | 151,245 µm² in total: PLL ≈ 129,600, pads 10 × 1,650, SRAM 3,698, `pc_core` logic ≈ 1,390 |
| Std-cell placement density | 0.39 % (the die is set by the pads and bumps, not by the logic) |
| Instances | 2,651 logical; 127,917 with physical cells (104,313 fillers and decaps, 9,918 endcaps, 10,293 taps) |

### Timing, Tempus with Quantus SPEF (worst slack, ns)

| View | func | bypass |
|---|---|---|
| setup `ss0p72vm40c` | +0.131 | +0.433 |
| setup `ss0p72v125c` | +0.097 | +0.401 |
| hold `ff0p88v125c` | +0.014 | +0.012 |
| hold `ff0p88vm40c` | +0.010 | +0.010 |

func = core on the 1 GHz PLL clock, bypass = core on the 25 MHz reference. Post-route Innovus
agrees to within 2 ps.

### Gate-level simulation (`pc_top` tests enabled in `verif/regress/gls.list` for this run only)

| Test | `setup_ssm40` (max) | `hold_ff125` (min) |
|---|---|---|
| `pc_smoke` | PASS | PASS |
| `pc_sram` | PASS | PASS |
| `pc_fill_checksum` (PLL mode, at speed) | PASS | PASS |
| `pc_clock` | FAIL: 192 `$width` violations, one event | FAIL: 247 `$width` violations, one event |
| `pc_reset` | PASS | PASS |

`pc_clock` prints `TEST PASSED` at both corners; it fails only on the timing-check count. See open item 2.

### Runtimes (wall clock)

| Stage | Time | Stage | Time |
|---|---|---|---|
| `model-test` | 51 s | `rc` | 148 s |
| `regress unit` | 11 s | `sta` | 55 s |
| `regress chip` | 26 s | `fill` | 111 s |
| `syn` | 116 s | `drc` (DRC + antenna) | 388 s |
| `pnr` | 1,424 s | `lvs` | 18 s |
| `lec` | 34 s | `gls` (10 simulations) | 723 s |

Full `signoff` ≈ 38 min; with the checks and GLS ≈ 52 min.

## Open items before the `m0` tag

1. **`make pnr` fails its log scan.** The design passes every P&R gate, but Innovus prints
   `**ERROR: Failed to create timing graph backup dir <run dir>/innovus_temp_*/opt_timing_graph_* (error: Success)`
   three times, once per post-route hold-optimization pass, and then goes on (`Done save timing graph`).
   It happened on `ecs04` in two fresh clones under `/tmp` (local disk), and not at all when the
   same commit ran in `~/ASOC/Project/genasm-n16` (NFS home): `make pnr` PASS, 1,576 s, 0 such
   errors. So it depends on the run directory, not the design, and the slack, DRC and
   connectivity results above are unaffected. E-4 now clones into the home directory
   (`docs/milestones/M0.md`). The final run still has to pass `make pnr` as is; whether the flow
   should also tolerate `/tmp` (by waiving this message or pointing Innovus's temp directory
   elsewhere) is Haseeb's call.
2. **GLS of `pc_top` is not enabled, and `pc_clock` fails once it is.** Lixuan's L-9.
   - As committed, `verif/regress/gls.list` has the `pc_top` lines commented out, so `make gls
     MS=m0 DESIGN=pc_top` exits with "gls.list has no test for DESIGN=pc_top".
   - With them enabled, `pc_clock` has one runt pulse on `clk_core` per corner (42–50 ps high
     against a 50–58 ps minimum width), and every flop on the clock reports it.
     - `setup_ssm40`, 418.72 µs: `pll_pd` falls in func mode with `rst_n` = 1. Only the LFSR
       (synchronous reset) and `rdata_q` (no reset) report it, because the async-clear flops are
       still held by `rst_core_n` until lock.
     - `hold_ff125`, 3047.98 µs: the test powers the PLL down while the core runs ("PLL loses
       lock!" in the same ns). This is the core-only reset of spec §6.2: the runt arrives before
       the reset reaches the flops, and the whole core is reset right after.
   - Neither event is an RTL bug. The core is in reset, or reset immediately afterwards, and
     every flop the runt can reach is reset or reloaded before it is used. `gls_result.py` counts
     only the pad `rst_n` as "reset", so it calls both events "in operation". It needs to treat
     the PLL start/stop instants (and the time `rst_core_n` is low) the same way it treats
     reset; the alternative is to drop the PLL power-down at the end of `pc_clock` from the GLS run.
   - **Fix (Lixuan, 2026-12-06, on top of `3576b33`):** the `pc_top` lines in
     `verif/regress/gls.list` are enabled, and each line now carries a reset *expression*
     instead of a reset pin. For `pc_top` it is
     `rst_n & (pll_bypass | (pll_lock & ~pll_pd))`: 0 whenever the core is held in reset or is
     about to be, written with pads only so that it does not depend on a net name in the routed
     netlist. Run in `lx2349`'s clone (home directory, `ecs05`, own `syn pnr rc sta`: same
     slacks as the table above): `make gls MS=m0 DESIGN=pc_top` passes 10 of 10 with 0
     violations in operation. `pc_clock` reports 192 (`setup_ssm40`) and 247 (`hold_ff125`)
     violations inside the reset state, at 418.72 µs and 3047.98 µs, the two events above;
     the other eight runs report none at all. `make lec` passes in the same clone (rtl2syn
     582, syn2route 582). What is left is the final run at the tagged commit.
3. **Floorplan study (exit item 14):** H-9, D-010, spec §7, and the spec §2.1 power-pad counts.
   Haseeb.
4. **D-011** (hold exceptions on the crossings) accepted by all three at a sync.
5. **GDS:** after the final run, Haseeb records the path and md5 in `results/m0/pc_top.gds.md5`.
   Then Srijan tags `m0` on that commit and pushes the tag.

## Lessons for M1

Srijan:
- `set_clock_groups -asynchronous` turns the crossings into false paths, and a false path
  overrides `set_max_delay`. `-allow_paths` keeps the limits, but then hold has to be cut by
  hand on exactly the same paths (D-011). M1's async FIFOs need both: a `set_max_delay` on the
  gray pointers and the storage read, and the matching `set_false_path -hold`.
- Naming synchronizer first stages `*_sync_q1` paid off: the SDC, LEC and GLS all find them by
  that name. Keep the convention in M1.
- The PLL's output twitches when it leaves or enters power-down, and in func mode that reaches
  `clk_core`. M1 datapath state must be reset (synchronously, D-002) or reloaded before it is
  used after any lock, and GLS has to judge violations against the core reset, not only `rst_n`.
- SRAM contents are undefined after any reset (spec §6.2, found by `pc_reset`): an async-cleared
  input register can change `CEB` and the address within the macro's setup/hold window.
- Pad variants: `_H` on the left/right sides and `_V` on top/bottom. The flow checks it, so a
  pad move is the one-word RTL change plus the `CFG(io_pads)` line.

Haseeb: _(to add)_

Lixuan:
- The C code is the reference, not the paper. Comparing the instrumented model with upstream on
  random pairs found an upstream buffer overflow on short patterns, and reading the code found
  a traceback priority that differs from Algorithm 2 and a filter whose DC differs from the
  aligner's (`docs/spec/dump_format.md` §6). §6.2 has to be decided before the M1 DC RTL is
  written: it decides which program the dumps come from.
- Compare against the dump by (window, i, d), not by cycle. The M0 chip tests were written the
  same way, through the pads only, and ran unchanged on the routed netlist. Keep M1 testbenches
  off internal signals unless a unit test needs them.
- Inject faults before trusting a green regression: 26 single faults in the M0 RTL, 24 caught,
  the other two not visible at the pins. Do the same for the PE and the DC array.
- The TSMC models are not always what the wrapper comments say. A two-port SRAM read of the row
  being written returns X or the old data depending on event order (with `TSMC_CM_UNIT_DELAY`),
  so only the behavioral model can be required to return X. The PLL model has a 100 fs time
  precision, which changes what `%t` prints for the whole simulation: print times in ns.
- Judge gate-level timing violations against the reset state, and define that state at the
  pins. `verif/regress/gls.list` now gives each test a reset expression; for `pc_top` it is
  `rst_n & (pll_bypass | (pll_lock & ~pll_pd))`. Everything inside it is expected (asynchronous
  assert against the SRAM's `CEB` setup, the PLL's runt pulse when it starts or stops);
  everything outside it fails the run. M1 needs the same expression plus its stream reset.
- A tool error message can point away from the cause. Conformal's "Cannot find implementation
  information" was `LD_PRELOAD` from the IC251 module crashing its Python helper, and it passed
  in my account because I do not load that module. Each of us has to run the flow in our own
  account from a fresh clone, and stage scripts should check their inputs and print the tool
  path and version first.
- Genus writes a flat LEC dofile for a one-module design and a hierarchical one otherwise, and
  the two logs report results differently. `lec_result.py` reads both; check it again when M1
  adds modules, and never accept a PASS without the equivalent-point count next to it.
- `runs/` is per clone and per account, so nobody can check a netlist they did not build.
  Record the commit with every result, and keep the flow fast enough to rerun: the M0 signoff
  takes about 40 minutes, M1 will take longer.
