#!/usr/bin/env bash
# flow/lec/run.sh -- logic equivalence checks with Conformal (M0 task L-8).
# Called by `make lec MS=<ms> DESIGN=<design>` through env/run_stage.sh.
#
# Two comparisons, each in its own directory under runs/$MS/lec/$DESIGN/:
#   rtl2syn    RTL vs. the synthesized netlist, with the dofile Genus wrote
#              (runs/$MS/syn/$DESIGN/outputs/rtl2syn.do). Genus splits it into two compares,
#              RTL vs. its intermediate netlist and intermediate vs. final.
#   syn2route  synthesized netlist (golden) vs. the routed netlist (revised), with
#              flow/lec/syn2route.do.
# COMPARE=rtl2syn or COMPARE=syn2route runs only one of them (default: both).
#
# A comparison passes only if every compare point is equivalent and nothing was left out
# (flow/lec/lec_result.py reads the Conformal log). The verdict lines are
#   LEC rtl2syn: PASS ...        LEC syn2route: PASS ...        LEC RESULT: PASS
# and the exit status is nonzero unless every requested comparison passed.

source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir lec
# Some Cadence modules on the server (IC251) set LD_PRELOAD to the system OpenSSL 3. That
# library crashes the Python 3.7 helper Conformal starts to read Genus's implementation
# information, and Conformal then only says "Cannot find implementation information for
# fv_map <top>v". Conformal needs nothing preloaded. Keep this as `unset`, not
# `env -u LD_PRELOAD lec ...`: `env` is not the system one in every account.
unset LD_PRELOAD
echo "[lec] $(command -v lec) $(lec -version 2> /dev/null | awk '/^Tool:/ {print $3; exit}')"
COMPARE="${COMPARE:-all}"
case "$COMPARE" in
    all | rtl2syn | syn2route) ;;
    *) echo "[lec] COMPARE must be rtl2syn, syn2route or all (got '$COMPARE')"; exit 2 ;;
esac

syn_dir="$GENASM_ROOT/runs/$MS/syn/$DESIGN"
pnr_dir="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
lec_dir="$WORK"
failed=0

# run_lec <name> <dofile> <number of compares in the dofile>
run_lec() {
    local name="$1" dofile="$2" compares="$3"
    rm -f lec.log lec.out
    lec -xl -nogui -dofile "$dofile" < /dev/null > lec.out 2>&1
    local status=$?
    if ! python3 -I "$GENASM_ROOT/flow/lec/lec_result.py" --name "$name" --compares "$compares" \
            --exit-status "$status" lec.log | tee "$lec_dir/reports/$name.rpt"; then
        grep -n -m5 -E '^// Error' lec.log 2> /dev/null | sed 's/^/  lec.log:/'
        echo "[lec] $name: see ${PWD#"$GENASM_ROOT"/}/lec.log"
        failed=1
    fi
}

if [ "$COMPARE" != syn2route ]; then
    gf_need "$syn_dir/outputs/$TOP.v" "$syn_dir/outputs/rtl2syn.do" || exit 1
    # Genus's dofile reads two "implementation information" files that the same Genus run
    # wrote next to it. Conformal's message when it cannot open them ("Cannot find
    # implementation information for fv_map <top>v") does not say why, so check them here.
    for f in "$syn_dir/fv/$TOP/fv_map.fv.json" "$syn_dir/fv/$TOP/${TOP}v.fv.json"; do
        if [ ! -s "$f" ] || [ ! -r "$f" ]; then
            echo "[lec] rtl2syn: ${f#"$GENASM_ROOT"/} is missing, empty or not readable:"
            ls -l "$f" 2>&1 | sed 's/^/  /'
            echo "[lec] These files come from the Genus run that wrote rtl2syn.do. Rerun"
            echo "[lec] 'make syn MS=$MS DESIGN=$DESIGN' in this clone (do not copy syn outputs"
            echo "[lec] from another clone without its fv/ directory), then rerun make lec."
            exit 1
        fi
    done
    mkdir -p "$lec_dir/rtl2syn"
    cd "$lec_dir/rtl2syn" || exit 1
    # The dofile refers to Genus's verification directory as ./fv and names its own log file.
    ln -sfn "$syn_dir/fv" fv
    sed "s|^set logfile .*|set logfile $PWD/lec.log|" "$syn_dir/outputs/rtl2syn.do" > rtl2syn.do
    run_lec rtl2syn rtl2syn.do 2
fi

if [ "$COMPARE" != rtl2syn ]; then
    gf_need "$syn_dir/outputs/$TOP.v" "$pnr_dir/outputs/$TOP.v" || exit 1
    mkdir -p "$lec_dir/syn2route"
    cd "$lec_dir/syn2route" || exit 1
    export LEC_GOLDEN="$syn_dir/outputs/$TOP.v"
    export LEC_REVISED="$pnr_dir/outputs/$TOP.v"
    export LEC_LOG="$PWD/lec.log"
    run_lec syn2route "$GENASM_ROOT/flow/lec/syn2route.do" 1
fi

cd "$lec_dir" || exit 1
if [ "$failed" -ne 0 ]; then
    echo "LEC RESULT: FAIL ($DESIGN)"
    exit 1
fi
echo "LEC RESULT: PASS ($DESIGN)"
