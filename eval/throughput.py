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
Areas come from chip_area.csv and the power of record from chip_power.csv (make results). Two
files of M3 task L3-2 are used when they exist (lines starting with '#' are comments):
  workloads.csv        the RTL measurement of verif/chip/m1_power (eval/workloads_csv.py): tasks,
                       window_ns, ns_per_task, steady_ns_per_task, dc_cycles_per_task, utilization.
                       The model's steady state is checked against steady_ns_per_task, and the
                       figures of merit use the measured rate, tasks / window.
  power_workloads.csv  Voltus with each workload's gate-level activity (eval/power_workloads_csv.py):
                       total_mw, window_ns, tasks. Energy per task is total_mw x window / tasks
                       (D-015); without it, the power of record is used and labelled as such.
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
    """Rows of a CSV; blank lines and lines starting with '#' (comments) are skipped."""
    if not os.path.isfile(path):
        return []
    with open(path, newline="") as f:
        return list(csv.DictReader(l for l in f if l.strip() and not l.startswith("#")))


def csv_comments(path):
    if not os.path.isfile(path):
        return []
    with open(path) as f:
        return [l[1:].strip() for l in f if l.startswith("#")]


def num(r, *cols):
    """The first of cols that the row has, as a float, or None."""
    for c in cols:
        if r.get(c) not in (None, ""):
            return float(r[c])
    return None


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
    # Model columns first; then the RTL measurement (workloads.csv) and the figures of merit, which
    # use the measured rate and the workload's own power when L3-2's files are there.
    p_comment = next((c for c in csv_comments(os.path.join(a.results, "power_workloads.csv"))
                      if "clone" in c or "netlist" in c), "")
    rows = []
    for name, m, n, k in WORKLOADS:
        lc, dcc = load_cycles(m, n), dc_cycles(n)
        t_load, t_dc = load_ns(m, n, CORE_NS), dcc * CORE_NS
        period = pipeline([(m, n)] * 1000, CORE_NS) / 1000        # steady state
        chip = 1e9 / period
        core = 1e9 / t_dc
        lc16 = load_cycles(m, n, 16)
        chip16 = 1e9 / (pipeline([(m, n)] * 1000, CORE_NS, width_bits=16) / 1000)

        wm = next((r for r in wmeas if r.get("workload") == name), {})
        m_tasks = num(wm, "tasks")
        m_ns = num(wm, "ns_per_task")                               # window / tasks
        m_steady = num(wm, "steady_ns_per_task", "measured_ns_per_task")
        m_dcc = num(wm, "dc_cycles_per_task")
        m_util = num(wm, "utilization")

        wp = next((r for r in wpower if r.get("workload") == name and r.get("total_mw")), None)
        if wp:
            p = float(wp["total_mw"])
            p_src = wp.get("source") or "power_workloads.csv (L3-2): " + p_comment
        else:
            p, p_src = p_rec, "record: results/m1, m1_pll workload, not this one"
        if wp and num(wp, "window_ns") and num(wp, "tasks"):
            e_ns = num(wp, "window_ns") / num(wp, "tasks")
            e_basis = "power x gate-level window / tasks (power_workloads.csv)"
        elif m_ns:
            e_ns, e_basis = m_ns, "power x RTL window / tasks (workloads.csv)"
        else:
            e_ns, e_basis = period, "power x model period"
        e_task_nj = p * e_ns * 1e-3                                # mW x ns = pJ, so pJ / 1000 = nJ

        rate, basis = (1e9 / m_ns, "measured: tasks / RTL window") if m_ns else (chip, "model")
        rows.append({
            "workload": name, "m": m, "n": n, "k": k,
            "load_stream_cycles": lc, "load_ns": g(t_load), "dc_core_cycles": dcc, "dc_ns": g(t_dc),
            "bound": "stream" if t_load > t_dc else "array",
            "chip_tasks_per_s": g(chip), "core_tasks_per_s": g(core),
            "chip_text_mbases_per_s": g(chip * n / 1e6),
            "array_busy_pct": g(t_dc / max(period, t_dc) * 100, 3),
            "model_ns_per_task": g(period),
            "measured_tasks": "" if m_tasks is None else int(m_tasks),
            "measured_ns_per_task": g(m_ns), "measured_chip_tasks_per_s": g(1e9 / m_ns) if m_ns else "",
            "measured_steady_ns_per_task": g(m_steady),
            "steady_over_model_pct": g((m_steady / period - 1) * 100, 2) if m_steady else "",
            "measured_dc_cycles_per_task": g(m_dcc),
            "measured_core_tasks_per_s": g(1e9 / (m_dcc * CORE_NS)) if m_dcc else "",
            "measured_array_busy_pct": g(m_util * 100, 3) if m_util is not None else "",
            "fom_rate_basis": basis, "fom_chip_tasks_per_s": g(rate),
            "chip_tasks_per_s_per_mm2_accelerator": g(rate / a_acc),
            "chip_tasks_per_s_per_mm2_core": g(rate / a_core),
            "core_tasks_per_s_per_mm2_accelerator": g(core / a_acc),
            "power_mw": g(p), "power_source": p_src,
            "energy_basis": e_basis, "energy_per_task_nj": g(e_task_nj),
            "chip_tasks_per_joule": g(1e9 / e_task_nj),
            "load_stream_cycles_16bit": lc16, "chip_tasks_per_s_16bit": g(chip16),
            "bound_16bit": "stream" if lc16 * STREAM_NS > t_dc else "array",
            "genasm_dc_cycles_unwindowed_model": g(genasm_unwindowed(m, k)),
            "genasm_dc_cycles_windowed_model": g(genasm_windowed(m, k)),
        })
    with open(os.path.join(a.results, "throughput.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0]))
        w.writeheader()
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
        meas = (f"measured {r['measured_chip_tasks_per_s']} (steady state {r['steady_over_model_pct']} % over "
                f"the model), " if r["measured_ns_per_task"] else "")
        print(f"[throughput] {r['workload']}: model {r['chip_tasks_per_s']} tasks/s ({r['bound']}-bound), {meas}"
              f"core {r['core_tasks_per_s']}, {r['energy_per_task_nj']} nJ/task at {r['power_mw']} mW, "
              f"16-bit {r['chip_tasks_per_s_16bit']}")


if __name__ == "__main__":
    main()
