#!/usr/bin/env bash
# flow/gls/run.sh -- SDF-annotated gate-level simulation of the routed netlist (M0 task L-9).
# Called by `make gls MS=<ms> DESIGN=<design>` through env/run_stage.sh.
#
# Inputs (from Haseeb's flow, for $DESIGN with top module $TOP):
#   runs/$MS/pnr/$DESIGN/outputs/$TOP.v                       routed netlist
#   runs/$MS/sta/$DESIGN/outputs/$TOP.func_setup_ssm40.sdf.gz  slow corner, MAXIMUM delays
#   runs/$MS/sta/$DESIGN/outputs/$TOP.func_hold_ff125.sdf.gz   fast corner, MINIMUM delays
# Tests: the lines of verif/regress/gls.list for this design. Each is an RTL test directory
# (verif/unit/<test> or verif/chip/<test>); its testbench is reused unchanged and the RTL in
# its files.f (every line that contains /rtl/) is replaced by the netlist.
#
# Differences from RTL simulation (verif/run_sim.sh):
#   * standard cells with +define+NTC+RECREM (negative timing checks) and +neg_tchk;
#   * the SRAM model with its real timing (no TSMC_CM_UNIT_DELAY);
#   * delays and timing checks annotated from the SDF, on the DUT instance;
#   * timing checks off on the first-stage synchronizer flops (*_sync_q1_reg*), which sample
#     asynchronous signals by design (flow/gls/sync_flops.py).
#
# A run passes only if the testbench prints TEST PASSED, xrun reports no error, the SDF
# annotated without errors, and there is no timing violation while reset is released
# (flow/gls/gls_result.py; violations during reset are counted and listed, see there).
# SDF_SCALE=<factor> multiplies every annotated delay: values above 1 at the slow corner show
# how much margin the test has, and that the flow reports violations at all.
# ACTIVITY=1 also records the switching activity of the DUT for the power analysis (make
# power): for the tests marked `activity` in gls.list, at the first corner run, a SAIF file of
# the time the testbench holds tb.gls_activity at 1 (its representative workload). The file is
# runs/$MS/gls/$DESIGN/outputs/activity.saif; give it to the power flow with
#   make power MS=... DESIGN=... POWER_ACTIVITY=<that file> POWER_SCOPE=<DUT path with />
# A test marked `activity=<name>,<name>,...` records one file per name instead: the testbench
# sets the integer tb.gls_activity to 1 for the first name, 2 for the second and so on, and to
# 0 in between (m1_power: one file per workload, outputs/activity_<name>.saif).
# GLS_TEST=<test> runs that test only. A test marked `ondemand` in the last column of gls.list
# runs only when it is named this way (m1_power is an evaluation run, not part of sign-off).
# A test with a prep.sh (the M1 tests build their vectors with it) has it run first, in the run
# directory, with GLS=1 in the environment; M1_REGRESS_PER_RATE defaults to 4 here so that the
# random regression is short on the netlist.
# CORNER=setup_ssm40 or
# CORNER=hold_ff125 runs one corner only (default: both). WAVES=1 records waves.shm.
# Results: runs/$MS/gls/$DESIGN/<corner>/<test>/xrun.log and reports/summary.rpt
# (reports/summary_<test>.rpt with GLS_TEST).

source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir gls
gls_dir="$WORK"
netlist="$GENASM_ROOT/runs/$MS/pnr/$DESIGN/outputs/$TOP.v"
sta_out="$GENASM_ROOT/runs/$MS/sta/$DESIGN/outputs"
list="$GENASM_ROOT/verif/regress/gls.list"
CORNER="${CORNER:-all}"
WAVES="${WAVES:-0}"
ACTIVITY="${ACTIVITY:-0}"
GLS_TEST="${GLS_TEST:-}"
SDF_SCALE="${SDF_SCALE:-1.0}"   # multiplies every SDF delay; only for experiments (see header)

# corner name : SDF delay triplet to use
corners=()
case "$CORNER" in
    all)         corners=("setup_ssm40:MAXIMUM" "hold_ff125:MINIMUM") ;;
    setup_ssm40) corners=("setup_ssm40:MAXIMUM") ;;
    hold_ff125)  corners=("hold_ff125:MINIMUM") ;;
    *) echo "[gls] CORNER must be setup_ssm40, hold_ff125 or all (got '$CORNER')"; exit 2 ;;
