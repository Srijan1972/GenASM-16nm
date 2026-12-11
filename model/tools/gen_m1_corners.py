#!/usr/bin/env python3
"""Write the M1 corner cases as pair files (the gen_pairs.py format: id, text, pattern, k).

    python3 -I model/tools/gen_m1_corners.py --filter FILTER.tsv --window WINDOW.tsv

The cases are the list of docs/milestones/M1.md, task L1-1, inside the limits of D-012
(m <= 64; FILTER: n <= 16384; WINDOW: n <= 64; k <= 255). FILTER.tsv gets every case,
WINDOW.tsv those with n <= 64. The same files feed the C-model checks (make model-test) and
the chip test m1_corners, so both see the same cases. Sequences that are not spelled out are
drawn from a fixed seed, so every run writes the same files.

What each group is for:
  fig3           the paper's worked example
  k0_*           k = 0: an exact match, and one substitution (no match)
  kbig_*         k = 64 (K_MAX) and k = 255: more levels asked for than the m - 1 that decide
  allmis_*       no base matches: the answer is m when k >= m (the level-m rule), no match below
  m1_*           the shortest pattern
  m64_*          the longest pattern: exact, one error, ed = 63 (decided by the hit test after
                 the last PE), ed = 64 (the level-m rule at m = 64), and k = 63 against ed = 64
  homo_*         homopolymers, where every alignment is as good as the next
  ends_*         the text ends before the pattern: FILTER and WINDOW answer differently
  n1, word_*     text lengths around the 32-base words of the DC-SRAM
  long_*         FILTER only: texts in more than one DC-SRAM bank (4096 bases each), and the
                 longest text (16384)
"""

import argparse
import random

BASES = "ACGT"


def rnd(rng, n):
    return "".join(rng.choice(BASES) for _ in range(n))


def substitute(rng, seq, positions):
    s = list(seq)
    for p in positions:
        s[p] = rng.choice([b for b in BASES if b != s[p]])
    return "".join(s)


def cases():
    rng = random.Random(20261211)
    out = []

    def add(name, text, pattern, k):
        assert 1 <= len(pattern) <= 64 and 1 <= len(text) <= 16384 and 0 <= k <= 255, name
        out.append((name, text, pattern, k))

    add("fig3", "CGTGA", "CTGA", 1)

    p = rnd(rng, 40)
    add("k0_exact", p + rnd(rng, 12), p, 0)
    add("k0_one_sub", substitute(rng, p, [17]) + rnd(rng, 12), p, 0)
    add("k1_one_sub", substitute(rng, p, [17]) + rnd(rng, 12), p, 1)

    p = rnd(rng, 50)
    t = substitute(rng, p, [3, 11, 24, 37, 49])
    add("kbig_64", t + rnd(rng, 10), p, 64)
    add("kbig_255", t + rnd(rng, 10), p, 255)
    add("kbig_exact_255", p + rnd(rng, 10), p, 255)

    add("allmis_k_gt_m", "A" * 16, "T" * 8, 12)
    add("allmis_k_eq_m", "A" * 16, "T" * 8, 8)
    add("allmis_k_lt_m", "A" * 16, "T" * 8, 7)
    add("allmis_k0", "A" * 16, "T" * 8, 0)

    add("m1_hit", "ACGT", "A", 0)
    add("m1_miss", "CCGT", "A", 0)
    add("m1_k1", "CCGT", "A", 1)
    add("m1_k255", "C", "A", 255)

    p = rnd(rng, 64)
    add("m64_exact_k0", p, p, 0)
    add("m64_one_sub_k0", substitute(rng, p, [63]), p, 0)
    add("m64_one_sub_k1", substitute(rng, p, [0]), p, 1)
    add("m64_ed63_k63", "A" * 64, "T" * 63 + "A", 63)
    add("m64_ed63_k64", "A" * 64, "T" * 63 + "A", 64)
    add("m64_ed63_k62", "A" * 64, "T" * 63 + "A", 62)
    add("m64_ed64_k64", "A" * 64, "T" * 64, 64)
    add("m64_ed64_k255", "A" * 64, "T" * 64, 255)
    add("m64_ed64_k63", "A" * 64, "T" * 64, 63)

    add("homo_same", "A" * 60, "A" * 40, 3)
    add("homo_text_short", "A" * 30, "A" * 40, 12)
    add("homo_text_short_k9", "A" * 30, "A" * 40, 9)
    add("homo_two", "AC" * 30, "CA" * 20, 4)

    p = rnd(rng, 40)
    add("ends_cut3", p[:37], p, 6)
    add("ends_cut3_k2", p[:37], p, 2)
    add("ends_cut10", p[:30], p, 12)

    add("n1", "A", "ACGT", 4)
    add("n1_k2", "A", "ACGT", 2)
    p = rnd(rng, 20)
    for n in (31, 32, 33, 63, 64):
        add("word_n%d" % n, (substitute(rng, p, [9]) + rnd(rng, 64))[:n], p, 3)

    # FILTER only (n > 64)
    for n in (65, 96, 97, 4096, 4097, 8200, 12289, 16383, 16384):
        p = rnd(rng, 48)
        add("long_n%d" % n, (substitute(rng, p, [5, 30]) + rnd(rng, n))[:n], p, 5)
    p = rnd(rng, 64)
    add("long_m64_n16384", (p + rnd(rng, 16384))[:16384], p, 64)
    return out


def write(path, rows):
    with open(path, "w", encoding="ascii") as f:
        f.write("#id\ttext\tpattern\tk\n")
        for name, text, pattern, k in rows:
            f.write("%s\t%s\t%s\t%d\n" % (name, text, pattern, k))


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--filter", required=True, help="output: every case")
    ap.add_argument("--window", required=True, help="output: the cases with n <= 64")
    args = ap.parse_args()
    rows = cases()
    write(args.filter, rows)
    write(args.window, [r for r in rows if len(r[1]) <= 64])
    print("gen_m1_corners: %d FILTER cases, %d WINDOW cases" % (len(rows), sum(len(r[1]) <= 64 for r in rows)))


if __name__ == "__main__":
    main()
