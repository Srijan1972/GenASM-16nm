#!/usr/bin/env python3
"""Collect the power of the M3 workloads into a CSV (M3 task L3-2).

    python3 -I eval/power_workloads_csv.py --source "..." --gls-log <xrun.log of the m1_power GLS run> \\
        S70=<power reports dir> L80=<dir> T16K=<dir> > results/m3/power_workloads.csv

Each directory holds the reports of one `make power MS=m1 DESIGN=genasm_top
POWER_ACTIVITY=.../activity_<workload>.saif POWER_SCOPE=tb/h/dut` run (summary.rpt and
power.rpt of flow/power/pwr.tcl). The window, the tasks and the busy DC cycles of a workload
come from its WORKLOAD line in the gate-level simulation log, the run that recorded the
activity.

Columns:
  total_mw, internal_mw, switching_mw, leakage_mw   Voltus, view func_typ_tt25
  <block>_mw                                        the blocks of flow/power/pwr.tcl
  nets_annotated                                    nets with activity from the SAIF file / all nets
  energy_per_task_nj                                total_mw x window / tasks
  dc_energy_per_busy_cycle_pj                       (dc_array + dc_ctrl + dc_sram) x window / dc_cycles
  dc_array_.., dc_sram_energy_per_busy_cycle_pj     the same for one block
"""
import argparse
import os
import re
import sys

BLOCKS = ["dc_array", "dc_ctrl", "dc_sram", "stream_rx", "stream_tx", "spi", "pll", "pads"]


def read_workloads(log):
    rows = {}
    with open(log, encoding="ascii", errors="replace") as f:
        for line in f:
            if line.startswith("WORKLOAD "):
                parts = line.split()
                rows[parts[1]] = dict(p.split("=", 1) for p in parts[2:])
    return rows


def read_power(directory):
    values = {}
    with open(os.path.join(directory, "summary.rpt"), encoding="ascii") as f:
        for line in f:
            m = re.match(r"INFO\s+power_block_(\w+)\s+([\d.eE+-]+) mW", line)
            if m:
                values[m.group(1)] = float(m.group(2))
            m = re.match(r"INFO\s+activity\s+(.*)", line)
            if m:
                values["activity"] = m.group(1).strip()
    with open(os.path.join(directory, "power.rpt"), encoding="ascii") as f:
        for line in f:
            m = re.match(r"Total (Internal|Switching|Leakage)? ?Power:\s+([\d.eE+-]+)", line)
            if m:
                values[(m.group(1) or "total").lower()] = float(m.group(2))
    out = os.path.join(directory, "voltus.out")
    values["annotated"] = ""
    if os.path.exists(out):
        with open(out, encoding="ascii", errors="replace") as f:
            for line in f:
                m = re.search(r"Total annotation coverage for all files of type SAIF: (\d+/\d+)", line)
                if m:
                    values["annotated"] = m.group(1)
    return values


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--gls-log", required=True)
    ap.add_argument("--source", default="")
    ap.add_argument("runs", nargs="+", metavar="WORKLOAD=DIR")
    args = ap.parse_args()

    workloads = read_workloads(args.gls_log)
    if args.source:
        print("# " + args.source)
    print("# Voltus, view func_typ_tt25, activity of the SDF-annotated gate-level simulation at setup_ssm40 (1 GHz core, 100 MHz stream).")
    print("# The PLL has no power table in the library (results/m1/summary.md), so pll_mw is not its real power.")
    print("workload,tasks,window_ns,dc_cycles,total_mw,internal_mw,switching_mw,leakage_mw,"
          + ",".join(b + "_mw" for b in BLOCKS)
          + ",nets_annotated,energy_per_task_nj,dc_energy_per_busy_cycle_pj,"
            "dc_array_energy_per_busy_cycle_pj,dc_sram_energy_per_busy_cycle_pj")
    for item in args.runs:
        name, _, directory = item.partition("=")
        if name not in workloads:
            sys.exit("error: no WORKLOAD %s line in %s" % (name, args.gls_log))
        w = workloads[name]
        p = read_power(directory)
        if ("activity_%s.saif" % name) not in p.get("activity", ""):
            sys.exit("error: %s was not run with activity_%s.saif (%s)" % (directory, name, p.get("activity")))
        window = float(w["window_ns"])
        tasks = int(w["tasks"])
        cycles = int(w["dc_cycles"])
        # mW x ns = pJ
        per_cycle = lambda mw: "%.3f" % (mw * window / cycles)
        dc = p["dc_array"] + p["dc_ctrl"] + p["dc_sram"]
        print(",".join([name, w["tasks"], w["window_ns"], w["dc_cycles"],
                        "%.3f" % p["total"], "%.3f" % p["internal"], "%.3f" % p["switching"], "%.4f" % p["leakage"]]
                       + ["%.4g" % p[b] for b in BLOCKS]
                       + [p["annotated"], "%.3f" % (p["total"] * window / tasks / 1000.0),
                          per_cycle(dc), per_cycle(p["dc_array"]), per_cycle(p["dc_sram"])]))


if __name__ == "__main__":
    main()