esac

gf_need "$netlist" "$list" || exit 1
for c in "${corners[@]}"; do
    gf_need "$sta_out/$TOP.func_${c%%:*}.sdf.gz" || exit 1
done

# Tests for this design: "<design> <test> <DUT instance path> <reset expression>
# [activity[=names] | -] [ondemand]" per line of gls.list.
tests=()
scopes=()
resets=()
marks=()
while read -r design test scope reset mark when _; do
    case "$design" in ''|'#'*) continue ;; esac
    if [ -n "$GLS_TEST" ]; then
        [ "$test" = "$GLS_TEST" ] || continue
    elif [ "${when:-}" = ondemand ]; then
        continue
    fi
    if [ "$design" = "$DESIGN" ]; then
        tests+=("$test")
        scopes+=("$scope")
        resets+=("$reset")
        marks+=("${mark:-}")
    fi
done < "$list"
if [ "${#tests[@]}" -eq 0 ]; then
    echo "[gls] verif/regress/gls.list has no test${GLS_TEST:+ $GLS_TEST} for DESIGN=$DESIGN"
    exit 1
fi

pdk() { tclsh "$GENASM_ROOT/env/pdk_query.tcl" "$1"; }
is_chip="$(gf_query chip)" || exit 1

# A single-test run keeps its own summary, so that it does not replace the one of the full run.
summary="$gls_dir/reports/summary${GLS_TEST:+_$GLS_TEST}.rpt"
: > "$summary"
failed=0

# run_one <corner> <MAXIMUM|MINIMUM> <test> <scope>
run_one() {
    local corner="$1" mtm="$2" test="$3" scope="$4" reset="$5" record="$6"
    local test_dir="" k
    for k in unit chip; do
        [ -d "$GENASM_ROOT/verif/$k/$test" ] && test_dir="$GENASM_ROOT/verif/$k/$test"
    done
    if [ -z "$test_dir" ] || [ ! -f "$test_dir/files.f" ]; then
        echo "no test directory verif/unit/$test or verif/chip/$test with files.f"
        return 1
    fi

    local run="$gls_dir/$corner/$test"
    mkdir -p "$run"
    cd "$run" || return 1
    rm -f xrun.log sdf.log

    # The test's vectors, if it builds any.
    if [ -f "$test_dir/prep.sh" ]; then
        if ! GLS=1 M1_REGRESS_PER_RATE="${M1_REGRESS_PER_RATE:-4}" bash "$test_dir/prep.sh" > prep.log 2>&1; then
            tail -n 3 prep.log
            echo "prep.sh failed"
            return 1
        fi
    fi

    # The testbench's own files: files.f without the RTL.
    grep -v '/rtl/' "$test_dir/files.f" > tb.f

    cat > sdf.cmd <<SDF
COMPILED_SDF_FILE = "$sta_out/$TOP.func_$corner.sdf.gz",
SCOPE = $scope,
MTM_CONTROL = "$mtm",
SCALE_FACTORS = "$SDF_SCALE:$SDF_SCALE:$SDF_SCALE",
SCALE_TYPE = "FROM_MTM",
LOG_FILE = "sdf.log";
SDF

    python3 -I "$GENASM_ROOT/flow/gls/sync_flops.py" "$netlist" "$TOP" "$scope" > sync.tfile || return 1

    local args=(-64bit -sv -timescale 1ns/1ps -access +rwc -nocopyright -l xrun.log
                +define+NTC+RECREM +define+GLS "+define+GLS_RST=$reset"
                "$(pdk sram_v)" "$(pdk stdcell_v)")
    if [ "$is_chip" = 1 ]; then
        args+=("$(pdk io_v)" "$(pdk pll_v)")
    fi
    args+=("$netlist" -f tb.f "$GENASM_ROOT/flow/gls/gls_reset_mon.sv" -top tb -top gls_reset_mon
           -sdf_cmd_file sdf.cmd +neg_tchk -tfile sync.tfile)
    if [ "$WAVES" = 1 ]; then
        args+=(+define+WAVES)
    fi
    rm -f activity*.saif
    local files=() w=0 f
    if [ -n "$record" ]; then
        # One SAIF of the DUT per window: window i is the time tb.gls_activity is i.
        IFS=',' read -r -a files <<< "$record"
        : > activity.tcl
        for f in "${files[@]}"; do
            w=$((w + 1))
            echo "stop -create -name act_on$w -condition {#tb.gls_activity == $w} -continue -execute {dumpsaif -scope $scope -hierarchy -internal -output $f.saif -overwrite; puts \"GLS_ACTIVITY start $f [time]\"}" >> activity.tcl
        done
        echo "stop -create -name act_off -condition {#tb.gls_activity == 0} -continue -execute {dumpsaif -end; puts \"GLS_ACTIVITY end [time]\"}" >> activity.tcl
        echo "run" >> activity.tcl
        args+=(-input activity.tcl)
    fi
    if [ -f "$test_dir/xrun.args" ]; then
        local line
        while IFS= read -r line; do
            case "$line" in ''|'#'*) continue ;; esac
            args+=("$line")
        done < "$test_dir/xrun.args"
    fi

    xrun "${args[@]}" > xrun.stdout 2>&1
    local status=$?

    if [ ! -f xrun.log ]; then
        tail -n 5 xrun.stdout
        echo "xrun did not start"
        return 1
    fi
    local detail
    if ! detail="$(python3 -I "$GENASM_ROOT/flow/gls/gls_result.py" --exit-status "$status" xrun.log)"; then
        echo "$detail" | paste -sd ';' -
        return 1
    fi
    if [ -n "$record" ]; then
        mkdir -p "$gls_dir/outputs"
        for f in "${files[@]}"; do
            if [ ! -s "$f.saif" ] || ! grep -q "^GLS_ACTIVITY start $f " xrun.log; then
                echo "$detail; but no activity was recorded for $f (does the testbench drive tb.gls_activity?)"
                return 1
            fi
            cp "$f.saif" "$gls_dir/outputs/$f.saif"
        done
        if [ "$(grep -c '^GLS_ACTIVITY end' xrun.log)" -lt "${#files[@]}" ]; then
            echo "$detail; but an activity window did not end (does the testbench set tb.gls_activity back to 0?)"
            return 1
        fi
        detail="$detail; activity recorded (${#files[@]} file(s))"
    fi
    echo "$detail; $(grep -c -E '^PATH ' sync.tfile) synchronizer flop(s) without timing checks"
    return 0
}

