#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model, writes the D-015 workloads
# (workloads.sh: 500 S70, 500 L80 and 10 T16K pairs) and the C model's result of every pair
# (dump level 1), as vectors_S70, vectors_L80 and vectors_T16K. The same sets are used on RTL
# and on the routed netlist, so the RTL numbers and the gate-level activity describe the same
# tasks.
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf workloads
bash "$GENASM_ROOT/verif/chip/m1_power/workloads.sh" workloads
for w in S70 L80 T16K; do
    rm -rf "dumps_$w" "vectors_$w"
    mkdir -p "dumps_$w"
    while IFS=$'\t' read -r id text pattern k _; do
        "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 1 --name "$id" --out "dumps_$w/$id.dump"
    done < "workloads/$w.tsv"
    python3 -I "$tools/dump2hex.py" --results-only --out "vectors_$w" "dumps_$w"/*.dump > /dev/null
    echo "$w: $(wc -l < "workloads/$w.tsv") pairs"
done
