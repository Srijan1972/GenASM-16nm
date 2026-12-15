#!/usr/bin/env bash
# baselines/cpu/run_edlib.sh -- builds Edlib and runs the CPU baseline of the M3 evaluation
# (task L3-1) in a fresh clone:
#
#   source env/setup.sh
#   bash baselines/cpu/run_edlib.sh [output CSV, default runs/baselines/edlib/edlib.csv]
#
# 1. Build. Edlib is cloned at the release tag below into runs/baselines/edlib/src (no cmake:
#    edlib.cpp is compiled with the driver, g++ -O3).
# 2. Correctness. On every FILTER pair of the M1 regression (m1_dc_regress/prep.sh, 60 per
#    rate), the M1 corner cases (gen_m1_corners.py) and the D-015 workloads, Edlib's distance
#    in SHW mode with the pair's k (-1 above k) must equal the C model's result
#    (genasm_filter_dump: the distance, or "no match"). From the same comparison: the filter's
#    false accepts and false rejects with Edlib as ground truth.
# 3. Throughput per workload and per error rate: one process pinned to a core, then 12 and 32
#    processes on 12 and 32 different cores of one socket, each running the whole set
#    (edlib_bench.cpp: sets repeated for at least 1 s, median of 5).
#
# CPU power cannot be measured here (the RAPL counters are readable by root only). est_w is
# an estimate: the processor's TDP divided by its cores, times the processes. Xeon Gold 6338N:
# 185 W, 32 cores (Intel's specification); set CPU_TDP_W and CPU_CORES for another machine.
#
# Sizes: EDLIB_PER_RATE pairs per error rate for S70 and L80 (default 2000),
# EDLIB_PER_RATE_T16K for T16K (default 20). The pairs are those of
# verif/chip/m1_power/workloads.sh: the chip test runs the first 100 (2 for T16K) of each rate.
set -eu -o pipefail
: "${GENASM_ROOT:?GENASM_ROOT not set; source env/setup.sh first}"
EDLIB_TAG="v1.2.7"
EDLIB_URL="https://github.com/Martinsos/edlib"
per_rate="${EDLIB_PER_RATE:-2000}"
per_rate_t16k="${EDLIB_PER_RATE_T16K:-20}"
tdp_w="${CPU_TDP_W:-185}"
tdp_cores="${CPU_CORES:-32}"
proc_counts="${EDLIB_PROCS:-1 12 32}"

here="$GENASM_ROOT/baselines/cpu"
work="$GENASM_ROOT/runs/baselines/edlib"
csv="${1:-$work/edlib.csv}"
bin="$GENASM_ROOT/runs/model/bin"
tools="$GENASM_ROOT/model/tools"
mkdir -p "$work"
cd "$work"

# ---- 1. build
if [ ! -f src/edlib/src/edlib.cpp ]; then
    rm -rf src
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$EDLIB_TAG" "$EDLIB_URL" src
fi
edlib_commit="$(git -C src rev-parse HEAD)"
g++ -O3 -std=c++11 -I src/edlib/include "$here/edlib_bench.cpp" src/edlib/src/edlib.cpp -o edlib_bench
make --no-print-directory -C "$GENASM_ROOT/model" > model_build.log 2>&1 || { cat model_build.log; exit 1; }
echo "Edlib $EDLIB_TAG ($edlib_commit), $(g++ --version | head -n 1)"

# ---- 2. pairs, the model's results, Edlib's distances
rm -rf pairs check
mkdir -p pairs check regress
bash "$GENASM_ROOT/verif/chip/m1_power/workloads.sh" pairs "$per_rate" "$per_rate_t16k"
( cd regress && bash "$GENASM_ROOT/verif/chip/m1_dc_regress/prep.sh" > prep.log 2>&1 ) || { cat regress/prep.log; exit 1; }
cp regress/filter_m1.tsv pairs/m1_regress.tsv
python3 -I "$tools/gen_m1_corners.py" --filter check/corners_all.tsv --window check/corners_window.tsv > /dev/null
grep -v '^#' check/corners_all.tsv | awk -F'\t' 'length($3) <= 64' > pairs/m1_corners.tsv

# model_results <pair file> <output>: "id <tab> ed", ed = -1 for "no match"
model_results() {
    local id text pattern k
    while IFS=$'\t' read -r id text pattern k _; do
        "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --level 0 --name "$id" \
            | awk -v id="$id" '$1 == "RESULT" { ed = -1; if ($2 == "status=ok") { sub("ed=", "", $3); ed = $3 }; print id "\t" ed; n++ }
                               END { if (n != 1) exit 1 }'
    done < "$1" > "$2"
}

