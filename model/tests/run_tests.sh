#!/usr/bin/env bash
# model/tests/run_tests.sh <bindir> -- model self-checks, run by `make model-test`.
#
# Each check prints one "ok"/"FAIL" line. Exit status is nonzero if any check fails.
# Later checks (dump tool equivalence, paper examples) register themselves at the bottom.

set -u
bin="${1:?usage: run_tests.sh <bindir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
golden="$here/golden"
fail=0

ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

# check_output <name> <golden file> <command...>
# Compares the command's stdout, minus the run-dependent "Time spent" line, with the golden file.
check_output() {
    local name="$1" want="$2"; shift 2
    local got
    if [ ! -f "$want" ]; then bad "$name: golden file $want missing"; return; fi
    if ! got="$("$@" 2>&1)"; then bad "$name: command exited nonzero"; return; fi
    if diff <(printf '%s\n' "$got" | grep -v '^Time spent') "$want" >/dev/null; then
        ok "$name"
    else
        bad "$name: output differs from ${want#"$here"/}"
        diff <(printf '%s\n' "$got" | grep -v '^Time spent') "$want" | sed 's/^/        /'
    fi
}

echo "Upstream reference programs (hard-coded main):"
for prog in genasm_aligner genasm_aligner_withDQ genasm_filter; do
    if [ -x "$bin/ref_$prog" ]; then
        check_output "ref_$prog" "$golden/ref_$prog.txt" "$bin/ref_$prog"
    else
        bad "ref_$prog: $bin/ref_$prog not built (run 'make model')"
    fi
done

# Further suites: each is a script in this directory that takes <bindir> and exits nonzero on failure.
for suite in "$here"/suite_*.sh; do
    [ -e "$suite" ] || continue
    if ! bash "$suite" "$bin"; then fail=1; fi
done

if [ "$fail" -eq 0 ]; then echo "model-test: PASS"; else echo "model-test: FAIL"; fi
exit "$fail"
