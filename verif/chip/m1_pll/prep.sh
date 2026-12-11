#!/usr/bin/env bash
# Runs in the test's run directory before xrun: a small version of the m1_dc_regress sets
# (10 pairs per error rate instead of 60) plus the corner cases, results only. Small because
# this test also runs on the routed netlist with SDF.
set -eu
M1_REGRESS_PER_RATE=10 bash "$GENASM_ROOT/verif/chip/m1_dc_regress/prep.sh"

bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"
rm -rf dumps_corners vectors_corners
mkdir -p dumps_corners
python3 -I "$tools/gen_m1_corners.py" --filter corners_filter.tsv --window corners_window.tsv > /dev/null
# FILTER corner cases, without the texts above 5000 bases
grep -v '^#' corners_filter.tsv | awk -F'\t' 'length($2) <= 5000' | while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_corners/$id.dump"
done
python3 -I "$tools/dump2hex.py" --results-only --out vectors_corners dumps_corners/*.dump > /dev/null
