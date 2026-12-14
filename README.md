# GenASM-N16

Reimplementation of the GenASM approximate-string-matching accelerator (Senol Cali et al.,
MICRO 2020) in TSMC 16 nm (N16 ADFP), written from the paper: a 64-PE GenASM-DC systolic
array, a GenASM-TB traceback engine that emits CIGAR strings, banked SRAM, an SPI slave and
8-bit streams inside an I/O ring. Every milestone ends in a DRC/LVS/STA-clean GDS.

Team: Srijan Gupta (RTL lead) · Abdulhaseeb Khan (physical design lead) · Lixuan Xu (verification lead)

> **M1, the pre-alignment filter chip `genasm_top`, is signed off** (2026-12-14, tag `m1`):
> **[results/m1/summary.md](results/m1/summary.md)**. Next is M2, the aligner; it has no task list yet.
> Overall plan: [docs/plan/GenASM_N16_Execution_Plan.pdf](docs/plan/GenASM_N16_Execution_Plan.pdf).

| Milestone | Chip | Top, flow design | State |
|---|---|---|---|
| M0 | pipe-cleaner: SPI, registers, one SRAM, PLL, pad ring | `pc_top`, `MS=m0 DESIGN=pc_top` | signed off 2026-12-10, tag `m0` ([results](results/m0/summary.md)) |
| M1 | filter: edit distance of (text, pattern, k) tasks, 64-PE GenASM-DC array | `genasm_top`, `MS=m1 DESIGN=genasm_top` | signed off 2026-12-14, tag `m1` ([results](results/m1/summary.md)); RTL and SDC tagged `m1-rtl-v1` |
| M2 | aligner: adds the TB-SRAMs and the traceback (CIGAR) | – | not started |
| M3 | final sign-off and evaluation against GACT, Edlib and Minimap2 | – | not started |

The M1 chip takes tasks over an 8-bit input stream and returns one 4-byte result per task over
an 8-bit output stream; SPI reads the status and the counters. A task is a pattern of up to 64
bases, a text of up to 16384 bases and an error threshold k of up to 255. The details are in the
[spec](docs/spec/spec.md): pads §2.2, registers §3.2, stream format §4, clocks and resets §6,
floorplan §7, datapath §8.

**This repository is private.** The PDK is TSMC-confidential teaching material. Never commit
files from `/ip/tsmc` (libraries, LEFs, GDS, decks, documents); reference them through
`env/pdk.tcl`. `.gitignore` blocks the common extensions, but it is not a substitute for care.

## Quick start (ecs04.poly.edu)

```sh
git clone --recurse-submodules https://github.com/Srijan1972/GenASM-16nm.git genasm-n16
cd genasm-n16
source env/setup.sh          # bash/zsh (VS Code terminals); tcsh: source env/setup.csh
make check-env               # tools, licenses, submodule, all 66 PDK paths -> must say PASS
make model                   # builds the GenASM C reference into runs/model/bin/
make help                    # every target
```

If you cloned without `--recurse-submodules`, run `git submodule update --init` once.

Then, for the M1 chip:

```sh
make model-test                                  # C-model self-checks, about 1 min
make regress SUITE=unit                          # 12 RTL unit tests, under 1 min
make regress SUITE=chip                          # 11 chip tests through the pads, about 2 min
make signoff MS=m1 DESIGN=genasm_top             # synthesis to LVS, about 2 hours: run it inside tmux
```

Keep clones in your home directory, not under `/tmp`: Innovus fails there (`docs/flow_notes.md` §2).

## Make targets

| Target | What it does | Script (owner) |
|---|---|---|
| `make check-env` | Verify tools, license variables, submodule, PDK files | `env/check_env.sh` |
| `make model` / `make model-test` | Build the C reference (+ dump tool) / run model self-checks | `model/Makefile`, `model/tests/` (Lixuan) |
| `make sim TEST=<name>` | One RTL test in Xcelium (a directory of `verif/unit/` or `verif/chip/`; `WAVES=1` for waveforms) | `verif/run_sim.sh` (Lixuan) |
| `make regress SUITE=unit` | A regression list: `unit` or `chip` (`verif/regress/*.list`) | `verif/regress/run_regress.sh` (Lixuan) |
| `make syn` | Genus synthesis | `flow/syn/run.sh` (Haseeb) |
| `make pnr` | Innovus place and route | `flow/pnr/run.sh` (Haseeb) |
| `make lec` | Conformal equivalence | `flow/lec/run.sh` (Lixuan) |
| `make rc` / `make sta` | Quantus extraction / Tempus STA, all corners | `flow/rc/run.sh`, `flow/sta/run.sh` (Haseeb) |
| `make power` | Voltus static power at `typ_tt25`: vectorless, or with an activity file (`POWER_ACTIVITY=`, `POWER_SCOPE=`) | `flow/power/run.sh` (Haseeb) |
| `make fill` / `make drc` / `make lvs` | Calibre dummy fill / DRC + antenna / LVS | `flow/pv/run_*.sh` (Haseeb) |
| `make gls` | SDF gate-level simulation | `flow/gls/run.sh` (Lixuan) |
| `make fpstudy` | Macro floorplan study on the placeholder netlist (`FP_ARR=a_ring` for one arrangement) | `flow/pnr/run_fp_study.sh` (Haseeb) |
| `make signoff` | syn → pnr → lec → rc → sta → fill → drc → lvs, stopping at the first failure (`power` and `gls` are run separately) | |

