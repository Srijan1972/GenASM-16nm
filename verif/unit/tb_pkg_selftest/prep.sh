#!/usr/bin/env bash
# Runs in the test's run directory before xrun: builds the model and writes ./vectors/.
set -eu
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"

make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }

rm -rf dumps vectors
mkdir -p dumps
# The paper's Figure 3 and Figure 6 inputs, random pairs for the aligner, and the filter.
"$bin/genasm_dump" --text CGTGA --pattern CTGA -k 1 --name fig3 --out dumps/fig3.dump
"$bin/genasm_dump" --text TGA --pattern CTGA -k 1 --name fig6_loc2 --out dumps/fig6_loc2.dump
python3 -I "$tools/gen_pairs.py" --count 6 --len 40:200 --error 0.10 --seed 42 --prefix rnd --out pairs.tsv
"$bin/genasm_dump" --pairs pairs.tsv --out dumps 2> /dev/null
"$bin/genasm_dump" --text ACGTACGTAC --pattern TTTTTTTT -k 2 --name miss --out dumps/miss.dump
"$bin/genasm_filter_dump" --text CGTGA --pattern CTGA -k 1 --name filter_fig3 --out dumps/filter_fig3.dump
"$bin/genasm_filter_dump" --text ACGTTGCATTAGCCGATAGC --pattern ACGTGCATTAGGCCGATAGCAA -k 6 --name filter_tail --out dumps/filter_tail.dump

python3 -I "$tools/dump2hex.py" --out vectors dumps/*.dump
