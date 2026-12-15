#!/usr/bin/env python3
"""Throughput model of the M1 chip and its figures of merit (M3 task S3-2, D-015).

    python3 -I eval/throughput.py --results results/m3 [--check-pairs a.tsv b.tsv --check-log xrun.log]

Model (spec 4.5, results/m1/summary.md "Cycles and throughput"):
  load    8 + ceil(m/4) + ceil(n/4) bytes on the input stream, one byte per stream cycle (10 ns);
          the loader takes one token per core cycle (a header token, then m + n bases), which
          sets the load time instead when the core is slow (bypass mode)
  DC run  n + 70 core cycles (LAST_CYCLES; 1 ns with the PLL, 40 ns in bypass)
  slots   two task slots: a task loads while the one before it runs, and a slot is free again
          when its run ends (spec 8.2); the result record (4 bytes) leaves on the output stream
For a run of tasks, task i:
  load_start = max(load_end[i-1], run_end[i-2])     load_end = load_start + load
  run_start  = max(load_end[i], run_end[i-1])       run_end  = run_start + DC run
CDC latencies of a few cycles are not modelled; --check measures what they add.

Writes into --results:
  throughput.csv        the D-015 workloads: chip and core tasks/s, per mm², per W, energy per
                        task, the 16-bit-stream variant (D-013's open point), and GenASM's
                        published DC cycle model for the same (m, n, k)
  throughput_sweep.csv  m = 64, text lengths 64 to 16384
  throughput_check.csv  (with --check-pairs) the model on the pairs of a test against the time the
                        test measured, in PLL and in bypass mode
Areas come from chip_area.csv and the power of record from chip_power.csv (make results). If
power_workloads.csv exists (M3 L3-2: columns workload, total_mw, source), each workload uses its
own power instead. If workloads.csv exists (L3-2: columns workload, tasks, measured_ns_per_task), the
RTL measurement of each workload is set beside the model in throughput.csv.
"""

import argparse
import csv
import math
import os
import re
import sys

STREAM_NS = 10.0          # stream_clk, 100 MHz (spec 2.2)
CORE_NS = 1.0             # clk_core from the PLL, 1 GHz
BYPASS_NS = 40.0          # clk_core = ref_clk, 25 MHz
HDR_BYTES = 8             # spec 4.2
RES_BYTES = 4             # spec 4.3
DC_OVERHEAD = 70          # DC run = n + 70 core cycles (spec 4.5)

# D-015 workloads: name, m, n, k
WORKLOADS = [("S70", 64, 70, 6), ("L80", 64, 80, 16), ("T16K", 64, 16384, 6)]
SWEEP_N = [64, 70, 80, 100, 127, 256, 1024, 4096, 16384]

# GenASM (MICRO 2020) section 10.5: P PEs of w bits, window W, overlap O
G_P, G_w, G_W, G_O = 64, 64, 64, 24


def load_bytes(m, n):
    return HDR_BYTES + math.ceil(m / 4) + math.ceil(n / 4)


def load_cycles(m, n, width_bits=8):
    return math.ceil(load_bytes(m, n) * 8 / width_bits)


def load_ns(m, n, core_ns, stream_ns=STREAM_NS, width_bits=8):
    """Stream bytes at the stream rate, or 1 + m + n tokens at one per core cycle, whichever is slower."""
    return max(load_cycles(m, n, width_bits) * stream_ns, (1 + m + n) * core_ns)


def dc_cycles(n):
    return n + DC_OVERHEAD


def genasm_unwindowed(m, k):
    """GenASM-DC cycles without windows: m(m+k)k / (P w)."""
    return m * (m + k) * k / (G_P * G_w)


def genasm_windowed(m, k):
    """GenASM-DC cycles with windows: (W W min(W,k) / (P w)) (m+k) / (W-O)."""
    return (G_W * G_W * min(G_W, k) / (G_P * G_w)) * (m + k) / (G_W - G_O)


