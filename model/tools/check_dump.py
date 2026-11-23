#!/usr/bin/env python3
"""Check GenASM dump files against an independent re-computation.

    python3 -I model/tools/check_dump.py FILE.dump [FILE.dump ...]

For every file (written with --level 3):
  * the pattern bitmasks and every DC record (R, oldR, M, S, D, I) are recomputed from TEXT and
    PATTERN with Python integers, following Algorithm 1 of the GenASM paper;
  * HIT/MISS is recomputed from R;
  * every traceback step is replayed: the chosen edge must be a 0 in the stored bitvectors, it
    must be the one the priority order selects, M must join equal characters and S unequal ones;
  * the window CIGARs, the consumed counts, the next window's start and the RESULT record must
    follow from the steps.
It shares no code with the C tools, so it also checks that the dump format is read the way
docs/spec/dump_format.md describes it. Exit status 1 if any file fails.
"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python3 -I drops the script directory

from genasm_dumpfile import BITVECTORS, DumpError, read_dump, rle  # noqa: E402


class Mismatch(Exception):
    pass


def expect(what, got, want):
    if got != want:
        raise Mismatch("%s: dump has %r, expected %r" % (what, got, want))


def expect_bits(what, got, want):
    if got != want:
        raise Mismatch("%s: dump has %x, expected %x" % (what, got, want))


def bitmasks(pattern, bits):
    """A 0 at bit (m-1-i) of mask[b] means pattern[i] == b. Bits above the pattern stay 1."""
    full = (1 << bits) - 1
    masks = dict.fromkeys("ACGT", full)
    for i, base in enumerate(pattern):
        masks[base] &= ~(1 << (len(pattern) - 1 - i)) & full
    return masks


def check_dc(win, text, pattern, kind):
    """Recompute the window's DC records; returns the hit error level or None."""
    bits = 64 * win.words
    full = (1 << bits) - 1
    pm = bitmasks(pattern, bits)
    if win.pm is None:
        raise Mismatch("window %d: no PM record (dump written below --level 3?)" % win.index)
    for base in "ACGT":
        expect_bits("window %d PM %s" % (win.index, base), win.pm[base], pm[base])

    # The aligner starts every R[d] at all ones. The filter starts at ~0 << d: d pattern
    # characters may be inserted after the end of the text.
    R = [full if kind == "aligner" else (full << d) & full for d in range(win.k + 1)]

    expect("window %d ITER records" % win.index, win.iters,
           [(i, text[i]) for i in range(win.n - 1, -1, -1)])
    expect("window %d number of DC records" % win.index, len(win.dc), win.n * (win.k + 1))
    expect("window %d order of DC records" % win.index, win.dc_order,
           [(i, d) for i in range(win.n - 1, -1, -1) for d in range(win.k + 1)])

    for i in range(win.n - 1, -1, -1):
        old = list(R)
        cur = pm[text[i]]
        for d in range(win.k + 1):
            if d == 0:
                want = {"M": ((old[0] << 1) & full) | cur, "S": full, "D": full, "I": full}
            else:
                want = {
                    "D": old[d - 1],
                    "S": (old[d - 1] << 1) & full,
                    "I": (R[d - 1] << 1) & full,
                    "M": ((old[d] << 1) & full) | cur,
                }
            want["R"] = want["M"] & want["S"] & want["D"] & want["I"]
            want["oldR"] = old[d]
            R[d] = want["R"]
            for name in BITVECTORS:
                expect_bits("window %d DC i=%d d=%d %s" % (win.index, i, d, name), win.dc[(i, d)][name], want[name])

    msb = 1 << (win.m - 1)
    for d in range(win.k + 1):
        if R[d] & msb == 0:
            return d
    return None


