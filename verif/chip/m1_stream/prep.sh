#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes a mixed vector
# set, results only: random FILTER and WINDOW tasks, the corner cases (tasks from 1 to 16384
# text bases), and tasks whose payload bytes are all 8'hA5, the header's MAGIC value.
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps_filter dumps_window vectors_filter vectors_window
mkdir -p dumps_filter dumps_window

python3 -I "$tools/gen_pairs.py" --count 40 --len 20:58 --slack 64 --error 0.08 --seed 9100 --prefix f | grep -v '^#' > filter.tsv
python3 -I "$tools/gen_pairs.py" --count 40 --len 16:46 --slack 14 --error 0.08 --seed 9200 --prefix w | grep -v '^#' > window.tsv
python3 -I "$tools/gen_m1_corners.py" --filter corners_filter.tsv --window corners_window.tsv > /dev/null
grep -v '^#' corners_filter.tsv >> filter.tsv
grep -v '^#' corners_window.tsv >> window.tsv
# Bases C,C,G,G pack to the byte 8'hA5: a payload that looks like nothing but MAGIC bytes.
a5="CCGGCCGGCCGGCCGGCCGGCCGGCCGGCCGGCCGGCCGGCCGGCCGG"
printf 'a5_exact\t%s\t%s\t2\n' "${a5}CCGGCCGG" "$a5" >> filter.tsv
printf 'a5_exact\t%s\t%s\t2\n' "${a5}CCGGCCGG" "$a5" >> window.tsv
printf 'a5_sub\t%s\t%s\t3\n' "${a5}CCGGCCGG" "CCGGCCGGCCGGACGGCCGGCCGGCCGGCCGG" >> filter.tsv

awk -F'\t' 'length($3) <= 64' filter.tsv > filter_m1.tsv
awk -F'\t' 'length($3) <= 64 && length($2) <= 64' window.tsv > window_m1.tsv
while IFS=$'\t' read -r id text pattern k _; do
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_filter/$id.dump"
done < filter_m1.tsv
"$bin/genasm_dump" --pairs window_m1.tsv --level 1 --out dumps_window 2> /dev/null

for set in filter window; do
    python3 -I "$tools/dump2hex.py" --results-only --out "vectors_$set" "dumps_$set"/*.dump > /dev/null
done
