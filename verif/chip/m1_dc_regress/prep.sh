#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes the M1 random
# regression sets, results only (dump level 1).
#   vectors_filter  FILTER tasks: patterns up to 64 bases, texts of about 80 to 125 bases, at
#                   error rates 0, 2, 5, 10 and 15 %; a set with k too small (no match); a set
#                   whose text ends before the pattern; a few texts of 1000 to 9000 bases
#   vectors_window  WINDOW tasks: text and pattern up to 64 bases, the same sets without the
#                   long texts
# Seeds are fixed, so every clone gets the same cases.
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"
per_rate="${M1_REGRESS_PER_RATE:-60}"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_filter dumps_window vectors_filter vectors_window
mkdir -p dumps_filter dumps_window
: > filter.tsv
: > window.tsv
n=0
for rate in 00 02 05 10 15; do
    python3 -I "$tools/gen_pairs.py" --count "$per_rate" --first "$n" --len 20:58 --slack 64 \
        --error "0.$rate" --seed 7100 --prefix "f${rate}_" | grep -v '^#' >> filter.tsv
    python3 -I "$tools/gen_pairs.py" --count "$per_rate" --first "$n" --len 16:46 --slack 14 \
        --error "0.$rate" --seed 7200 --prefix "w${rate}_" | grep -v '^#' >> window.tsv
    n=$((n + per_rate))
done
# k too small: most of these have more errors than k and must give "no match"
python3 -I "$tools/gen_pairs.py" --count "$per_rate" --len 20:58 --slack 64 --error 0.10 -k 2 --seed 7400 --prefix "fk2_" | grep -v '^#' >> filter.tsv
python3 -I "$tools/gen_pairs.py" --count "$per_rate" --len 16:46 --slack 14 --error 0.10 -k 2 --seed 7401 --prefix "wk2_" | grep -v '^#' >> window.tsv
# The text ends before the pattern does (the last 1 to 6 text bases the pattern needs are cut
# off). This is where the two start values differ: FILTER lets the pattern run past the end of
# the text, WINDOW does not.
python3 -I "$tools/gen_pairs.py" --count "$per_rate" --len 20:58 --slack 0 --error 0.05 --k-margin 8 --seed 7500 --prefix "fend_" \
    | grep -v '^#' | awk -F'\t' -v OFS='\t' '{ cut = 1 + (NR % 6); if (length($2) > cut + 4) $2 = substr($2, 1, length($2) - cut); print }' >> filter.tsv
python3 -I "$tools/gen_pairs.py" --count "$per_rate" --len 16:46 --slack 0 --error 0.05 --k-margin 8 --seed 7501 --prefix "wend_" \
    | grep -v '^#' | awk -F'\t' -v OFS='\t' '{ cut = 1 + (NR % 6); if (length($2) > cut + 4) $2 = substr($2, 1, length($2) - cut); print }' >> window.tsv
# long texts for the filter (more than one DC-SRAM bank is 4096 bases)
python3 -I "$tools/gen_pairs.py" --count 3 --len 30:58 --slack 1000 --error 0.05 --seed 7300 --prefix "flong1_" | grep -v '^#' >> filter.tsv
python3 -I "$tools/gen_pairs.py" --count 2 --len 30:58 --slack 9000 --error 0.05 --seed 7301 --prefix "flong9_" | grep -v '^#' >> filter.tsv

# Keep the pairs inside the M1 limits: m <= 64, and for WINDOW also n <= 64.
awk -F'\t' 'length($3) <= 64' filter.tsv > filter_m1.tsv
awk -F'\t' 'length($3) <= 64 && length($2) <= 64' window.tsv > window_m1.tsv

while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_filter/$id.dump"
done < filter_m1.tsv
"$bin/genasm_dump" --pairs window_m1.tsv --level 1 --out dumps_window 2> /dev/null

for set in filter window; do
    python3 -I "$tools/dump2hex.py" --results-only --out "vectors_$set" "dumps_$set"/*.dump > /dev/null
done
echo "filter: $(wc -l < filter_m1.tsv) cases, window: $(wc -l < window_m1.tsv) cases"
