#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes two small vector
# sets, results only (dump level 1).
#   vectors_filter  genasm_filter_dump: FILTER tasks
#   vectors_window  genasm_dump with n, m <= 64: WINDOW tasks (window 0 is the whole case)
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_filter dumps_window vectors_filter vectors_window
mkdir -p dumps_filter dumps_window

# The paper's Figure 3 first, then a miss, then random pairs.
"$bin/genasm_filter_dump" --text CGTGA --pattern CTGA -k 1 --level 1 --name a_fig3 --out dumps_filter/a_fig3.dump
"$bin/genasm_filter_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --level 1 --name b_miss --out dumps_filter/b_miss.dump
python3 -I "$tools/gen_pairs.py" --count 6 --len 20:60 --error 0.08 --seed 61 --prefix f --out filter.tsv
grep -v '^#' filter.tsv | while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_filter/$id.dump"
done

"$bin/genasm_dump" --text CGTGA --pattern CTGA -k 1 --level 1 --name a_fig3 --out dumps_window/a_fig3.dump
"$bin/genasm_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --level 1 --name b_miss --out dumps_window/b_miss.dump
python3 -I "$tools/gen_pairs.py" --count 6 --len 20:44 --slack 16 --error 0.08 --seed 62 --prefix w --out window.tsv
"$bin/genasm_dump" --pairs window.tsv --level 1 --out dumps_window 2> /dev/null

for set in filter window; do
    python3 -I "$tools/dump2hex.py" --results-only --out "vectors_$set" "dumps_$set"/*.dump
done
