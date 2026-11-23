#!/usr/bin/env bash
# model/tests/suite_10_equivalence.sh <bindir> -- the dump tools against unmodified upstream.
#
# Random pairs at error rates 0..15% go through genasm_dump and through tools/ref_cli (the
# upstream aligner behind a command line); the outputs must be identical. Cases on which
# upstream has undefined behavior (genasm_dump --undef-out) are left out and counted.
# The filter is compared the same way with genasm_filter_dump and tools/ref_filter_cli.

set -u
bin="${1:?usage: suite_10_equivalence.sh <bindir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tools="$here/../tools"
work="$(dirname "$bin")/test/equivalence"
fail=0

ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

rm -rf "$work"
mkdir -p "$work"

# gen <file> <pairs per rate> <length range> <base seed>
# One block of pairs per error rate 0%, 1%, ... 15%.
gen() {
    local file="$1" per_rate="$2" len="$3" seed="$4" rate
    : > "$file"
    for rate in $(seq 0 15); do
        python3 -I "$tools/gen_pairs.py" --count "$per_rate" --first $((rate * per_rate)) \
            --len "$len" --error "0.$(printf '%02d' "$rate")" --slack 64 \
            --seed "$seed" --prefix "e${rate}_" >> "$file" || return 1
    done
}

# aligner <name> <W> <O> <pairs per rate> <length range> <seed> <minimum compared>
aligner() {
    local name="$1" W="$2" O="$3" per_rate="$4" len="$5" seed="$6" min="$7"
    local d="$work/$name"
    mkdir -p "$d"
    if ! gen "$d/pairs.tsv" "$per_rate" "$len" "$seed"; then bad "$name: gen_pairs.py failed"; return; fi

    if ! "$bin/genasm_dump" --pairs "$d/pairs.tsv" -W "$W" -O "$O" --level 0 \
            --ref-out "$d/dump.out" --undef-out "$d/undefined.tsv" 2> "$d/dump.log"; then
        bad "$name: genasm_dump failed (see $d/dump.log)"; return
    fi
    # Upstream must not see the cases it does not define: it may crash or never return.
    awk -F'\t' -v undef="$d/undefined.tsv" '
        BEGIN { while ((getline line < undef) > 0) { split(line, f, "\t"); skip[f[1]] = 1 } }
        !($1 in skip)' "$d/pairs.tsv" > "$d/defined.tsv"
    if ! timeout 600 "$bin/ref_cli" --pairs "$d/defined.tsv" -W "$W" -O "$O" > "$d/ref.out" 2> "$d/ref.log"; then
        bad "$name: ref_cli failed or timed out (see $d/ref.log)"; return
    fi

    local total compared undefined found
    total=$(grep -vc '^#' "$d/pairs.tsv")
    compared=$(grep -c '^@ ' "$d/ref.out")
    undefined=$(wc -l < "$d/undefined.tsv")
    found=$(grep -c '^ED:' "$d/ref.out")
    if ! cmp -s "$d/dump.out" "$d/ref.out"; then
        bad "$name: genasm_dump differs from upstream (diff $d/dump.out $d/ref.out)"
        diff "$d/dump.out" "$d/ref.out" | head -8 | sed 's/^/        /'
    elif [ "$compared" -lt "$min" ]; then
        bad "$name: only $compared of $total pairs compared (need $min); $undefined undefined in upstream"
    else
        ok "$name: W=$W O=$O, $compared pairs identical to upstream ($found aligned, $((compared - found)) without alignment; $undefined of $total left out as undefined in upstream)"
    fi
}

# filter <name> <pairs per rate> <length range> <seed>
filter() {
    local name="$1" per_rate="$2" len="$3" seed="$4"
    local d="$work/$name"
    mkdir -p "$d"
    if ! gen "$d/pairs.tsv" "$per_rate" "$len" "$seed"; then bad "$name: gen_pairs.py failed"; return; fi
    if ! "$bin/genasm_filter_dump" --pairs "$d/pairs.tsv" --ref-out "$d/dump.out" 2> "$d/dump.log"; then
        bad "$name: genasm_filter_dump failed (see $d/dump.log)"; return
    fi
    if ! timeout 600 "$bin/ref_filter_cli" --pairs "$d/pairs.tsv" > "$d/ref.out" 2> "$d/ref.log"; then
        bad "$name: ref_filter_cli failed or timed out (see $d/ref.log)"; return
    fi
    local total
    total=$(grep -c '^@ ' "$d/ref.out")
    if cmp -s "$d/dump.out" "$d/ref.out"; then
        ok "$name: $total pairs identical to upstream"
    else
        bad "$name: genasm_filter_dump differs from upstream (diff $d/dump.out $d/ref.out)"
        diff "$d/dump.out" "$d/ref.out" | head -8 | sed 's/^/        /'
    fi
}

echo "Dump tools against upstream (random pairs, error rates 0..15%):"
#        name            W   O   per-rate  length   seed   min compared
aligner  aligner_w64     64  24  625       50:300   1000   10000
aligner  aligner_w20     20  10  125       50:300   2000   1900
aligner  aligner_w150    150 50  125       50:400   3000   1900
#        name            per-rate  length   seed
filter   filter          625       20:300   4000

exit "$fail"
