#!/usr/bin/env python3
"""flow/lec/lec_result.py -- turn a Conformal LEC log into one PASS/FAIL line (M0 task L-8).

usage: lec_result.py --name NAME --compares N [--exit-status S] LOGFILE

The log must contain N `report_verification -verbose` tables (one per compare in the
dofile). The comparison passes only if, in every table,
  * "Compare Results" is PASS,
  * there is at least one equivalent point and no non-equivalent, aborted or uncompared point
    (for a hierarchical compare: every module pair is equivalent),
  * "Incomplete verification" counts 0 (all outputs and flops mapped, no user black boxes),
  * no black box was created for an undefined cell,
and the log has no Conformal error line and lec exited with status 0.

Prints "LEC NAME: PASS (...)" or "LEC NAME: FAIL" followed by the reasons; exit status 0 / 1.
"""

import argparse
import re
import sys

FIELDS = {
    "eq": r"Number of EQ compare points:\s+(\d+)",
    "noneq": r"Number of NON-EQ compare points:\s+(\d+)",
    "abort": r"Number of Aborted compare points:\s+(\d+)",
    "uncompared": r"Number of Uncompared compare points\s*:\s+(\d+)",
}


def parse_tables(text):
    """One dict per report_verification table, in log order."""
    tables = []
    # A table runs from "1. Non-standard modeling options used" to the rule after category 6.
    for block in re.findall(r"1\. Non-standard modeling options used:.*?6\. Compare Results:.*?\n=+\n",
                            text, flags=re.S):
        table = {}
        m = re.search(r"6\. Compare Results:\s+(\S+)", block)
        table["result"] = m.group(1) if m else "missing"
        m = re.search(r"2\. Incomplete verification:\s+(\d+)", block)
        table["incomplete"] = int(m.group(1)) if m else -1
        m = re.search(r"Black box due to undefined cells:\s+(\S+)", block)
        table["undefined_bbox"] = m.group(1) if m else "missing"
        # A hierarchical compare (Genus writes one for a design with several modules) reports
        # module counts instead of point counts: "Total <kind> modules = N", one line per
        # kind that occurs.
        modules = dict((kind.strip(), int(n))
                       for kind, n in re.findall(r"Total ([A-Za-z -]+?) modules\s*=\s*(\d+)", block))
        table["hier"] = bool(modules)
        if modules:
            table["eq"] = modules.get("Equivalent", 0)
            bad = {k: v for k, v in modules.items() if k != "Equivalent" and v != 0}
            table["bad_modules"] = ", ".join(f"{v} {k.lower()}" for k, v in sorted(bad.items()))
            table["noneq"] = table["abort"] = table["uncompared"] = 0
        else:
            table["bad_modules"] = ""
            for key, pattern in FIELDS.items():
                m = re.search(pattern, block)
                table[key] = int(m.group(1)) if m else -1
        tables.append(table)
    return tables


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--name", required=True)
    ap.add_argument("--compares", type=int, required=True)
    ap.add_argument("--exit-status", type=int, default=0)
    ap.add_argument("logfile")
    args = ap.parse_args()

    reasons = []
    try:
        with open(args.logfile, errors="replace") as f:
            text = f.read()
    except OSError as e:
        print(f"LEC {args.name}: FAIL")
        print(f"  cannot read the log: {e} (lec exit status {args.exit_status})")
        return 1

    if args.exit_status != 0:
        reasons.append(f"lec exit status {args.exit_status}")
    errors = [line for line in text.splitlines() if re.match(r"\s*// Error:", line)]
    # Lines that only echo the dofile's own `error "..."` / `puts "ERROR..."` commands start
    # with "//" followed by the command text and do not match the pattern above.
    if errors:
        reasons.append(f"{len(errors)} Conformal error line(s), first: {errors[0].strip()}")

    tables = parse_tables(text)
    if len(tables) != args.compares:
        reasons.append(f"{len(tables)} verification table(s) in the log, expected {args.compares}")
    total_eq = 0
    for n, t in enumerate(tables, 1):
        where = f"compare {n}"
        if t["result"] != "PASS":
            reasons.append(f"{where}: Compare Results is {t['result']}")
        if t["eq"] <= 0:
            reasons.append(f"{where}: no equivalent compare points")
        if t["bad_modules"]:
            reasons.append(f"{where}: module(s) not equivalent: {t['bad_modules']}")
        for key, label in (("noneq", "non-equivalent"), ("abort", "aborted"), ("uncompared", "uncompared")):
            if t[key] != 0:
                reasons.append(f"{where}: {t[key]} {label} point(s)")
        if t["incomplete"] != 0:
            reasons.append(f"{where}: incomplete verification ({t['incomplete']} item(s) in category 2)")
        if t["undefined_bbox"] != "no":
            reasons.append(f"{where}: black box due to undefined cells: {t['undefined_bbox']}")
        total_eq += max(t["eq"], 0)

    if reasons:
        print(f"LEC {args.name}: FAIL")
        for r in reasons:
            print(f"  {r}")
        return 1
    points = ", ".join(f"{t['eq']} equivalent {'modules' if t['hier'] else 'points'}" for t in tables)
    print(f"LEC {args.name}: PASS ({len(tables)} compare(s): {points}; "
          f"0 non-equivalent, 0 aborted, 0 uncompared)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
