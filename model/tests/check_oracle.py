#!/usr/bin/env python3
"""model/tests/check_oracle.py -- compare the GenASM models' edit distances with the oracle.

usage: check_oracle.py filter  PAIRS.tsv ORACLE.tsv FILTER_REF_OUT
       check_oracle.py window0 PAIRS.tsv ORACLE.tsv DUMP_DIR [--text-covers-pattern]

ORACLE.tsv is the output of tools/edit_dp: id, prefix distance, global distance. The prefix
distance (whole pattern against the best prefix of the text) is what GenASM is meant to compute.

filter   FILTER_REF_OUT is genasm_filter_dump --pairs --ref-out: "@ <id>" then the edit
         distance, or 0 when the pattern does not match within k. Every pair must give exactly
         the oracle's prefix distance if that is <= k, and "no match" otherwise.
window0  DUMP_DIR has genasm_dump level >= 1 dumps (<id>.dump). For pairs with m <= 64, where
         the first window holds the whole pattern, the hit of window 0 (HIT/MISS record) is
         compared with the oracle. The aligner's DC starts every R[d] at all ones, so unlike
         the filter it cannot let the pattern run past the end of the text; it may then report
         a larger distance or no hit, never a smaller one. With --text-covers-pattern the
         pairs are generated with enough text after the pattern, and the result must be exact.

Prints one summary line; exit status 1 if a requirement is violated.
"""

import os
import re
import sys


def read_pairs(path):
    pairs = {}
    with open(path) as f:
        for line in f:
            if line.startswith("#") or not line.strip():
                continue
            fields = line.rstrip("\n").split("\t")
            pairs[fields[0]] = (len(fields[1]), len(fields[2]), int(fields[3]))  # n, m, k
    return pairs


def read_oracle(path):
    with open(path) as f:
        return {i: int(p) for i, p, _ in (line.rstrip("\n").split("\t") for line in f)}


def check_filter(pairs, oracle, ref_out):
    got = {}
    with open(ref_out) as f:
        lines = [l.rstrip("\n") for l in f]
    for a, b in zip(lines[0::2], lines[1::2]):
        if not a.startswith("@ "):
            sys.exit(f"check_oracle: {ref_out}: expected '@ <id>', got '{a}'")
        got[a[2:]] = int(b)
    bad = []
    within = 0
    for i, (n, m, k) in pairs.items():
        want = oracle[i] if oracle[i] <= k else 0  # 0 = no match within k (upstream's convention)
        within += oracle[i] <= k
        if got.get(i) != want:
            bad.append(f"{i}: filter {got.get(i)}, oracle {oracle[i]}, k={k}, n={n}, m={m}")
    print(f"{len(pairs)} pairs, {within} within k: {len(pairs) - len(bad)} identical to the oracle, "
          f"{len(bad)} different")
    for b in bad[:5]:
        print("        " + b)
    return 1 if bad else 0


def check_window0(pairs, oracle, dump_dir, exact):
    same = larger = missed = smaller = skipped = 0
    notes = []
    for i, (n, m, k) in pairs.items():
        if m > 64:
            skipped += 1
            continue
        hit = None
        found = False
        with open(os.path.join(dump_dir, i + ".dump")) as f:
            for line in f:
                if line.startswith("HIT 0 "):
                    hit = int(re.search(r"ed=(\d+)", line).group(1))
                    found = True
                    break
                if line.startswith("MISS 0"):
                    found = True
                    break
        if not found:
            sys.exit(f"check_oracle: {i}.dump has no HIT or MISS record for window 0 (dump level 0?)")
        want = oracle[i] if oracle[i] <= min(k, 64) else None
        if hit == want:
            same += 1
        elif hit is None:
            missed += 1
            notes.append(f"{i}: no hit, oracle {oracle[i]}, k={k}, n={n}, m={m}")
        elif want is None or hit > want:
            larger += 1
            notes.append(f"{i}: window 0 {hit}, oracle {oracle[i]}, k={k}, n={n}, m={m}")
        else:
            smaller += 1
            notes.insert(0, f"{i}: window 0 {hit} is SMALLER than the oracle {oracle[i]}")
    total = same + larger + missed + smaller
    print(f"{total} pairs with m <= 64 ({skipped} longer ones skipped): {same} identical to the oracle, "
          f"{larger} larger, {missed} without a hit, {smaller} smaller")
    fail = smaller > 0 or (exact and (larger > 0 or missed > 0)) or total == 0
    if fail or larger or missed:
        for note in notes[:5]:
            print("        " + note)
    return 1 if fail else 0


def main():
    args = sys.argv[1:]
    exact = "--text-covers-pattern" in args
    args = [a for a in args if not a.startswith("--")]
    if len(args) != 4 or args[0] not in ("filter", "window0"):
        sys.exit(__doc__)
    pairs = read_pairs(args[1])
    oracle = read_oracle(args[2])
    if set(pairs) != set(oracle):
        sys.exit("check_oracle: the pair file and the oracle output have different ids")
    if args[0] == "filter":
        return check_filter(pairs, oracle, args[3])
    return check_window0(pairs, oracle, args[3], exact)


if __name__ == "__main__":
    sys.exit(main())
