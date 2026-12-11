#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes the M1 corner
# cases (model/tools/gen_m1_corners.py, the same file make model-test checks), results only.
#   vectors_filter  every case, as FILTER tasks
#   vectors_window  the cases with n <= 64, as WINDOW tasks
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_filter dumps_window vectors_filter vectors_window
mkdir -p dumps_filter dumps_window
python3 -I "$tools/gen_m1_corners.py" --filter filter.tsv --window window.tsv

grep -v '^#' filter.tsv | while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_filter/$id.dump"
done
"$bin/genasm_dump" --pairs window.tsv --level 1 --out dumps_window 2> /dev/null

for set in filter window; do
    python3 -I "$tools/dump2hex.py" --results-only --out "vectors_$set" "dumps_$set"/*.dump > /dev/null
done