def check_aligner(case):
    W, O = case.params["W"], case.params["O"]
    n, m, k = case.params["n"], case.params["m"], case.params["k"]
    expect("TEXT length", len(case.text), n)
    expect("PATTERN length", len(case.pattern), m)

    all_ops = []
    text_cur = pat_cur = 0
    last = "0"  # last op of the alignment so far; carried across windows (affine priority)
    status = "ok"

    for win in case.windows:
        expect("window %d text_start" % win.index, win.text_start, text_cur)
        expect("window %d pat_start" % win.index, win.pat_start, pat_cur)
        expect("window %d n" % win.index, win.n, min(W, n - text_cur))
        expect("window %d m" % win.index, win.m, min(W, m - pat_cur))
        expect("window %d k" % win.index, win.k, min(k, W))
        expect("window %d words" % win.index, win.words, (win.m + 63) // 64)
        text = case.text[text_cur:text_cur + win.n]
        pattern = case.pattern[pat_cur:pat_cur + win.m]

        hit = check_dc(win, text, pattern, "aligner")
        if hit is None:
            expect("window %d MISS" % win.index, win.missed, True)
            status = "no_alignment"
            break
        expect("window %d HIT ed" % win.index, win.hit_ed, hit)

        cur_pattern, cur_text, cur_error = win.m - 1, 0, hit
        text_used = pat_used = 0
        ops = []
        while text_used < W - O and pat_used < W - O and cur_pattern >= 0 and cur_error >= 0:
            if cur_text >= win.n:
                raise Mismatch("window %d: traceback leaves the text at textI=%d" % (win.index, cur_text))
            entry = win.dc[(cur_text, cur_error)]
            mask = 1 << cur_pattern
            zero = {name: entry[name] & mask == 0 for name in "MSDI"}
            if last == "I" and zero["I"]:
                op = "I"
            elif last == "D" and zero["D"]:
                op = "D"
            else:
                op = next((name for name in "MSDI" if zero[name]), None)
            if op is None:
                raise Mismatch("window %d: traceback has no edge at textI=%d patternI=%d curError=%d"
                               % (win.index, cur_text, cur_pattern, cur_error))

            if len(ops) >= len(win.tb):
                raise Mismatch("window %d: dump has %d TB steps, expected more" % (win.index, len(win.tb)))
            expect("window %d TB step %d" % (win.index, len(ops)), win.tb[len(ops)],
                   {"step": len(ops), "patternI": cur_pattern, "textI": cur_text, "curError": cur_error, "op": op})

            # The alignment itself: pattern index m-1-patternI against text index textI.
            if op in "MS":
                same = text[cur_text] == pattern[win.m - 1 - cur_pattern]
                if same != (op == "M"):
                    raise Mismatch("window %d step %d: op %s joins text '%s' and pattern '%s'"
                                   % (win.index, len(ops), op, text[cur_text], pattern[win.m - 1 - cur_pattern]))
            if op != "I":
                cur_text += 1
                text_used += 1
            if op != "D":
                cur_pattern -= 1
                pat_used += 1
            if op != "M":
                cur_error -= 1
            ops.append(op)
            last = op

        expect("window %d number of TB steps" % win.index, len(win.tb), len(ops))
        expect("window %d CIGAR" % win.index, win.cigar, rle(ops))
        all_ops += ops
        if status != "ok":
            break
        expect("window %d text_consumed" % win.index, win.text_consumed, text_used)
        expect("window %d pat_consumed" % win.index, win.pat_consumed, pat_used)
        text_cur += text_used
        pat_cur += pat_used

    if status == "ok" and pat_cur < m and text_cur < n:
        raise Mismatch("dump ends after window %d but text and pattern remain" % (len(case.windows) - 1))

    expect("RESULT status", case.result["status"], status)
    if status != "ok":
        expect("RESULT win", case.result["win"], len(case.windows) - 1)
        return
    ops = "".join(all_ops)
    expect("RESULT ed", case.result["ed"], sum(1 for op in ops if op != "M"))
    expect("RESULT text_end", case.result["text_end"], text_cur)
    expect("RESULT pat_end", case.result["pat_end"], pat_cur)
    expect("RESULT cigar", case.result["cigar"], rle(ops) if ops else "00")
    expect("RESULT cigar2", case.result["cigar2"], rle(ops.replace("S", "M")) if ops else "00")
    for key, op in (("nM", "M"), ("nS", "S"), ("nI", "I"), ("nD", "D")):
        expect("RESULT " + key, case.result[key], ops.count(op))
    opens = extends = 0
    for index, op in enumerate(ops):
        if op in "ID":
            if index > 0 and ops[index - 1] == op:
                extends += 1
            else:
                opens += 1
    expect("RESULT nOpen", case.result["nOpen"], opens)
    expect("RESULT nExt", case.result["nExt"], extends)
    expect("RESULT score", case.result["score"],
           ops.count("M") * 1 - ops.count("S") * 4 - opens * (6 + 1) - extends * 1)


def check_filter(case):
    n, m, k = case.params["n"], case.params["m"], case.params["k"]
    expect("number of windows", len(case.windows), 1)
    win = case.windows[0]
    expect("window n", win.n, n)
    expect("window m", win.m, m)
    expect("window k", win.k, k)
    expect("window words", win.words, (m + 63) // 64)
    hit = check_dc(win, case.text, case.pattern, "filter")
    if hit is None:
        expect("MISS", win.missed, True)
        expect("RESULT status", case.result["status"], "no_alignment")
    else:
        expect("HIT ed", win.hit_ed, hit)
        expect("RESULT status", case.result["status"], "ok")
        expect("RESULT ed", case.result["ed"], hit)


def main():
    paths = sys.argv[1:]
    if not paths or paths[0] in ("-h", "--help"):
        print(__doc__)
        sys.exit(0 if paths else 2)
    failed = 0
    for path in paths:
        try:
            case = read_dump(path)
            if case.text is None or case.pattern is None:
                raise Mismatch("no TEXT/PATTERN records (dump written with --level 0?)")
            if case.kind == "aligner":
                check_aligner(case)
            else:
                check_filter(case)
        except (DumpError, Mismatch, OSError) as exc:
            failed += 1
            print("FAIL %s: %s" % (path, exc))
    print("check_dump: %d files checked, %d failed" % (len(paths), failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
