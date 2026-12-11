#!/usr/bin/env bash
# Runs in the test's run directory before xrun. Same vectors as m1_stream: random tasks and the
# corner cases, texts from 1 to 16384 bases, results only.
set -eu
bash "$GENASM_ROOT/verif/chip/m1_stream/prep.sh"
