#!/usr/bin/env bash
# model/tests/suite_40_oracle.sh <bindir> -- the models' edit distances against an oracle that
# is not GenASM: tools/edit_dp, textbook dynamic programming (the cross-check the execution
# plan assigns to Edlib in M1; Edlib is not installed on the server).
#
# suite_10 shows that the dump tools equal upstream. This suite shows that what they compute is
# the edit distance: the whole pattern against the best prefix of the text.
#   filter   genasm_filter_dump must equal the oracle on every pair: the same distance when it
#            is <= k, "no match" when it is not.
#   window0  the aligner's DC, first window, for patterns up to 64 bases (the other candidate
#            for the M1 filter chip, docs/spec/dump_format.md section 6.2). It must equal the
#            oracle when the text is longer than the pattern needs. When the text ends first it
#            may report more errors or no hit, never fewer; those cases are counted.

set -u
bin="${1:?usage: suite_40_oracle.sh <bindir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tools="$here/../tools"
work="$(dirname "$bin")/test/oracle"
fail=0

ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

rm -rf "$work"
mkdir -p "$work"

# gen <file> <pairs per rate> <length range> <slack> <seed> [extra gen_pairs.py options]
# One block of pairs per error rate 0%, 1%, ... 15%.
gen() {
    local file="$1" per_rate="$2" len="$3" slack="$4" seed="$5" rate
    shift 5
    : > "$file"
    for rate in $(seq 0 15); do
        python3 -I "$tools/gen_pairs.py" --count "$per_rate" --first $((rate * per_rate)) \
            --len "$len" --error "0.$(printf '%02d' "$rate")" --slack "$slack" \
            --seed "$seed" --prefix "e${rate}_" "$@" >> "$file" || return 1
    done
}

# filter <name> <pairs per rate> <length range> <slack> <seed> [gen options]
filter() {
    local name="$1" d="$work/$1"
    shift
    mkdir -p "$d"
    if ! gen "$d/pairs.tsv" "$@"; then bad "$name: gen_pairs.py failed"; return; fi
    if ! "$bin/edit_dp" --pairs "$d/pairs.tsv" > "$d/oracle.tsv"; then bad "$name: edit_dp failed"; return; fi
    if ! "$bin/genasm_filter_dump" --pairs "$d/pairs.tsv" --ref-out "$d/filter.out" 2> "$d/filter.log"; then
        bad "$name: genasm_filter_dump failed (see $d/filter.log)"; return
    fi
    local out
    if out="$(python3 -I "$here/check_oracle.py" filter "$d/pairs.tsv" "$d/oracle.tsv" "$d/filter.out")"; then
        ok "$name: $(echo "$out" | head -1)"
    else
        bad "$name: $out"
    fi
}

# window0 <name> <exact: 1|0> <pairs per rate> <length range> <slack> <seed> [gen options]
window0() {
    local name="$1" exact="$2" d="$work/$1"
    shift 2
    mkdir -p "$d/dumps"
    if ! gen "$d/pairs.tsv" "$@"; then bad "$name: gen_pairs.py failed"; return; fi
    if ! "$bin/edit_dp" --pairs "$d/pairs.tsv" > "$d/oracle.tsv"; then bad "$name: edit_dp failed"; return; fi
    if ! "$bin/genasm_dump" --pairs "$d/pairs.tsv" --level 1 --out "$d/dumps" 2> "$d/dump.log"; then
        bad "$name: genasm_dump failed (see $d/dump.log)"; return
    fi
    local out flag=""
    [ "$exact" = 1 ] && flag="--text-covers-pattern"
    if out="$(python3 -I "$here/check_oracle.py" window0 "$d/pairs.tsv" "$d/oracle.tsv" "$d/dumps" $flag)"; then
        ok "$name: $out"
    else
        bad "$name: $out"
    fi
}

echo "Edit distance against the dynamic-programming oracle:"
#       name                per rate  length  slack  seed  options
filter  filter_short         150      20:64    64    401
filter  filter_text_ends     150      20:64     0    402
filter  filter_100bp         100      100      64    403
filter  filter_250bp          50      250      64    404
filter  filter_k3            150      20:64    64    405   -k 3
filter  filter_k_large       100      20:64     8    406   -k 40
window0 window0_short     1  150      20:64    64    411
window0 window0_near_64   1  150      58:64    64    412
window0 window0_text_ends 0  150      20:64     0    413

exit "$fail"
