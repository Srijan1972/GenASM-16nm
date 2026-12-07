#!/usr/bin/env bash
export DESIGN=fp_study_top
want="${FP_ARR:-}"
unset FP_ARR
export FP_STUDY_ARR=
export PNR_STDCELL_FMT="${PNR_STDCELL_FMT:-lib}"
source "$GENASM_ROOT/flow/common/stage.sh"

if [ "$(gf_query fp_study)" != 1 ]; then
    echo "[fpstudy] DESIGN=$DESIGN is not a floorplan-study design (flow/common/design_config.tcl)"
    exit 2
fi
known="$(gf_query fp_arr_names)" || exit 1
set -f
arrs="${want:-$known}"
for arr in $arrs; do
    case " $known " in
        *" $arr "*) ;;
        *)
            echo "[fpstudy] unknown arrangement '$arr' (FP_ARR). Defined in CFG(fp_study_arrs): $known"
            exit 2
            ;;
    esac
done
if [ -z "$arrs" ]; then
    echo "[fpstudy] no arrangement to run (CFG(fp_study_arrs))"
    exit 2
fi

SYN="$GENASM_ROOT/runs/$MS/syn/$DESIGN"
RESULTS="$GENASM_ROOT/results/$MS/floorplan_study"
base="$GENASM_ROOT/runs/$MS/fpstudy"
failed=""

for arr in $arrs; do
    export FP_STUDY_ARR="$arr"
    WORK="$base/$arr"
    rm -rf "$WORK/reports"
    rm -f "$RESULTS/$arr.svg" "$RESULTS/$arr.rpt"
    mkdir -p "$WORK/logs" "$WORK/reports" "$WORK/outputs" "$WORK/dbs"
    cd "$WORK" || exit 1
    echo "[fpstudy] arrangement $arr in ${WORK#"$GENASM_ROOT"/}"
    if ! gf_query fp_die > /dev/null; then
        failed="$failed $arr"
        continue
    fi
    if ! gf_preflight; then
        failed="$failed $arr"
        continue
    fi
    if ! tclsh "$GENASM_ROOT/flow/pnr/fp_study_plot.tcl" "$WORK/reports/floorplan.svg"; then
        failed="$failed $arr"
        continue
    fi
    if [ "${FP_PLOT_ONLY:-0}" = 1 ]; then
        mkdir -p "$RESULTS"
        cp -f "$WORK/reports/floorplan.svg" "$RESULTS/$arr.svg"
        continue
    fi
    if ! gf_need "$SYN/outputs/$TOP.v"; then
        failed="$failed $arr"
        continue
    fi

    out="logs/innovus.out"
    rm -f logs/innovus.log* logs/innovus.cmd* "$out"
    echo "[fpstudy] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"
    innovus -stylus -no_gui -files "$GENASM_ROOT/flow/pnr/fp_study.tcl" -log logs/innovus < /dev/null > "$out" 2>&1
    status=$?

    grep -E '^FLOW_(GATE|INFO|WARN|FAIL|ERROR|RESULT)' "$out" | sed 's/^/  /'
    grep -E '^\*\*ERROR|^Error +:|^ERROR' "$out" > reports/log_errors.rpt || true
    grep -i -E 'overflow|hotspot|hot spot' "$out" > reports/congestion_log.txt || true
    if [ -s reports/log_errors.rpt ]; then
        echo "[fpstudy] note: $(wc -l < reports/log_errors.rpt) tool error lines in the log (reports/log_errors.rpt); first ones:"
        head -n 5 reports/log_errors.rpt | sed 's/^/  /'
    fi
    if [ -s reports/congestion_log.txt ]; then
        echo "[fpstudy] congestion lines from the log (reports/congestion_log.txt), last ones:"
        tail -n 6 reports/congestion_log.txt | sed 's/^/  /'
    fi
    if [ "$status" -ne 0 ] || ! grep -q '^FLOW_RESULT: PASS' "$out"; then
        echo "[fpstudy] arrangement $arr FAILED (tool exit status $status); see ${WORK#"$GENASM_ROOT"/}/$out"
        failed="$failed $arr"
        continue
    fi
    if ! gf_need "$WORK/reports/summary.rpt"; then
        failed="$failed $arr"
        continue
    fi
    mkdir -p "$RESULTS"
    cp -f reports/floorplan.svg "$RESULTS/$arr.svg"
    {
        cat reports/summary.rpt
        echo ""
        echo "tool error lines in the log: $(wc -l < reports/log_errors.rpt)"
        echo "congestion lines from the Innovus log:"
        cat reports/congestion_log.txt
        if [ -s reports/place/congestion.rpt ]; then
            echo ""
            echo "report_congestion:"
            cat reports/place/congestion.rpt
        fi
    } > "$RESULTS/$arr.rpt"
    echo "[fpstudy] arrangement $arr done: results/$MS/floorplan_study/$arr.svg and $arr.rpt"
done

if [ -n "$failed" ]; then
    echo "[fpstudy] FAILED for:$failed"
    exit 1
fi
