#!/usr/bin/env python3
"""Compare Edlib's distances with the C model's results on one pair file (M3 task L3-1).

    python3 -I baselines/cpu/edlib_check.py PAIRS MODEL EDLIB

PAIRS  pair file of gen_pairs.py (id, text, pattern, k)
MODEL  "id <tab> ed" per pair from genasm_filter_dump, ed = -1 for "no match"
EDLIB  "id <tab> distance" per pair from edlib_bench --dist (SHW mode, -1 above k)

Prints one line:  pairs=N agree=N accept=N false_accept=N false_reject=N
  agree         pairs where the two results are equal (the distance, or both "no match")
  accept        pairs the model accepts (distance <= k)
  false_accept  the model accepts, Edlib says the distance is above k
  false_reject  the model rejects, Edlib says the distance is at most k
Edlib at the same k is the ground truth, as in the Shouji and GenASM papers. The exit status
is 1 if any pair disagrees.
"""
import sys


def read_values(path):
    values = {}
    with open(path, encoding="ascii") as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                key, value = line.rstrip("\n").split("\t")[:2]
                values[key] = int(value)
    return values


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    ids = []
    with open(sys.argv[1], encoding="ascii") as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                ids.append(line.split("\t")[0])
    model = read_values(sys.argv[2])
    edlib = read_values(sys.argv[3])
    agree = accept = false_accept = false_reject = 0
    differ = []
    for name in ids:
        m, e = model[name], edlib[name]
        if m == e:
            agree += 1
        else:
            differ.append("%s: model %d, Edlib %d" % (name, m, e))
        if m >= 0:
            accept += 1
            if e < 0:
                false_accept += 1
        elif e >= 0:
            false_reject += 1
    print("pairs=%d agree=%d accept=%d false_accept=%d false_reject=%d"
          % (len(ids), agree, accept, false_accept, false_reject))
    for line in differ[:20]:
        print("  " + line)
    sys.exit(1 if differ else 0)


if __name__ == "__main__":
    main()
