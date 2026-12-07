#!/usr/bin/env python3
"""flow/gls/gls_result.py -- verdict of one gate-level simulation (M0 task L-9).

usage: gls_result.py --exit-status S XRUN_LOG

Prints one line of detail and exits 0 if the run passed, else prints the reasons (one per
line) and exits 1. A run passes only if
  * xrun exited with status 0 and logged no error,
  * the SDF annotated with 0 errors,
  * the testbench printed TEST PASSED and not TEST FAILED,
  * no timing violation happened while reset was released.

Timing violations while the design is in reset are counted and listed in timing_in_reset.rpt
next to the log, but do not fail the run. "In reset" is the reset expression of the test's
line in verif/regress/gls.list being 0 (or X, before it is first 1): the reset pin low, and for
pc_top also the PLL powered down or not locked while the core runs on it, which holds the core
in reset (rst_core_n, spec 6.2). Two things happen then that are not design errors:
  * reset is asserted asynchronously, so the flops it clears change at any time relative to
    the clock, and so do the SRAM inputs they drive;
  * the PLL output can produce a runt clock pulse at the instant it is started or stopped.
Nothing in the design may depend on state from before a reset, SRAM contents included, and
state without an asynchronous reset is reset or reloaded before it is used. Reset is released
synchronously (reset_sync), so after the release every violation counts; they are listed in
timing_violations.rpt.
The reset state's changes come from flow/gls/gls_reset_mon.sv ("GLS_RESET <value> <ps>").
"""

import argparse
import os
import re
import sys

UNIT_PS = {"FS": 0.001, "PS": 1.0, "NS": 1000.0, "US": 1e6}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--exit-status", type=int, default=0)
    ap.add_argument("log")
    args = ap.parse_args()

    try:
        with open(args.log, errors="replace") as f:
            lines = f.read().splitlines()
    except OSError as e:
        print(f"cannot read the log: {e}")
        return 1

    reasons = []
    if args.exit_status != 0:
        reasons.append(f"xrun exit status {args.exit_status}")
    tool_errors = [l for l in lines if re.match(r"(xm[a-z]*|xrun): \*[EF],", l)]
    if tool_errors:
        reasons.append(f"{len(tool_errors)} xrun error(s), first: {tool_errors[0][:120]}")

    annotated = [l for l in lines if "Annotation completed with" in l]
    if not annotated:
        reasons.append("no SDF annotation in the log")
    elif not all(re.search(r"with 0 Errors", l) for l in annotated):
        reasons.append("SDF annotation errors: " + annotated[0].strip())

    if "TEST FAILED" in lines or "TEST PASSED" not in lines:
        reasons.append("the testbench did not print TEST PASSED")

    # Reset state history: (time in ps, released?)
    resets = []
    for l in lines:
        m = re.match(r"GLS_RESET (\S) (\d+)", l)
        if m:
            resets.append((float(m.group(2)), m.group(1) == "1"))
    if not resets:
        reasons.append("no GLS_RESET line in the log (gls_reset_mon missing?)")

    def released(t_ps):
        state = False
        for when, value in resets:
            if when > t_ps:
                break
            state = value
        return state

    # Violations: "Warning!  Timing violation", then the check, File, Scope and Time lines.
    in_reset, in_operation = [], []
    i = 0
    while i < len(lines):
        if "Timing violation" in lines[i]:
            block = lines[i:i + 6]
            check = block[1].strip() if len(block) > 1 else ""
            scope = next((b.split("Scope:")[1].strip() for b in block if "Scope:" in b), "?")
            t = None
            for b in block:
                m = re.search(r"Time:\s*([\d.]+)\s*([A-Z]S)", b)
                if m:
                    t = float(m.group(1)) * UNIT_PS.get(m.group(2), 1.0)
            entry = f"{t if t is not None else '?'} ps  {scope}  {check}"
            if t is not None and resets and not released(t):
                in_reset.append(entry)
            else:
                in_operation.append(entry)
        i += 1

    out_dir = os.path.dirname(os.path.abspath(args.log))
    for name, entries in (("timing_in_reset.rpt", in_reset), ("timing_violations.rpt", in_operation)):
        with open(os.path.join(out_dir, name), "w") as f:
            f.write("\n".join(entries) + ("\n" if entries else ""))
    if in_operation:
        reasons.append(f"{len(in_operation)} timing violation(s) with reset released (timing_violations.rpt), "
                       f"first: {in_operation[0][:140]}")

    if reasons:
        print("\n".join(reasons))
        return 1
    print(f"0 timing violations in operation, {len(in_reset)} while reset was asserted")
    return 0


if __name__ == "__main__":
    sys.exit(main())
