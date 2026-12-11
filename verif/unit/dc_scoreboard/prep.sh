#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes three vector sets.
#   vectors_w64     aligner, W = 64, O = 24 (the chip's parameters), including k >= 64
#   vectors_w8      aligner, W = 8, O = 3 and k = 9: nine error levels for an 8-PE array
#   vectors_filter  genasm_filter_dump, patterns up to 64 bases
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_w64 dumps_w8 dumps_filter vectors_w64 vectors_w8 vectors_filter
mkdir -p dumps_w64 dumps_w8 dumps_filter

# W = 64: the paper's example, random reads, and two cases with k >= 64 (65 error levels).
"$bin/genasm_dump" --text CGTGA --pattern CTGA -k 1 --name fig3 --out dumps_w64/fig3.dump
python3 -I "$tools/gen_pairs.py" --count 10 --len 40:200 --error 0.10 --seed 51 --prefix r --out w64.tsv
python3 -I "$tools/gen_pairs.py" --count 2 --len 70:100 --error 0.15 -k 70 --seed 52 --prefix kmax --out w64_kmax.tsv
"$bin/genasm_dump" --pairs w64.tsv --out dumps_w64 2> /dev/null
"$bin/genasm_dump" --pairs w64_kmax.tsv --out dumps_w64 2> /dev/null
"$bin/genasm_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --name miss --out dumps_w64/miss.dump

# W = 8: every window has k_w = min(9, 8) = 8, error levels 0..8.
python3 -I "$tools/gen_pairs.py" --count 12 --len 10:40 --error 0.20 -k 9 --seed 53 --prefix s --out w8.tsv
"$bin/genasm_dump" --pairs w8.tsv -W 8 -O 3 --out dumps_w8 2> /dev/null

# Filter: one dump per pair (genasm_filter_dump writes dumps one case at a time).
python3 -I "$tools/gen_pairs.py" --count 10 --len 20:58 --error 0.08 --seed 54 --prefix f --out filter.tsv
grep -v '^#' filter.tsv | while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --name "$id" --out "dumps_filter/$id.dump"
done
"$bin/genasm_filter_dump" --text CGTGA --pattern CTGA -k 1 --name filter_fig3 --out dumps_filter/filter_fig3.dump
"$bin/genasm_filter_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --name filter_miss --out dumps_filter/filter_miss.dump

for set in w64 w8 filter; do
    python3 -I "$tools/dump2hex.py" --out "vectors_$set" "dumps_$set"/*.dump
done
