#!/usr/bin/env bash
# eval/collect.sh -- `make results MS=<ms> DESIGN=<design>`: the reports of one run as CSV files
# (M3 task S3-3; eval/collect.py does the parsing and lists its inputs).
# Called by env/run_stage.sh in runs/$MS/results/.
#
#   SRC_RUNS=<dir>     the runs/<ms> directory to read (default: this clone's runs/$MS). Use it to
#                      read another clone's run without running anything there, e.g. the M1 run of
#                      record: SRC_RUNS=$HOME/ASOC/Project/GenASM-16nm/runs/m1 (M3.md section 8).
#   RESULTS_DIR=<dir>  also write the CSV files there (relative to the repository root), e.g.
#                      results/m3. Without it they go to runs/$MS/results/$DESIGN/ only.
set -eu
: "${DESIGN:?DESIGN is required: make results MS=<ms> DESIGN=<design>}"
src="${SRC_RUNS:-$RUNS}"
outs=(--out "$STAGE_DIR/$DESIGN")
if [ -n "${RESULTS_DIR:-}" ]; then
    case "$RESULTS_DIR" in
        /*) dir="$RESULTS_DIR" ;;
        *)  dir="$GENASM_ROOT/$RESULTS_DIR" ;;
    esac
    outs+=(--out "$dir")
fi
echo "[results] reading $src (DESIGN=$DESIGN)"
python3 -I "$GENASM_ROOT/eval/collect.py" --src "$src" --design "$DESIGN" "${outs[@]}"
