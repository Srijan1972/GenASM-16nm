#!/usr/bin/env python3
"""Compare dumps of the GenASM paper's worked examples with the values printed in the paper.

    python3 -I model/tests/check_paper_figures.py <dir with fig3.dump, fig6_loc{0,1,2}.dump>

The numbers below were copied from Figures 3 and 6 of Senol Cali et al., "GenASM", MICRO 2020
(arXiv:2009.07692), not from the tools. Text CGTGA, pattern CTGA, k = 1, 4-bit bitvectors, so
only the low 4 bits of each dumped 64-bit word are compared.
"""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))

from genasm_dumpfile import read_dump  # noqa: E402

LOW = 0xF

# Figure 3, "Pattern Bitmasks".
FIG3_PM = {"A": 0b1110, "C": 0b0111, "G": 0b1101, "T": 0b1011}

# Figure 3, steps 1-5: text index -> (oldR0, oldR1, R0, D, S, I, M, R1).
FIG3_STEPS = {
    4: (0b1111, 0b1111, 0b1110, 0b1111, 0b1110, 0b1100, 0b1110, 0b1100),
    3: (0b1110, 0b1100, 0b1101, 0b1110, 0b1100, 0b1010, 0b1101, 0b1000),
    2: (0b1101, 0b1000, 0b1011, 0b1101, 0b1010, 0b0110, 0b1011, 0b0000),
    1: (0b1011, 0b0000, 0b1111, 0b1011, 0b0110, 0b1110, 0b1101, 0b0000),
    0: (0b1111, 0b0000, 0b1111, 0b1111, 0b1110, 0b1110, 0b0111, 0b0110),
}

# Figure 3: "Alignment Found @ Location=" 2, 1 and 0, i.e. after steps 3, 4 and 5 the MSB of R1
# is 0, and it is not before. R0 never has a 0 MSB (no exact match).
FIG3_FOUND = {4: False, 3: False, 2: True, 1: True, 0: True}

# Figure 6: <patternI, textI, curError> and the operation, per example. textI in the paper is
# the index into the whole text CGTGA; the dump's textI is relative to the text given to the
# tool, which starts at the example's "Text Location".
FIG6 = {
    0: ("CGTGA", [(3, 0, 1, "M"), (2, 1, 1, "D"), (2, 2, 0, "M"), (1, 3, 0, "M"), (0, 4, 0, "M")]),
    1: ("GTGA",  [(3, 1, 1, "S"), (2, 2, 0, "M"), (1, 3, 0, "M"), (0, 4, 0, "M")]),
    2: ("TGA",   [(3, 2, 1, "I"), (2, 2, 0, "M"), (1, 3, 0, "M"), (0, 4, 0, "M")]),
}

# Figure 6: the bitvector that holds the 0 followed at each step, as printed ("R1-M : 0111").
FIG6_BITS = {
    0: [0b0111, 0b1011, 0b1011, 0b1101, 0b1110],
    1: [0b0110, 0b1011, 0b1101, 0b1110],
    2: [0b0110, 0b1011, 0b1101, 0b1110],
}

errors = []


def expect(what, got, want):
    if got != want:
        errors.append("%s: dump has %s, the paper has %s" % (what, got, want))


def bits(value):
    return format(value & LOW, "04b")


def check_fig3(path):
    case = read_dump(path)
    expect("fig3 text", case.text, "CGTGA")
    expect("fig3 pattern", case.pattern, "CTGA")
    expect("fig3 k", case.params["k"], 1)
    expect("fig3 windows", len(case.windows), 1)
    win = case.windows[0]
    for base, want in FIG3_PM.items():
        expect("fig3 PM(%s)" % base, bits(win.pm[base]), bits(want))
    for i, (old0, old1, r0, d, s, ins, m, r1) in FIG3_STEPS.items():
        e0, e1 = win.dc[(i, 0)], win.dc[(i, 1)]
        where = "fig3 Text[%d] " % i
        expect(where + "oldR0", bits(e0["oldR"]), bits(old0))
        expect(where + "oldR1", bits(e1["oldR"]), bits(old1))
        expect(where + "R0", bits(e0["R"]), bits(r0))
        expect(where + "D", bits(e1["D"]), bits(d))
        expect(where + "S", bits(e1["S"]), bits(s))
        expect(where + "I", bits(e1["I"]), bits(ins))
        expect(where + "M", bits(e1["M"]), bits(m))
        expect(where + "R1", bits(e1["R"]), bits(r1))
        expect(where + "alignment found with 1 error", e1["R"] & 0b1000 == 0, FIG3_FOUND[i])
        expect(where + "alignment found with 0 errors", e0["R"] & 0b1000 == 0, False)


def check_fig6(path, location):
    text, steps = FIG6[location]
    case = read_dump(path)
    name = "fig6 location %d" % location
    expect(name + " text", case.text, text)
    expect(name + " pattern", case.pattern, "CTGA")
    expect(name + " windows", len(case.windows), 1)
    win = case.windows[0]
    expect(name + " edit distance found by DC", win.hit_ed, 1)
    got = [(s["patternI"], s["textI"] + location, s["curError"], s["op"]) for s in win.tb]
    expect(name + " steps <patternI, textI, curError, op>", got, steps)
    if got == steps:
        for step, want in zip(win.tb, FIG6_BITS[location]):
            entry = win.dc[(step["textI"], step["curError"])]
            expect("%s step %d R%d-%s" % (name, step["step"], step["curError"], step["op"]),
                   bits(entry[step["op"]]), bits(want))


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    directory = sys.argv[1]
    check_fig3(os.path.join(directory, "fig3.dump"))
    for location in FIG6:
        check_fig6(os.path.join(directory, "fig6_loc%d.dump" % location), location)
    for error in errors:
        print("        " + error)
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
