#!/usr/bin/env bash
# verif/chip/m1_power/workloads.sh -- writes the D-015 workloads (docs/milestones/M3.md) as
# pair files: <out dir>/S70.tsv, L80.tsv and T16K.tsv, in the format of gen_pairs.py
# (id, text, pattern, k, seed).
#
#   bash workloads.sh <out dir> [pairs per error rate, S70 and L80] [pairs per error rate, T16K]
#
#   name   m    n      k    use case
#   S70    64   70     6    short-read filter: only the bases that can change the result
#   L80    64   80     16   one 64-base window of a long read at 10 to 15 % error
#   T16K   64   16384  6    the longest text the chip takes
#
# Every workload has the same number of pairs at the error rates 0, 2, 5, 10 and 15 %, from
# gen_pairs.py with fixed seeds, so every clone gets the same pairs. gen_pairs.py changes the
# pattern's length when it inserts or deletes bases; only pairs whose pattern has exactly 64
# bases are kept (the first ones of each rate), so m is the same for every task and the load
# time is the one of the throughput model. The text is the 64-base reference segment followed
# by n - 64 random bases. k is fixed per workload: at the higher rates part of the pairs have
# more than k errors and are rejected by the filter, as in a real filter workload.
#
# Used by prep.sh (the chip test) and by baselines/cpu/run_edlib.sh (the CPU baseline), which
# asks for more pairs.
set -eu
out="${1:?usage: workloads.sh <out dir> [per rate] [per rate, T16K]}"
per_rate="${2:-100}"
per_rate_t16k="${3:-2}"
tools="$GENASM_ROOT/model/tools"
mkdir -p "$out"

# workload <name> <n> <k> <seed> <pairs per rate>
workload() {
    local name="$1" n="$2" k="$3" seed="$4" count="$5" rate idx=0
    : > "$out/$name.tsv"
    for rate in 00 02 05 10 15; do
        # 16 candidates per pair kept: at 15 % about one pattern in five has 64 bases.
        python3 -I "$tools/gen_pairs.py" --count $((count * 16)) --first $((idx * 100000)) --len 64 \
            --slack $((n - 64)) --error "0.$rate" -k "$k" --seed "$seed" --prefix "${name}_e${rate}_" \
            | awk -F'\t' -v want="$count" -v n="$n" '
                /^#/ { next }
                length($3) == 64 && kept < want { if (length($2) != n) exit 1; print; kept++ }
                END { if (kept != want) exit 1 }' >> "$out/$name.tsv"
        idx=$((idx + 1))
    done
}

workload S70  70    6  8100 "$per_rate"
workload L80  80    16 8200 "$per_rate"
workload T16K 16384 6  8300 "$per_rate_t16k"