def pipeline(tasks, core_ns, stream_ns=STREAM_NS, width_bits=8):
    """Total time (ns) for tasks [(m, n)] sent back to back, until the last result has left."""
    t_load_prev = 0.0
    run_prev = 0.0
    run_prev2 = 0.0
    for m, n in tasks:
        start = max(t_load_prev, run_prev2)
        le = start + load_ns(m, n, core_ns, stream_ns, width_bits)
        rs = max(le, run_prev)
        re_ = rs + dc_cycles(n) * core_ns
        t_load_prev, run_prev2, run_prev = le, run_prev, re_
    return run_prev + RES_BYTES * stream_ns


def read_csv(path):
    if not os.path.isfile(path):
        return []
    with open(path, newline="") as f:
        return list(csv.DictReader(f))


def pick(rows, key, name, col):
    for r in rows:
        if r.get(key) == name:
            return float(r[col])
    return None


def g(x, nd=4):
    return "" if x is None else f"{x:.{nd}g}"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--results", required=True, help="directory with chip_area.csv and chip_power.csv; outputs go here")
    ap.add_argument("--check-pairs", nargs="*", default=[], help="pairs TSV files (gen_pairs.py format) of a measured test")
    ap.add_argument("--check-log", help="xrun.log of that test (lines 'N tasks back to back in T us')")
    a = ap.parse_args()

    area = read_csv(os.path.join(a.results, "chip_area.csv"))
    power = read_csv(os.path.join(a.results, "chip_power.csv"))
    wpower = read_csv(os.path.join(a.results, "power_workloads.csv"))
    wmeas = read_csv(os.path.join(a.results, "workloads.csv"))
    if not area or not power:
        sys.exit("[throughput] chip_area.csv or chip_power.csv missing: run make results first")
    a_acc = pick(area, "block", "accelerator", "area_um2") / 1e6       # mm²
    a_core = pick(area, "block", "core", "area_um2") / 1e6
    p_rec = pick(power, "block", "total", "power_mw")
    p_acc = sum(pick(power, "block", b, "power_mw") for b in ("dc_array", "dc_ctrl", "dc_sram"))

    # ------------------------------------------------------------ workloads
    rows = []
    for name, m, n, k in WORKLOADS:
        lc, dcc = load_cycles(m, n), dc_cycles(n)
        t_load, t_dc = load_ns(m, n, CORE_NS), dcc * CORE_NS
        period = pipeline([(m, n)] * 1000, CORE_NS) / 1000        # steady state
        chip = 1e9 / period
        core = 1e9 / t_dc
        lc16 = load_cycles(m, n, 16)
        chip16 = 1e9 / (pipeline([(m, n)] * 1000, CORE_NS, width_bits=16) / 1000)
        p, p_src = p_rec, "record: results/m1, m1_pll workload, not this one"
        for r in wpower:
            if r.get("workload") == name and r.get("total_mw"):
                p, p_src = float(r["total_mw"]), r.get("source", "power_workloads.csv")
        e_task_nj = p * 1e-3 / chip * 1e9
        meas = ""
        for r in wmeas:
            if r.get("workload") == name and r.get("measured_ns_per_task"):
                meas = float(r["measured_ns_per_task"])
        rows.append([
            name, m, n, k, lc, g(t_load), dcc, g(t_dc), "stream" if t_load > t_dc else "array",
            g(chip), g(core), g(chip * n / 1e6), g(t_dc / max(period, t_dc) * 100, 3),
            g(chip / a_acc), g(chip / a_core), g(core / a_acc),
            g(p), p_src, g(e_task_nj), g(chip / (p * 1e-3)),
            lc16, g(chip16), "stream" if lc16 * STREAM_NS > t_dc else "array",
            g(genasm_unwindowed(m, k)), g(genasm_windowed(m, k)),
            g(period), g(meas) if meas != "" else "",
            g((meas / period - 1) * 100, 3) if meas != "" else "",
        ])
    head = ["workload", "m", "n", "k", "load_stream_cycles", "load_ns", "dc_core_cycles", "dc_ns", "bound",
            "chip_tasks_per_s", "core_tasks_per_s", "chip_text_mbases_per_s", "array_busy_pct",
            "chip_tasks_per_s_per_mm2_accelerator", "chip_tasks_per_s_per_mm2_core",
            "core_tasks_per_s_per_mm2_accelerator",
            "power_mw", "power_source", "energy_per_task_nj", "chip_tasks_per_joule",
            "load_stream_cycles_16bit", "chip_tasks_per_s_16bit", "bound_16bit",
            "genasm_dc_cycles_unwindowed_model", "genasm_dc_cycles_windowed_model",
            "model_ns_per_task", "measured_ns_per_task", "measured_over_model_pct"]
    with open(os.path.join(a.results, "throughput.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(head)
        w.writerows(rows)

    # ------------------------------------------------------------ sweep over text length
    with open(os.path.join(a.results, "throughput_sweep.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["m", "n", "load_ns", "dc_ns", "bound", "chip_tasks_per_s", "core_tasks_per_s",
                    "chip_text_mbases_per_s", "core_text_mbases_per_s", "chip_tasks_per_s_16bit"])
        for n in SWEEP_N:
            m = 64
            period = pipeline([(m, n)] * 1000, CORE_NS) / 1000
            p16 = pipeline([(m, n)] * 1000, CORE_NS, width_bits=16) / 1000
            t_load, t_dc = load_ns(m, n, CORE_NS), dc_cycles(n) * CORE_NS
            w.writerow([m, n, g(t_load), g(t_dc), "stream" if t_load > t_dc else "array",
                        g(1e9 / period), g(1e9 / t_dc), g(n * 1e3 / period), g(n * 1e3 / t_dc), g(1e9 / p16)])

    # ------------------------------------------------------------ check against a measured test
    if a.check_pairs:
        tasks = []
        for p in a.check_pairs:
            with open(p) as f:
                for line in f:
                    if line.startswith("#") or not line.strip():
                        continue
                    cols = line.rstrip("\n").split("\t")
                    tasks.append((len(cols[2]), len(cols[1])))
        measured = {}
        if a.check_log:
            mode = None
            for line in open(a.check_log, errors="replace"):
                mm = re.match(r"^-+\s+(bypass|PLL) mode", line)
                if mm:
                    mode = mm.group(1)
                mt = re.match(r"^(\d+) tasks back to back in ([\d.]+) us", line)
                if mt and mode:
                    measured[mode] = (int(mt.group(1)), float(mt.group(2)) * 1e3)
        out = []
        for mode, core_ns in (("PLL", CORE_NS), ("bypass", BYPASS_NS)):
            total = pipeline(tasks, core_ns)
            loads = sum(load_ns(m, n, core_ns) for m, n in tasks) / len(tasks)
            dcs = sum(dc_cycles(n) * core_ns for m, n in tasks) / len(tasks)
            meas = measured.get(mode)
            per_meas = meas[1] / meas[0] if meas else None
            per_model = total / len(tasks)
            out.append([mode, len(tasks), g(loads), g(dcs), g(per_model), g(per_meas),
                        g((per_meas / per_model - 1) * 100, 3) if per_meas else ""])
        with open(os.path.join(a.results, "throughput_check.csv"), "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(["mode", "tasks", "mean_load_ns", "mean_dc_ns", "model_ns_per_task",
                        "measured_ns_per_task", "measured_over_model_pct"])
            w.writerows(out)
            w.writerow([])
            w.writerow(["# pairs: " + " ".join(os.path.relpath(p) for p in a.check_pairs)])
            w.writerow(["# log: " + (os.path.relpath(a.check_log) if a.check_log else "")])
        for r in out:
            print(f"[throughput] check {r[0]}: model {r[4]} ns/task, measured {r[5]} ns/task ({r[6]} %)")

    for name in ("throughput.csv", "throughput_sweep.csv", "throughput_check.csv"):
        path = os.path.join(a.results, name)
        if os.path.isfile(path):
            os.chmod(path, 0o644)   # data, not a program (the home's default ACL adds x bits)
    print(f"[throughput] areas: accelerator {a_acc:.4f} mm², core {a_core:.4f} mm²; "
          f"power of record {p_rec:.2f} mW (accelerator blocks {p_acc:.2f} mW)")
    for r in rows:
        print(f"[throughput] {r[0]}: chip {r[9]} tasks/s ({r[8]}-bound), core {r[10]} tasks/s, "
              f"{r[18]} nJ/task, 16-bit {r[21]} tasks/s")


if __name__ == "__main__":
    main()
