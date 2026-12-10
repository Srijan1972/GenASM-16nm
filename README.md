# GenASM-N16

Reimplementation of the GenASM approximate-string-matching accelerator (Senol Cali et al.,
MICRO 2020) in TSMC 16 nm (N16 ADFP), written from the paper: a 64-PE GenASM-DC systolic
array, a GenASM-TB traceback engine that emits CIGAR strings, banked SRAM, an SPI slave and
8-bit streams inside an I/O ring. Every milestone ends in a DRC/LVS/STA-clean GDS.

Team: Srijan Gupta (RTL lead) · Abdulhaseeb Khan (physical design lead) · Lixuan Xu (verification lead)

> **Current milestone: M0, infrastructure and pipe-cleaner chip.**
> Who does what, in which order: **[docs/milestones/M0.md](docs/milestones/M0.md)**.
> Overall plan: [docs/plan/GenASM_N16_Execution_Plan.pdf](docs/plan/GenASM_N16_Execution_Plan.pdf).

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

## Make targets

| Target | What it does | Script (owner during M0) |
|---|---|---|
| `make check-env` | Verify tools, license variables, submodule, PDK files | `env/check_env.sh` |
| `make model` / `make model-test` | Build the C reference (+ dump tool) / run model self-checks | `model/Makefile`, `model/tests/` (Lixuan) |
| `make sim TEST=<name>` | One RTL test in Xcelium | `verif/run_sim.sh` (Lixuan) |
| `make regress SUITE=unit` | A regression list | `verif/regress/run_regress.sh` (Lixuan) |
| `make syn` | Genus synthesis | `flow/syn/run.sh` (Haseeb) |
| `make pnr` | Innovus place and route | `flow/pnr/run.sh` (Haseeb) |
| `make lec` | Conformal equivalence | `flow/lec/run.sh` (Lixuan) |
| `make rc` / `make sta` | Quantus extraction / Tempus STA, all corners | `flow/rc/run.sh`, `flow/sta/run.sh` (Haseeb) |
| `make power` | Voltus power | `flow/power/run.sh` (Haseeb) |
| `make fill` / `make drc` / `make lvs` | Calibre dummy fill / DRC + antenna / LVS | `flow/pv/run_*.sh` (Haseeb) |
| `make gls` | SDF gate-level simulation | `flow/gls/run.sh` (Lixuan) |
| `make fpstudy` | Macro floorplan study on the placeholder netlist (`FP_ARR=a_ring` for one arrangement) | `flow/pnr/run_fp_study.sh` (Haseeb) |
| `make signoff` | syn → pnr → lec → rc → sta → fill → drc → lvs | |

`MS=m0|m1|m2|m3` selects the milestone (default `m0`). Each stage runs in `runs/$MS/<stage>/`
and logs to `<stage>.log` there. A stage whose script doesn't exist yet prints the M0 task that
owns it. Stage scripts may use `GENASM_ROOT`, `MS`, `RUNS`, `STAGE_DIR` and `THREADS`.

## Layout

```
env/          setup.sh / setup.csh, pdk.tcl (every PDK path), pdk_query.tcl, check_env.sh, run_stage.sh
docs/         spec/ (architecture spec), milestones/ (per-milestone instructions), decisions.md, plan/, report/, slides/
model/        genasm/ (upstream C code, submodule, unmodified), genasm_dump/ (instrumented copy), tools/, tests/
rtl/          pkg/ common/ io/ dc/ tb/ mem/ top/ pc/ (pipe-cleaner, M0 only) filelists/
verif/        common/ (BFMs, scoreboard), unit/<block>/, chip/, vectors/ (small only), regress/
flow/         common/ (design_config, mmmc) syn/ pnr/ lec/ rc/ sta/ power/ pv/ gls/
baselines/    gact/ (Darwin GACT, M3), cpu/ (Edlib, Minimap2), data/ (download scripts only)
eval/         report parsers and plotting
results/      committed per-milestone summaries (CSV, GDS path + md5)
runs/         all tool output (ignored)
```

## Rules (short version; details in docs/milestones/M0.md, "Working agreement")

- `main` always passes `make check-env`, `make model-test` and the unit regression. Work on a
  branch (`rtl/...`, `verif/...`, `pd/...`, `model/...`, `docs/...`), and get one review before merging.
- Tag the commit that produced each milestone GDS (`m0`, `m1`, `m2`, `m3`). GDS files stay out of
  git, in the `runs/` of whoever produced them. Record their path and md5 in `results/<ms>/`.
- `rtl/pkg/genasm_pkg.sv` is the single source of design parameters; the C model reads a header
  generated from it.
- Scripts, not GUI clicks: anything explored in a GUI is written back as Tcl before it counts.
