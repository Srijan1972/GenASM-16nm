#!/usr/bin/env bash
# Runs in the test's run directory before xrun. Vectors as for the chip test m1_pll: a small
# random set in both task modes and the FILTER corner cases, results only.
set -eu
bash "$GENASM_ROOT/verif/chip/m1_pll/prep.sh"
