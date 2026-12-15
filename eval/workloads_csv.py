#!/usr/bin/env python3
"""Turn the WORKLOAD lines of an m1_power simulation log into a CSV (M3 task L3-2).

    python3 -I eval/workloads_csv.py --source "RTL, lx2349 clone" runs/m1/sim/m1_power/xrun.log > results/m3/workloads.csv

One row per workload (verif/chip/m1_power/tb_m1_power.sv explains the values):
  tasks, hits, misses   tasks sent, accepted and rejected by the filter (all equal the C model)
  window_ns             first header byte to the last byte of the last result
  ns_per_task           window_ns / tasks; tasks_per_s = 1e9 / ns_per_task
  steady_ns_per_task    mean distance of two results; steady_tasks_per_s from it
  dc_cycles             DC_CYCLES over the workload: core cycles (1 ns) with a task in the runner
  dc_cycles_per_task    dc_cycles / tasks
  utilization           dc_cycles / core cycles in the window
"""
import argparse
import re
import sys


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("log")
    ap.add_argument("--source", default="", help="where the log comes from (written as a comment)")
    args = ap.parse_args()

    rows = []
    with open(args.log, encoding="ascii", errors="replace") as f:
        for line in f:
            if line.startswith("WORKLOAD "):
                parts = line.split()
                row = dict(p.split("=", 1) for p in parts[2:])
                row["workload"] = parts[1]
                rows.append(row)
    if not rows:
        sys.exit("error: no WORKLOAD line in %s" % args.log)

    if args.source:
        print("# " + args.source)
    print("# m = 64 for every task; core clock 1 GHz, stream clock 100 MHz; host always ready")
    print("workload,m,n,k,tasks,hits,misses,window_ns,ns_per_task,tasks_per_s,steady_ns_per_task,"
          "steady_tasks_per_s,dc_cycles,dc_cycles_per_task,utilization")
    for r in rows:
        tasks = int(r["tasks"])
        steady = float(r["steady_ns"])
        print(",".join([
            r["workload"], "64", r["n"], r["k"], r["tasks"], r["hits"], r["misses"], r["window_ns"],
            r["ns_per_task"], r["tasks_per_s"], r["steady_ns"], "%.0f" % (1.0e9 / steady), r["dc_cycles"],
            re.sub(r"\.?0+$", "", "%.2f" % (int(r["dc_cycles"]) / tasks)), r["util"],
        ]))


if __name__ == "__main__":
    main()