first_corner=1
for c in "${corners[@]}"; do
    corner="${c%%:*}"
    mtm="${c##*:}"
    for i in "${!tests[@]}"; do
        test="${tests[$i]}"
        # record: the activity files of this run, without .saif, separated by commas
        record=""
        if [ "$ACTIVITY" = 1 ] && [ "$first_corner" = 1 ]; then
            case "${marks[$i]}" in
                activity)   record="activity" ;;
                activity=*) record="activity_$(echo "${marks[$i]#activity=}" | sed 's/,/,activity_/g')" ;;
            esac
            if [ -n "$record" ]; then
                activity_scope="${scopes[$i]}"
                activity_files="${activity_files:+$activity_files,}$record"
            fi
        fi
        if detail="$(run_one "$corner" "$mtm" "$test" "${scopes[$i]}" "${resets[$i]}" "$record")"; then
            line="GLS $corner $test: PASS ($detail)"
        else
            line="GLS $corner $test: FAIL ($(echo "$detail" | tail -n 1)); see runs/$MS/gls/$DESIGN/$corner/$test/xrun.log"
            failed=1
        fi
        echo "$line" | tee -a "$summary"
    done
    first_corner=0
done

cd "$gls_dir" || exit 1
if [ "$failed" -ne 0 ]; then
    echo "GLS RESULT: FAIL ($DESIGN)" | tee -a "$summary"
    exit 1
fi
if [ "$ACTIVITY" = 1 ]; then
    if [ -n "${activity_files:-}" ]; then
        IFS=',' read -r -a recorded <<< "$activity_files"
        for f in "${recorded[@]}"; do
            echo "GLS activity: runs/$MS/gls/$DESIGN/outputs/$f.saif, scope ${activity_scope//./\/}" | tee -a "$summary"
            echo "  make power MS=$MS DESIGN=$DESIGN POWER_ACTIVITY=$gls_dir/outputs/$f.saif POWER_SCOPE=${activity_scope//./\/}"
        done
    else
        echo "[gls] ACTIVITY=1, but no test of $DESIGN is marked 'activity' in gls.list" | tee -a "$summary"
        exit 1
    fi
fi
echo "GLS RESULT: PASS ($DESIGN)" | tee -a "$summary"
