#!/usr/bin/env bash
# verif/regress/run_regress.sh -- run every test of a regression list. Called by
# `make regress SUITE=<suite>` (through env/run_stage.sh).
#
# verif/regress/<suite>.list has one test name per line ('#' starts a comment). Every test
# runs through verif/run_sim.sh; its output goes to runs/$MS/sim/<test>/. All tests run even
# if one fails. Exit status is nonzero if any test fails or the list is empty.

set -u
: "${GENASM_ROOT:?GENASM_ROOT not set; source env/setup.sh first}"
SUITE="${SUITE:-unit}"
list="$GENASM_ROOT/verif/regress/$SUITE.list"

if [ ! -f "$list" ]; then
    echo "run_regress: no list verif/regress/$SUITE.list"
    exit 2
fi

passed=()
failed=()
while IFS= read -r line; do
    name="${line%%#*}"
    name="$(echo "$name" | tr -d '[:space:]')"
    [ -n "$name" ] || continue
    echo "---- $name"
    if TEST="$name" bash "$GENASM_ROOT/verif/run_sim.sh"; then
        passed+=("$name")
    else
        failed+=("$name")
    fi
done < "$list"

total=$(( ${#passed[@]} + ${#failed[@]} ))
echo "----"
echo "regress $SUITE: ${#passed[@]} of $total passed"
for name in ${failed[@]+"${failed[@]}"}; do
    echo "  FAILED  $name"
done
if [ "$total" -eq 0 ]; then
    echo "regress $SUITE: the list is empty"
    exit 1
fi
[ "${#failed[@]}" -eq 0 ]
