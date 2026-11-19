#!/usr/bin/env bash
# env/run_stage.sh <stage> <script> <task-id>
#
# Called by the Makefile for every flow stage. Runs <script> (a bash script in the repo)
# inside runs/$MS/<stage>/ and logs to runs/$MS/<stage>/<stage>.log.
# If the script has not been written yet, it says which M0 task owns it and exits 2.
#
# Stage scripts can rely on: GENASM_ROOT, MS, DESIGN (may be empty), RUNS (runs/$MS), STAGE_DIR,
# THREADS, and for simulation TEST, SUITE, WAVES.

set -o pipefail
stage="$1"; script="$2"; task="$3"
: "${GENASM_ROOT:?GENASM_ROOT not set; source env/setup.sh first}"
: "${MS:?MS not set}"

if [ ! -f "$GENASM_ROOT/$script" ]; then
    echo "[$stage] $script does not exist yet. It is task $task in docs/milestones/M0.md."
    exit 2
fi

export RUNS="$GENASM_ROOT/runs/$MS"
export STAGE_DIR="$RUNS/$stage"
mkdir -p "$STAGE_DIR"
cd "$STAGE_DIR" || exit 1
echo "[$stage] MS=$MS DESIGN=${DESIGN:-<default>}  running $script in ${STAGE_DIR#"$GENASM_ROOT"/}"
bash "$GENASM_ROOT/$script" 2>&1 | tee "$stage.log"
status=$?
if [ "$status" -ne 0 ]; then
    echo "[$stage] FAILED (exit $status); see ${STAGE_DIR#"$GENASM_ROOT"/}/$stage.log"
else
    echo "[$stage] done"
fi
exit "$status"
