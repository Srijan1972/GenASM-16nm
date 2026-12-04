#!/usr/bin/env bash
# verif/run_sim.sh -- run one RTL test in Xcelium. Called by `make sim TEST=<name>` (through
# env/run_stage.sh) and by verif/regress/run_regress.sh.
#
# A test is a directory verif/unit/<name>/ or verif/chip/<name>/ with
#   files.f     xrun file list (paths start with $GENASM_ROOT); the top module is `tb`
#   tb_*.sv     the testbench; it must print "TEST PASSED" or "TEST FAILED" (genasm_tb_pkg::tb_finish).
#               A variant of a test (e.g. sram_wrap_behav) lists another test's testbench in files.f
#   prep.sh     optional: runs first, in the run directory (e.g. to generate vectors)
#   xrun.args   optional: extra xrun arguments, one per line
# It runs in runs/$MS/sim/<name>/; the log is xrun.log there. WAVES=1 records waves.shm.
# Exit status: 0 only if the log has "TEST PASSED", no "TEST FAILED" and xrun reported no error.

set -u -o pipefail
: "${GENASM_ROOT:?GENASM_ROOT not set; source env/setup.sh first}"
MS="${MS:-m0}"
WAVES="${WAVES:-0}"
if [ -z "${TEST:-}" ]; then
    echo "run_sim: no test given. Usage: make sim TEST=<name>   Tests:"
    ls -d "$GENASM_ROOT"/verif/unit/*/ "$GENASM_ROOT"/verif/chip/*/ 2> /dev/null | sed "s|^$GENASM_ROOT/verif/||; s|/\$||; s|^|  |"
    exit 2
fi

test_dir=""
kind=""
for k in unit chip; do
    if [ -d "$GENASM_ROOT/verif/$k/$TEST" ]; then
        test_dir="$GENASM_ROOT/verif/$k/$TEST"
        kind="$k"
        break
    fi
done
if [ -z "$test_dir" ]; then
    echo "run_sim: no test '$TEST' in verif/unit/ or verif/chip/"
    exit 2
fi
if [ ! -f "$test_dir/files.f" ]; then
    echo "run_sim: ${test_dir#"$GENASM_ROOT"/} needs files.f"
    exit 2
fi

run_dir="$GENASM_ROOT/runs/$MS/sim/$TEST"
mkdir -p "$run_dir"
cd "$run_dir" || exit 1
rm -f xrun.log

if [ -f "$test_dir/prep.sh" ]; then
    if ! bash "$test_dir/prep.sh" > prep.log 2>&1; then
        cat prep.log
        echo "run_sim: $TEST: prep.sh failed (${run_dir#"$GENASM_ROOT"/}/prep.log)"
        exit 1
    fi
fi

pdk() { tclsh "$GENASM_ROOT/env/pdk_query.tcl" "$1"; }

# TSMC simulation models: the SRAM for every test (the RTL wrappers instantiate the real
# macro, decision D-006); standard cells, pads and PLL for chip-level tests.
args=(-64bit -sv -timescale 1ns/1ps -access +rwc -nocopyright -l xrun.log
      +define+TSMC_CM_UNIT_DELAY+TSMC_CM_NO_WARNING
      "$(pdk sram_v)")
if [ "$kind" = chip ]; then
    args+=("$(pdk stdcell_v)" "$(pdk io_v)" "$(pdk pll_v)")
fi
if [ "$WAVES" = 1 ]; then
    args+=(+define+WAVES)
fi
if [ -f "$test_dir/xrun.args" ]; then
    while IFS= read -r line; do
        case "$line" in ''|'#'*) continue ;; esac
        args+=("$line")
    done < "$test_dir/xrun.args"
fi
args+=(-f "$test_dir/files.f" -top tb)

xrun "${args[@]}" > xrun.stdout 2>&1
xrun_status=$?

where="${run_dir#"$GENASM_ROOT"/}/xrun.log"
if [ ! -f xrun.log ]; then
    cat xrun.stdout
    echo "run_sim: $TEST: FAILED (xrun did not start)"
    exit 1
fi
grep -E '^(ERROR|[0-9]+ checks, )' xrun.log | head -30
if [ "$xrun_status" -ne 0 ] || grep -q -E '^xm[a-z]*: \*[EF],|^xrun: \*[EF],' xrun.log; then
    grep -E '\*[EF],' xrun.log | head -10
    echo "run_sim: $TEST: FAILED (xrun error, exit $xrun_status; see $where)"
    exit 1
fi
if grep -q '^TEST FAILED$' xrun.log || ! grep -q '^TEST PASSED$' xrun.log; then
    echo "run_sim: $TEST: FAILED (see $where)"
    exit 1
fi
echo "run_sim: $TEST: PASSED"