`MS` selects the milestone (default `m0`) and `DESIGN` the top within it (default: the milestone's
chip). Only `m0` (`pc0_core`, `pc_top`, `fp_study_top`) and `m1` (`genasm_top`) have flow designs.
**Pass both on every `make` line of the flow:** without `MS=m1` a stage builds the M0 chip, and in
tcsh a `setenv DESIGN` from an earlier command silently selects another design. `sim` and `regress`
need neither; their runs go to `runs/m0/` unless `MS` says otherwise.

Each stage runs in `runs/$MS/<stage>/` and logs to `<stage>.log` there; flow stages write their
reports and a PASS/FAIL summary to `runs/$MS/<stage>/$DESIGN/reports/`. Variables and gates of every
stage: [docs/flow_notes.md](docs/flow_notes.md). `make results` has no script yet. Stage scripts may
use `GENASM_ROOT`, `MS`, `DESIGN`, `RUNS`, `STAGE_DIR` and `THREADS`.

## Documentation

| File | What is in it |
|---|---|
| [docs/milestones/M1.md](docs/milestones/M1.md), [M0.md](docs/milestones/M0.md) | per milestone: exit checklist, tasks per person, hand-offs, state. M0.md §8 is the working agreement, M0.md §9 the PDK facts |
| [docs/spec/spec.md](docs/spec/spec.md) | architecture: parameters, pads, registers, stream format, clocks and CDC, floorplan, datapath |
| [docs/spec/dump_format.md](docs/spec/dump_format.md) | golden-model dump and vector format, and how the C model differs from the paper |
| [docs/decisions.md](docs/decisions.md) | the decision log, D-001 onward |
| [docs/flow_notes.md](docs/flow_notes.md) | the physical design flow: stages, gates, variables, what comes from TSMC's reference |
| [results/m0/summary.md](results/m0/summary.md), [results/m1/summary.md](results/m1/summary.md) | the sign-off numbers of M0 and M1, and the lessons for the next milestone |

## Layout

```
env/          setup.sh / setup.csh, pdk.tcl (every PDK path), pdk_query.tcl, check_env.sh, run_stage.sh
docs/         see "Documentation"; plus plan/ (execution plan), report/ and slides/ (empty until M3)
model/        genasm/ (upstream C code, submodule, unmodified), genasm_dump/ (dump tools),
              tools/ (pairs, corner cases, vectors, the edit_dp oracle), tests/ (make model-test)
rtl/          pkg/ (genasm_pkg: every parameter)  common/ (synchronizers, async FIFO)  mem/ (SRAM wrappers)
              io/ (pads, SPI slave, streams)  dc/ (PE, array, controller, DC-SRAM)  top/ (clocks, core, chip)
              pc/ (M0 pipe-cleaner and floorplan-study netlist)  tb/ (traceback, M2, empty)  filelists/
verif/        common/ (testbench packages, chip harnesses), unit/<test>/, chip/<test>/ (pc_*, m1_*), regress/
flow/         common/ (design_config, tech, mmmc, preflight)  syn/ (and constraints/)  pnr/ lec/ rc/ sta/ power/ pv/ gls/
baselines/    gact/ (Darwin GACT, M3), cpu/ (Edlib, Minimap2), data/ (download scripts only)
eval/         report parsers and plotting (empty until M3)
results/      committed per-milestone summaries (numbers, layout path and md5)
runs/         all tool output (ignored)
```

## Rules (short version; details in docs/milestones/M0.md, "Working agreement")

- `main` always passes `make check-env`, `make model-test` and the unit regression. Work on a
  branch (`rtl/...`, `verif/...`, `pd/...`, `model/...`, `docs/...`), and get one review before merging.
- Tag the commit that produced each milestone GDS (`m0`, `m1`, `m2`, `m3`), and the RTL that
  physical design starts from (`pc-v1`, `m1-rtl-v1`). Tags are annotated, pushed on their own and
  never moved. GDS files stay out of git, in the `runs/` of whoever produced them. Record their
  path and md5 in `results/<ms>/`.
- Anything that constrains someone else's work is a decision: write it into `docs/decisions.md`
  before relying on it.
- `rtl/pkg/genasm_pkg.sv` is the single source of design parameters; the C model reads a header
  generated from it.
- Scripts, not GUI clicks: anything explored in a GUI is written back as Tcl before it counts.
