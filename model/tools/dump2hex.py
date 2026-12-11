#!/usr/bin/env python3
"""Convert GenASM dump files into $readmemh files for the SystemVerilog testbenches.

    python3 -I model/tools/dump2hex.py --out DIR FILE.dump [FILE.dump ...]

Writes DIR/<case>/*.hex for every dump and DIR/index.txt with one case name per line (the
testbench reads the names with $fscanf and the files with $readmemh). The layout of every file
is defined in docs/spec/dump_format.md, section "Hex files". Dumps must be written with
--level 3 and with W <= 64 (one word per bitvector), which is what the hardware implements.

With --results-only, dumps of --level 1 or 2 are accepted as well: the same files are written,
but dc.hex and tb.hex are empty, case.hex says 0 DC records and 0 traceback steps, and a
window's line in pm.hex is all x if the dump has no PM record. This is for tests that compare
only results (the chip-level regressions, where a level-3 dump of a 16384-base text would be
hundreds of megabytes); a multi-word window is accepted too, since no bitvector is written.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # python3 -I drops the script directory

from genasm_dumpfile import BITVECTORS, OPS, DumpError, read_dump  # noqa: E402

BASE_CODE = {"A": 0, "C": 1, "G": 2, "T": 3}        # spec section 1: A=00, C=01, G=10, T=11
STATUS_CODE = {"ok": 0, "no_alignment": 1}
NONE32 = 0xFFFFFFFF                                 # "no value" in a 32-bit field


def words(values, width):
    """Concatenate (value, bits) fields, first field most significant, as one hex word."""
    total = 0
    bits = 0
    for value, field_bits in values:
        if value < 0 or value >> field_bits:
            raise DumpError("value %d does not fit in %d bits" % (value, field_bits))
        total = (total << field_bits) | value
        bits += field_bits
    assert bits == width, (bits, width)
    return "%0*x" % (width // 4, total)


def write_lines(path, lines):
    with open(path, "w", encoding="ascii") as f:
        for line in lines:
            f.write(line + "\n")


def convert(case, out_dir, results_only=False):
    if case.text is None:
        raise DumpError("no TEXT/PATTERN records (dump written with --level 0?)")
    if case.result["status"] not in STATUS_CODE:
        raise DumpError("status %s cannot be converted" % case.result["status"])
    for win in case.windows:
        if results_only:
            continue
        if win.words != 1:
            raise DumpError("window %d has %d-word bitvectors; the hex files hold one word" % (win.index, win.words))
        if win.pm is None or len(win.dc) != win.n * (win.k + 1):
            raise DumpError("window %d has no PM/DC records (dump written below --level 3?)" % win.index)

    os.makedirs(out_dir, exist_ok=True)
    n_dc = 0 if results_only else sum(len(win.dc) for win in case.windows)
    n_tb = 0 if results_only else sum(len(win.tb) for win in case.windows)
    ok = case.result["status"] == "ok"

    # case.hex: 32-bit words, one per line, in this order.
    header = [
        case.params["n"],
        case.params["m"],
        case.params["k"],
        case.params.get("W", 0),
        case.params.get("O", 0),
        len(case.windows),
        n_dc,
        n_tb,
        STATUS_CODE[case.result["status"]],
        case.result["ed"] if ok else NONE32,
        1 if case.kind == "filter" else 0,
    ]
    write_lines(os.path.join(out_dir, "case.hex"), ["%08x" % value for value in header])

    write_lines(os.path.join(out_dir, "text.hex"), ["%x" % BASE_CODE[base] for base in case.text])
    write_lines(os.path.join(out_dir, "pattern.hex"), ["%x" % BASE_CODE[base] for base in case.pattern])

    win_lines, pm_lines, dc_lines, tb_lines = [], [], [], []
    for win in case.windows:
        win_lines.append(words([
            (win.text_start, 32), (win.pat_start, 32), (win.n, 32), (win.m, 32), (win.k, 32),
            (NONE32 if win.hit_ed is None else win.hit_ed, 32),
            (NONE32 if win.text_consumed is None else win.text_consumed, 32),
            (NONE32 if win.pat_consumed is None else win.pat_consumed, 32),
        ], 256))
        if results_only and (win.pm is None or win.words != 1):
            pm_lines.append("x" * 64)
        else:
            pm_lines.append(words([(win.pm[base], 64) for base in "ACGT"], 256))
        if results_only:
            continue
        for i, d in win.dc_order:
            entry = win.dc[(i, d)]
            dc_lines.append(words([(win.index, 16), (i, 16), (d, 16), (0, 16)]
                                  + [(entry[name], 64) for name in BITVECTORS], 448))
        for step in win.tb:
            tb_lines.append(words([(win.index, 16), (step["step"], 16), (step["patternI"], 16),
                                   (step["textI"], 16), (step["curError"], 16), (0, 12),
                                   (OPS.index(step["op"]), 4)], 96))
    write_lines(os.path.join(out_dir, "win.hex"), win_lines)
    write_lines(os.path.join(out_dir, "pm.hex"), pm_lines)
    write_lines(os.path.join(out_dir, "dc.hex"), dc_lines)
    write_lines(os.path.join(out_dir, "tb.hex"), tb_lines)

    # For people, not for $readmemh.
    result = " ".join("%s=%s" % item for item in case.result.items())
    write_lines(os.path.join(out_dir, "result.txt"), [result])
    return len(case.windows), n_dc, n_tb


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--out", required=True, help="output directory")
    ap.add_argument("--results-only", action="store_true",
                    help="accept dumps below --level 3 and write no DC or traceback records")
    ap.add_argument("dumps", nargs="+", help="dump files")
    args = ap.parse_args()

    os.makedirs(args.out, exist_ok=True)
    names = []
    rows = ["#case\tkind\tstatus\twindows\tdc_records\ttb_steps"]
    for path in args.dumps:
        try:
            case = read_dump(path)
            if case.name in names:
                raise DumpError("case name '%s' used twice" % case.name)
            counts = convert(case, os.path.join(args.out, case.name), args.results_only)
        except (DumpError, OSError) as exc:
            sys.exit("dump2hex.py: %s: %s" % (path, exc))
        names.append(case.name)
        rows.append("%s\t%s\t%s\t%d\t%d\t%d" % ((case.name, case.kind, case.result["status"]) + counts))
    write_lines(os.path.join(args.out, "index.txt"), names)
    write_lines(os.path.join(args.out, "index.tsv"), rows)
    print("dump2hex: %d cases written to %s" % (len(names), args.out))


if __name__ == "__main__":
    main()
