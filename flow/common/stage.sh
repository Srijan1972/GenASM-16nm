set -u -o pipefail

: "${GENASM_ROOT:?GENASM_ROOT not set; source env/setup.sh first}"
export MS="${MS:-m0}"
export THREADS="${THREADS:-16}"

gf_query() {
    tclsh "$GENASM_ROOT/flow/common/query.tcl" "$@"
}

if [ -z "${DESIGN:-}" ]; then
    DESIGN="$(gf_query design)" || exit 1
fi
export DESIGN
TOP="$(gf_query top)" || exit 1
export TOP

gf_stage_dir() {
    local stage="$1"
    WORK="$GENASM_ROOT/runs/$MS/$stage/$DESIGN"
    mkdir -p "$WORK/logs" "$WORK/reports" "$WORK/outputs"
    cd "$WORK" || exit 1
    echo "[$stage] DESIGN=$DESIGN TOP=$TOP dir=${WORK#"$GENASM_ROOT"/}"
}

gf_preflight() {
    if [ "${PREFLIGHT:-1}" = 0 ]; then
        echo "[preflight] skipped (PREFLIGHT=0)"
        return 0
    fi
    if ! tclsh "$GENASM_ROOT/flow/common/preflight.tcl" > "$WORK/reports/preflight.rpt" 2>&1; then
        cat "$WORK/reports/preflight.rpt"
        echo "[preflight] FAILED: fix flow/common/tech.tcl or design_config.tcl, then rerun"
        return 1
    fi
    tail -n 1 "$WORK/reports/preflight.rpt"
}

gf_need() {
    local f
    for f in "$@"; do
        if [ ! -s "$f" ]; then
            echo "missing input: ${f#"$GENASM_ROOT"/} (run the previous stage for DESIGN=$DESIGN first)"
            return 1
        fi
    done
}

gf_check_log() {
    local stage="$1" log="$2" status="$3"
    local waivers="$GENASM_ROOT/flow/$stage/waivers.txt"
    local errs="$WORK/reports/log_errors.rpt"
    local rc=0
    if [ ! -f "$log" ]; then
        echo "[$stage] FAILED: the tool wrote no log ($log)"
        return 1
    fi
    grep -E '^\*\*ERROR|^Error +:|^ERROR' "$log" > "$errs.all" || true
    if [ -f "$waivers" ] && grep -v -E '^[[:space:]]*(#|$)' "$waivers" > "$errs.waive" && [ -s "$errs.waive" ]; then
        grep -v -E -f "$errs.waive" "$errs.all" > "$errs" || true
    else
        cp "$errs.all" "$errs"
    fi
    rm -f "$errs.all" "$errs.waive"
    grep -E '^FLOW_(GATE|INFO|WARN|FAIL|ERROR|RESULT)' "$log" | sed 's/^/  /' || true
    if grep -q '^FLOW_ERROR' "$log"; then
        echo "[$stage] FAILED: the script stopped on an error (see the FLOW_ERROR line and ${log#"$GENASM_ROOT"/})"
        rc=1
    fi
    if ! grep -q '^FLOW_RESULT: PASS' "$log"; then
        echo "[$stage] FAILED: the run did not finish with FLOW_RESULT: PASS"
        rc=1
    fi
    if [ -s "$errs" ]; then
        echo "[$stage] FAILED: $(wc -l < "$errs") unwaived tool error lines (reports/log_errors.rpt); first ones:"
        head -n 10 "$errs" | sed 's/^/  /'
        rc=1
    fi
    if [ "$status" -ne 0 ]; then
        echo "[$stage] FAILED: tool exit status $status"
        rc=1
    fi
    return "$rc"
}
