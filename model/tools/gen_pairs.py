#!/usr/bin/env python3
"""Generate seeded random (text, pattern) pairs for the GenASM model and testbenches.

    python3 -I model/tools/gen_pairs.py --count 1000 --len 100:250 --error 0.05 --seed 1 --out pairs.tsv

Each pair starts from a random reference segment. The pattern (the read) is that segment with
substitutions, insertions and deletions applied at the given per-base rates. The text is the
segment followed by `--slack` random bases, because the aligner anchors the pattern at the
first text character and lets it end anywhere.

Output: TSV with the columns  id  text  pattern  k  seed. The seed of every row is recorded;
`--seed S --count 1 --first N` regenerates row N of a run that used seed S.
"""

import argparse
import math
import random
import sys

BASES = "ACGT"


def parse_range(text):
    lo, _, hi = text.partition(":")
    lo = int(lo)
    hi = int(hi) if hi else lo
    if lo < 1 or hi < lo:
        raise argparse.ArgumentTypeError("expected LEN or MIN:MAX with 1 <= MIN <= MAX")
    return lo, hi


def mutate(rng, segment, sub, ins, dele):
    """Return (read, number of edits). Rates are per reference base."""
    read = []
    edits = 0
    for base in segment:
        if rng.random() < ins:  # extra base in the read before this one
            read.append(rng.choice(BASES))
            edits += 1
        x = rng.random()
        if x < dele:  # reference base missing from the read
            edits += 1
            continue
        if x < dele + sub:
            read.append(rng.choice([b for b in BASES if b != base]))
            edits += 1
        else:
            read.append(base)
    if not read:  # a pattern must have at least one base
        read.append(segment[0])
    return "".join(read), edits


def make_pair(seed, args):
    rng = random.Random(seed)
    length = rng.randint(*args.len)
    segment = "".join(rng.choice(BASES) for _ in range(length))
    pattern, edits = mutate(rng, segment, args.sub, args.ins, args.dele)
    text = segment + "".join(rng.choice(BASES) for _ in range(args.slack))
    if args.k is not None:
        k = args.k
    else:
        k = edits + args.k_margin
    return text, pattern, k


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--count", type=int, required=True, help="number of pairs")
    ap.add_argument("--len", type=parse_range, default=(100, 100), metavar="LEN|MIN:MAX",
                    help="reference segment length (default 100)")
    ap.add_argument("--error", type=float, default=None,
                    help="total error rate, split evenly into --sub, --ins and --del")
    ap.add_argument("--sub", type=float, default=0.0, help="substitution rate per base")
    ap.add_argument("--ins", type=float, default=0.0, help="insertion rate per base (extra read base)")
    ap.add_argument("--del", dest="dele", type=float, default=0.0,
                    help="deletion rate per base (missing read base)")
    ap.add_argument("--slack", type=int, default=64,
                    help="random bases appended to the text (default 64)")
    ap.add_argument("-k", type=int, default=None,
                    help="error threshold for every pair (default: edits applied + --k-margin)")
    ap.add_argument("--k-margin", type=int, default=2,
                    help="added to the number of edits when -k is not given (default 2)")
    ap.add_argument("--seed", type=int, default=1, help="base seed; row i uses seed + i (default 1)")
    ap.add_argument("--first", type=int, default=0, help="index of the first row (default 0)")
    ap.add_argument("--prefix", default="p", help="id prefix (default 'p')")
    ap.add_argument("--out", default="-", help="output file (default stdout)")
    args = ap.parse_args()

    if args.error is not None:
        if args.sub or args.ins or args.dele:
            ap.error("--error cannot be combined with --sub, --ins or --del")
        args.sub = args.ins = args.dele = args.error / 3.0
    for name in ("sub", "ins", "dele"):
        if not 0.0 <= getattr(args, name) <= 1.0:
            ap.error("rates must be between 0 and 1")
    if args.sub + args.dele > 1.0:
        ap.error("--sub + --del must not exceed 1")
    if args.count < 0 or args.slack < 0 or args.k_margin < 0 or (args.k is not None and args.k < 0):
        ap.error("--count, --slack, --k-margin and -k must not be negative")

    out = sys.stdout if args.out == "-" else open(args.out, "w", encoding="ascii")
    width = max(6, int(math.log10(max(1, args.first + args.count))) + 1)
    out.write("#id\ttext\tpattern\tk\tseed\n")
    for i in range(args.first, args.first + args.count):
        seed = args.seed + i
        text, pattern, k = make_pair(seed, args)
        out.write("%s%0*d\t%s\t%s\t%d\t%d\n" % (args.prefix, width, i, text, pattern, k, seed))
    if out is not sys.stdout:
        out.close()


if __name__ == "__main__":
    main()
