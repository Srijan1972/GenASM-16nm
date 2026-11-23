#!/usr/bin/env bash
# model/tests/suite_30_tools.sh <bindir> -- the model tools (model/tools/*.py).
#
#   check_dump.py  full dumps of random pairs are re-derived by an independent Python
#                  implementation: every DC bitvector, every traceback step, the result.
#   dump2hex.py    converts those dumps; the file sizes must match the record counts.
#   gen_pairs.py   the same seed gives the same file.
#   gen_params.py  a changed package value shows up in the header.

set -u
bin="${1:?usage: suite_30_tools.sh <bindir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tools="$here/../tools"
work="$(dirname "$bin")/test/tools"
fail=0

ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

rm -rf "$work"
mkdir -p "$work/filter"

echo "Model tools:"

# ---------------------------------------------------------------- check_dump.py
python3 -I "$tools/gen_pairs.py" --count 150 --len 30:300 --error 0.10 --seed 500 --prefix a --out "$work/a.tsv" &&
python3 -I "$tools/gen_pairs.py" --count 30 --len 100:300 --error 0.10 --seed 600 --prefix b --out "$work/b.tsv" &&
python3 -I "$tools/gen_pairs.py" --count 40 --len 20:200 --error 0.10 --seed 700 --prefix f --out "$work/f.tsv" ||
    bad "gen_pairs.py failed"

"$bin/genasm_dump" --pairs "$work/a.tsv" --out "$work/w64" 2> /dev/null || bad "genasm_dump (W=64) failed"
"$bin/genasm_dump" --pairs "$work/b.tsv" -W 150 -O 50 --out "$work/w150" 2> /dev/null || bad "genasm_dump (W=150) failed"
while IFS=$'\t' read -r id text pattern k _; do
    case "$id" in '#'*) continue ;; esac
    "$bin/genasm_filter_dump" --text "$text" --pattern "$pattern" -k "$k" --name "$id" --out "$work/filter/$id.dump" ||
        bad "genasm_filter_dump failed on $id"
done < "$work/f.tsv"

if python3 -I "$tools/check_dump.py" "$work"/w64/*.dump "$work"/w150/*.dump "$work"/filter/*.dump > "$work/check.log" 2>&1; then
    ok "check_dump.py: $(tail -1 "$work/check.log" | sed 's/^check_dump: //') (aligner W=64 and W=150, filter)"
else
    bad "check_dump.py: independent re-computation disagrees with the dump"
    grep '^FAIL' "$work/check.log" | head -5 | sed 's/^/        /'
fi

# A corrupted dump must be rejected, or the check above proves nothing.
first="$(ls "$work"/w64/*.dump | head -1)"
sed '0,/^DC /s/ R=\(.\{15\}\)./ R=\10/' "$first" > "$work/corrupt.dump"
if cmp -s "$first" "$work/corrupt.dump"; then
    bad "check_dump.py: could not corrupt a dump for the negative test"
elif python3 -I "$tools/check_dump.py" "$work/corrupt.dump" > /dev/null 2>&1; then
    bad "check_dump.py: accepted a dump with a corrupted R value"
else
    ok "check_dump.py: rejects a dump with one corrupted bitvector"
fi

# ---------------------------------------------------------------- dump2hex.py
if python3 -I "$tools/dump2hex.py" --out "$work/hex" "$work"/w64/*.dump > "$work/hex.log" 2>&1; then
    mismatch=0
    while IFS=$'\t' read -r name _ _ windows dc tb; do
        case "$name" in '#'*) continue ;; esac
        d="$work/hex/$name"
        [ "$(wc -l < "$d/win.hex")" -eq "$windows" ] && [ "$(wc -l < "$d/pm.hex")" -eq "$windows" ] &&
        [ "$(wc -l < "$d/dc.hex")" -eq "$dc" ] && [ "$(wc -l < "$d/tb.hex")" -eq "$tb" ] &&
        [ "$(wc -l < "$d/case.hex")" -eq 11 ] || mismatch=$((mismatch + 1))
    done < "$work/hex/index.tsv"
    cases=$(wc -l < "$work/hex/index.txt")
    if [ "$mismatch" -eq 0 ] && [ "$cases" -eq 150 ]; then
        ok "dump2hex.py: $cases cases converted, line counts match the record counts"
    else
        bad "dump2hex.py: $mismatch of $cases cases have hex files of the wrong length"
    fi
else
    bad "dump2hex.py failed: $(tail -1 "$work/hex.log")"
fi

# ---------------------------------------------------------------- gen_pairs.py
python3 -I "$tools/gen_pairs.py" --count 150 --len 30:300 --error 0.10 --seed 500 --prefix a --out "$work/a2.tsv"
python3 -I "$tools/gen_pairs.py" --count 1 --first 77 --len 30:300 --error 0.10 --seed 500 --prefix a --out "$work/a77.tsv"
if cmp -s "$work/a.tsv" "$work/a2.tsv" && [ "$(sed -n 79p "$work/a.tsv")" = "$(sed -n 2p "$work/a77.tsv")" ]; then
    ok "gen_pairs.py: same seed, same pairs; one row can be regenerated alone"
else
    bad "gen_pairs.py: output is not reproducible from the seed"
fi

# ---------------------------------------------------------------- gen_params.py
printf 'package genasm_pkg;\n  localparam int NUM_PE = 8;\n  localparam int W = 64;\n  localparam int O = 24;\nendpackage\n' > "$work/pkg.sv"
python3 -I "$tools/gen_params.py" --pkg "$work/pkg.sv" --out "$work/params.h"
before="$(grep -c '#define GENASM_NUM_PE 8$' "$work/params.h")"
printf 'package genasm_pkg;\n  localparam int NUM_PE = 16;\n  localparam int W = 64;\n  localparam int O = 24;\nendpackage\n' > "$work/pkg.sv"
python3 -I "$tools/gen_params.py" --pkg "$work/pkg.sv" --out "$work/params.h"
after="$(grep -c '#define GENASM_NUM_PE 16$' "$work/params.h")"
if [ "$before" -eq 1 ] && [ "$after" -eq 1 ] && grep -q '#define GENASM_W 64$' "$work/params.h"; then
    ok "gen_params.py: header follows the package (NUM_PE 8 -> 16)"
else
    bad "gen_params.py: header does not follow the package"
fi

exit "$fail"
