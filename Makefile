# GenASM-N16 top-level Makefile.  Start with:  source env/setup.sh && make help
#
# MS selects the milestone (m0 = pipe-cleaner chip, m1 = filter, m2 = aligner, m3 = final).
# Every flow stage runs a bash script under flow/ inside runs/$(MS)/<stage>/ (see env/run_stage.sh).
# A stage whose script does not exist yet prints the M0 task that owns it.

SHELL       := /bin/bash
ROOT        := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
MS          ?= m0
DESIGN      ?=
THREADS     ?= 16
TEST        ?=
SUITE       ?= unit
WAVES       ?= 0

# DESIGN picks a top within a milestone (empty = the milestone's default in
# flow/common/design_config.tcl). M0: DESIGN=pc0_core (core only), pc_top (chip), fp_study_top.
# M1: MS=m1 DESIGN=genasm_top.
export GENASM_ROOT := $(ROOT)
export MS DESIGN THREADS TEST SUITE WAVES

STAGE := bash $(ROOT)/env/run_stage.sh
SIGNOFF_STAGES := syn pnr lec rc sta fill drc lvs

.PHONY: help check-env model model-test sim regress syn pnr lec rc sta power fill drc lvs gls \
        fpstudy signoff results fmax clean-runs

help:
	@echo "GenASM-N16 make targets (MS=$(MS) DESIGN=$(DESIGN); for the M1 chip: MS=m1 DESIGN=genasm_top)"
	@echo ""
	@echo "  check-env            verify tools, licenses, submodule, PDK paths     (run first)"
	@echo "  model                build the GenASM C reference, the dump tools and the oracle"
	@echo "  model-test           run model self-checks (model/tests)"
	@echo "  sim TEST=<name>      one RTL test in Xcelium (WAVES=1 for waveforms)"
	@echo "  regress SUITE=unit   run a regression list (unit | chip | gls)"
	@echo "  syn | pnr | lec      Genus | Innovus | Conformal"
	@echo "  rc | sta | power     Quantus | Tempus | Voltus"
	@echo "  fill | drc | lvs     Calibre dummy fill | DRC + antenna | LVS"
	@echo "  gls                  SDF-annotated gate-level simulation"
	@echo "  fpstudy              macro floorplan study on fp_study_top (FP_ARR=a|a_ring|b|c|c_ring, default all)"
	@echo "  signoff              $(SIGNOFF_STAGES), in order, stopping at the first failure"
	@echo "  results              collect reports into results/$(MS)/"
	@echo "  fmax                 highest closed core clock: Tempus per period (SRC_RUNS, FMAX_PERIODS, RESULTS_DIR)"
	@echo "  clean-runs           delete runs/$(MS)/"
	@echo ""
	@echo "Task lists and owners: docs/milestones/ (M1.md is the current milestone)"

check-env:
	@bash $(ROOT)/env/check_env.sh

model:
	@$(MAKE) --no-print-directory -C $(ROOT)/model

model-test:
	@$(MAKE) --no-print-directory -C $(ROOT)/model test

# ---------------------------------------------------------------- verification
sim:
	@$(STAGE) sim     verif/run_sim.sh               "L-6 (Lixuan)"
regress:
	@$(STAGE) regress verif/regress/run_regress.sh   "L-6 (Lixuan)"
gls:
	@$(STAGE) gls     flow/gls/run.sh                "L-9 (Lixuan)"
lec:
	@$(STAGE) lec     flow/lec/run.sh                "L-8 (Lixuan)"

# ---------------------------------------------------------------- implementation and signoff
syn:
	@$(STAGE) syn     flow/syn/run.sh                "H-4 (Haseeb)"
pnr:
	@$(STAGE) pnr     flow/pnr/run.sh                "H-5 (Haseeb)"
rc:
	@$(STAGE) rc      flow/rc/run.sh                 "H-6 (Haseeb)"
sta:
	@$(STAGE) sta     flow/sta/run.sh                "H-6 (Haseeb)"
power:
	@$(STAGE) power   flow/power/run.sh              "H-10 (Haseeb)"
fill:
	@$(STAGE) fill    flow/pv/run_fill.sh            "H-7 (Haseeb)"
drc:
	@$(STAGE) drc     flow/pv/run_drc.sh             "H-7 (Haseeb)"
lvs:
	@$(STAGE) lvs     flow/pv/run_lvs.sh             "H-7 (Haseeb)"
fpstudy:
	@$(STAGE) fpstudy flow/pnr/run_fp_study.sh       "H-9 (Haseeb)"

signoff:
	@set -e; for s in $(SIGNOFF_STAGES); do $(MAKE) --no-print-directory $$s MS=$(MS); done
	@echo "signoff MS=$(MS): all stages passed. Check the reports against docs/milestones/$(MS)'s checklist."

results:
	@$(STAGE) results eval/collect.sh                "E-4 (All)"
fmax:
	@$(STAGE) fmax    flow/sta/run_fmax.sh           "H3-1 (Haseeb)"

clean-runs:
	rm -rf $(ROOT)/runs/$(MS)
