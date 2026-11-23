#!/usr/bin/env bash
# model/tests/suite_20_paper.sh <bindir> -- the worked examples of the GenASM paper.
#
# Figure 3: text CGTGA, pattern CTGA, k = 1 (GenASM-DC, every bitvector of every step).
# Figure 6: the traceback of the three alignments Figure 3 finds, at text locations 0, 1 and 2.
#           The aligner anchors the pattern at the first text character, so location L is run
#           as text CGTGA[L:].
# Two checks per example: the dump equals the committed golden file, and the dump equals the
# values copied from the paper (check_paper_figures.py), which do not come from our tools.

set -u
bin="${1:?usage: suite_20_paper.sh <bindir>}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
work="$(dirname "$bin")/test/paper"
fail=0

ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; fail=1; }

rm -rf "$work"
mkdir -p "$work"

echo "Paper examples (Fig. 3 and Fig. 6):"
while read -r name text; do
    if ! "$bin/genasm_dump" --text "$text" --pattern CTGA -k 1 --name "$name" --out "$work/$name.dump"; then
        bad "$name: genasm_dump failed"
    elif ! cmp -s "$work/$name.dump" "$here/golden/$name.dump"; then
        bad "$name: dump differs from model/tests/golden/$name.dump"
        diff "$work/$name.dump" "$here/golden/$name.dump" | head -6 | sed 's/^/        /'
    else
        ok "$name: dump equals the golden file"
    fi
done <<'CASES'
fig3 CGTGA
fig6_loc0 CGTGA
fig6_loc1 GTGA
fig6_loc2 TGA
CASES

if python3 -I "$here/check_paper_figures.py" "$work"; then
    ok "fig3, fig6: bitvectors, match locations and traceback steps equal the paper's"
else
    bad "fig3, fig6: dump differs from the values printed in the paper"
fi

exit "$fail"
