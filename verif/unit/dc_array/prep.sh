#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes bitvector-level
# vectors (dump level 3) for the two task modes of D-012.
#   vectors_window  genasm_dump, n and m <= 64: window 0 is what a WINDOW task computes
#   vectors_filter  genasm_filter_dump, m <= 64: a FILTER task
# Kept short: a level-3 dump has n * (k + 1) records of 448 bits.
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_window dumps_filter vectors_window vectors_filter
mkdir -p dumps_window dumps_filter

# ---- WINDOW
"$bin/genasm_dump" --text CGTGA --pattern CTGA -k 1 --name fig3 --out dumps_window/fig3.dump
"$bin/genasm_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --name miss --out dumps_window/miss.dump
: > window.tsv
python3 -I "$tools/gen_pairs.py" --count 8 --len 16:46 --slack 14 --error 0.10 --seed 81 --prefix w | grep -v '^#' >> window.tsv
python3 -I "$tools/gen_pairs.py" --count 3 --len 16:46 --slack 14 --error 0.10 -k 0 --seed 82 --prefix wk0_ | grep -v '^#' >> window.tsv
python3 -I "$tools/gen_pairs.py" --count 3 --len 40:50 --slack 10 --error 0.15 -k 70 --seed 83 --prefix wkbig_ | grep -v '^#' >> window.tsv
# text ends before the pattern
python3 -I "$tools/gen_pairs.py" --count 4 --len 20:46 --slack 0 --error 0.05 --k-margin 8 --seed 84 --prefix wend_ \
    | grep -v '^#' | awk -F'\t' -v OFS='\t' '{ $2 = substr($2, 1, length($2) - 3); print }' >> window.tsv
awk -F'\t' 'length($3) <= 64 && length($2) <= 64' window.tsv > window_m1.tsv
"$bin/genasm_dump" --pairs window_m1.tsv --out dumps_window 2> /dev/null
# m = 64 exactly, with every level in use (k = 64) and with k = 0
t64=ACGTTGCAAGCTTAGCCATGGATCCGATTACAGGCTTAACGGATCCATGCAAGTCCGGTTAACA
p64=ACGTTGCAAGCTTAGCCATGGATCGGATTACAGGCTTAACGGATCCATGCAAGTCCGGTTAACA
"$bin/genasm_dump" --text "$t64" --pattern "$p64" -k 64 --name m64_k64 --out dumps_window/m64_k64.dump
"$bin/genasm_dump" --text "$t64" --pattern "$t64" -k 0 --name m64_k0 --out dumps_window/m64_k0.dump
"$bin/genasm_dump" --text A --pattern A -k 3 --name m1 --out dumps_window/m1.dump

# ---- FILTER
"$bin/genasm_filter_dump" --text CGTGA --pattern CTGA -k 1 --name filter_fig3 --out dumps_filter/filter_fig3.dump
"$bin/genasm_filter_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --name filter_miss --out dumps_filter/filter_miss.dump
: > filter.tsv
python3 -I "$tools/gen_pairs.py" --count 8 --len 20:58 --slack 40 --error 0.08 --seed 85 --prefix f | grep -v '^#' >> filter.tsv
python3 -I "$tools/gen_pairs.py" --count 4 --len 20:46 --slack 0 --error 0.05 --k-margin 8 --seed 86 --prefix fend_ \
    | grep -v '^#' | awk -F'\t' -v OFS='\t' '{ $2 = substr($2, 1, length($2) - 3); print }' >> filter.tsv
python3 -I "$tools/gen_pairs.py" --count 2 --len 30:40 --slack 300 --error 0.05 --seed 87 --prefix flong_ | grep -v '^#' >> filter.tsv
awk -F'\t' 'length($3) <= 64' filter.tsv > filter_m1.tsv
while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --name "$id" --out "dumps_filter/$id.dump"
done < filter_m1.tsv
# every base mismatched, k >= m: no level below m hits, the answer m comes from the level-m rule
"$bin/genasm_filter_dump" --text AAAAAAAAAAAAAAAA --pattern TTTTTTTT -k 12 --name filter_allmis --out dumps_filter/filter_allmis.dump
"$bin/genasm_filter_dump" --text "$t64" --pattern "$p64" -k 64 --name filter_m64_k64 --out dumps_filter/filter_m64_k64.dump

# ---- the M1 corner cases (model/tools/gen_m1_corners.py), the ones with short texts: k = 0,
# k = 64 and 255, ed = 63 at m = 64 (the hit test after the last PE), ed = m, m = 1, ...
python3 -I "$tools/gen_m1_corners.py" --filter corners_filter.tsv --window corners_window.tsv > /dev/null
"$bin/genasm_dump" --pairs corners_window.tsv --out dumps_window 2> /dev/null
grep -v '^#' corners_filter.tsv | awk -F'\t' 'length($2) <= 100' | while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --name "c_$id" --out "dumps_filter/c_$id.dump"
done

for set in window filter; do
    python3 -I "$tools/dump2hex.py" --out "vectors_$set" "dumps_$set"/*.dump > /dev/null
done