declare -A agree_of
fail=0
for set in m1_regress m1_corners S70 L80 T16K; do
    model_results "pairs/$set.tsv" "check/$set.model.tsv"
    ./edlib_bench --pairs "pairs/$set.tsv" --dist "check/$set.edlib.tsv" --min-seconds 0 --runs 1 > /dev/null
    if out="$(python3 -I "$here/edlib_check.py" "pairs/$set.tsv" "check/$set.model.tsv" "check/$set.edlib.tsv")"; then
        echo "$set: $(echo "$out" | head -n 1)"
    else
        echo "$set: MISMATCH $out"
        fail=1
    fi
    agree_of[$set]="$(echo "$out" | head -n 1)"
done

# ---- 3. throughput
# CPUs to pin to: one per physical core, all on socket 0.
mapfile -t core_cpus < <(lscpu -p=CPU,CORE,SOCKET | awk -F, '!/^#/ && $3 == 0 && !seen[$2]++ { print $1 }')
host="$(hostname -s)"
cpu_model="$(lscpu | sed -n 's/^Model name: *//p' | head -n 1)"

field() { echo "$1" | tr ' ' '\n' | sed -n "s/^$2=//p"; }

{
    echo "# Edlib $EDLIB_TAG ($edlib_commit), SHW mode, distance only, k of the workload; g++ -O3."
    echo "# Host $host: $cpu_model. est_w = processes x $tdp_w W / $tdp_cores cores (TDP, not measured)."
    echo "# Pairs: verif/chip/m1_power/workloads.sh $per_rate $per_rate_t16k; m1_regress and m1_corners are the M1 FILTER sets (correctness only)."
    echo "# agree .. false_reject: the C model against Edlib on the pairs of the row (Edlib is the ground truth)."
    echo "workload,error_rate_pct,pairs,processes,seconds_per_pass,tasks_per_s,est_w,tasks_per_j,agree,accept,false_accept,false_reject,load_1min"
} > "$csv"

for set in m1_regress m1_corners; do
    a="${agree_of[$set]}"
    echo "$set,all,$(field "$a" pairs),,,,,,$(field "$a" agree),$(field "$a" accept),$(field "$a" false_accept),$(field "$a" false_reject)," >> "$csv"
done

for set in S70 L80 T16K; do
    for rate in all 00 02 05 10 15; do
        if [ "$rate" = all ]; then
            cp "pairs/$set.tsv" check/timed.tsv
        else
            grep "^${set}_e${rate}_" "pairs/$set.tsv" > check/timed.tsv
        fi
        for f in model edlib; do
            awk -F'\t' 'NR == FNR { want[$1] = 1; next } $1 in want' check/timed.tsv "check/$set.$f.tsv" > "check/timed.$f.tsv"
        done
        a="$(python3 -I "$here/edlib_check.py" check/timed.tsv check/timed.model.tsv check/timed.edlib.tsv | head -n 1)" || true
        for procs in $proc_counts; do
            if [ "$rate" != all ] && [ "$procs" != 1 ]; then continue; fi
            cpus="$(IFS=,; echo "${core_cpus[*]:0:$procs}")"
            load="$(cut -d' ' -f1 /proc/loadavg)"
            t="$(./edlib_bench --pairs check/timed.tsv --cpus "$cpus")"
            rate_s="$(field "$t" tasks_per_s)"
            est_w="$(awk -v p="$procs" -v w="$tdp_w" -v c="$tdp_cores" 'BEGIN { printf "%.2f", p * w / c }')"
            per_j="$(awk -v r="$rate_s" -v w="$est_w" 'BEGIN { printf "%.6g", r / w }')"
            rate_name="$rate"; [ "$rate" = all ] || rate_name="$((10#$rate))"
            echo "$set,$rate_name,$(field "$t" pairs),$procs,$(field "$t" seconds_per_pass),$rate_s,$est_w,$per_j,$(field "$a" agree),$(field "$a" accept),$(field "$a" false_accept),$(field "$a" false_reject),$load" >> "$csv"
        done
    done
done

echo "wrote ${csv#"$GENASM_ROOT"/}"
if [ "$fail" -ne 0 ]; then
    echo "EDLIB RESULT: FAIL (Edlib and the model disagree)"
    exit 1
fi
echo "EDLIB RESULT: PASS"
