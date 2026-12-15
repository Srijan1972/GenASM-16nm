#!/usr/bin/env python3
"""Parse the reports of one flow run into CSV files (`make results`, M3 task S3-3).

    python3 -I eval/collect.py --src <runs/MS of a clone> --design genasm_top --out <dir> [--out <dir>]

Reads only. Every value comes from a report the flow already writes:
  pnr/<D>/reports/finish/area.rpt   cell area per hierarchical instance (after routing)
  pnr/<D>/reports/summary.rpt       core box, macro positions
  fill/<D>/reports/summary.rpt      die (boundary polygon); else the DEF's DIEAREA
  sta/<D>/reports/summary.rpt       worst slack per view, slew/load/fanout checks
  sta/<D>/reports/setup_*.rpt       the worst setup paths per view, with their clock edges
  syn/<D>/reports/summary.rpt       worst setup slack after synthesis
  power/<D>/reports/summary.rpt     total and per-block power (power.rpt for the components)
  <stage>/<D>/reports/summary.rpt   PASS/FAIL lines and the tool runtime of every stage
  lec/<D>/reports/*.rpt, gls/<D>/reports/summary.rpt   LEC and GLS verdicts
  <stage>/<stage>.log               the time each stage ended (file modification time)

Writes chip_meta.csv, chip_area.csv, area_hier.csv, chip_timing.csv, chip_paths.csv,
chip_power.csv, stage_runtime.csv and chip_checks.csv into every --out directory. A report that is missing
leaves its file out and is listed in chip_meta.csv; the run of a stage that was never run is
not an error.
"""

import argparse
import csv
import datetime
import gzip
import os
import re
import subprocess
import sys

STAGES = ["syn", "pnr", "lec", "rc", "sta", "fill", "drc", "lvs", "gls", "power"]

# Library corner and RC corner of each Tempus view (flow/common/mmmc.tcl, D-004).
VIEW_CORNER = {
    "setup_ssm40": ("ss0p72vm40c", "cworst"),
    "setup_ss125": ("ss0p72v125c", "cworst"),
    "hold_ff125": ("ff0p88v125c", "cbest"),
    "hold_ffm40": ("ff0p88vm40c", "cbest"),
}

# Blocks of the chip summary: (name, instance in area.rpt). Rows whose instance is not in the
# report are skipped, so the same script serves pc_top.
BLOCKS = [
    ("dc_array", "u_genasm_core/u_dc_array"),
    ("dc_ctrl", "u_genasm_core/u_dc_ctrl"),
    ("dc_sram", "u_genasm_core/u_dc_sram"),
    ("stream_rx", "u_genasm_core/u_stream_rx"),
    ("stream_tx", "u_genasm_core/u_stream_tx"),
    ("spi", "u_genasm_core/u_spi"),
]


def read(path):
    if not os.path.isfile(path):
        return None
    opener = gzip.open if path.endswith(".gz") else open
    with opener(path, "rt", errors="replace") as f:
        return f.read()


def write_csv(outs, name, header, rows):
    for out in outs:
        path = os.path.join(out, name)
        with open(path, "w", newline="") as f:
            w = csv.writer(f)
            w.writerow(header)
            w.writerows(rows)
        os.chmod(path, 0o644)   # data, not a program (the home's default ACL adds x bits)


def fmt(x, nd=3):
    return f"{x:.{nd}f}"


def summary_lines(text):
    """(status, check, detail) for every PASS/FAIL/INFO/WARN line of a flow summary.rpt."""
    out = []
    for line in text.splitlines():
        m = re.match(r"^(PASS|FAIL|INFO|WARN)\s+(\S+)\s*(.*)$", line)
        if m:
            out.append((m.group(1), m.group(2), m.group(3).strip()))
    return out


def summary_field(text, key):
    m = re.search(rf"^{key}\s+(.+)$", text, re.M)
    return m.group(1).strip() if m else ""


# ---------------------------------------------------------------- area
def parse_area(src, d, missing):
    text = read(f"{src}/pnr/{d}/reports/finish/area.rpt")
    if text is None:
        missing.append("pnr/reports/finish/area.rpt")
        return None
    hier = []
    for line in text.splitlines():
        m = re.match(r"^(\s*)(\S+)\s+(\S+)?\s+(\d+)\s+([\d.]+)\s*$", line)
        if not m or line.startswith("-"):
            continue
        indent, inst, module, cells, area = m.groups()
        hier.append((inst, module or "", int(cells), float(area), len(indent) // 2))
    if not hier:
        missing.append("pnr/reports/finish/area.rpt (no rows)")
        return None
    return hier


def macro_boxes(pnr_summary):
    """[(kind, cell, w, h)] from the INFO macro_* lines of the P&R summary."""
    out = []
    for status, check, detail in summary_lines(pnr_summary or ""):
        m = re.match(r"macro_(\S+)$", check)
        d = re.match(r"(\S+) at ([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+)", detail)
        if m and d and check not in ("macro_route_block",):
            x1, y1, x2, y2 = (float(v) for v in d.groups()[1:])
            out.append((m.group(1), d.group(1), x2 - x1, y2 - y1))
    return out


def die_box(src, d, pnr_summary):
    fill = read(f"{src}/fill/{d}/reports/summary.rpt") or ""
    m = re.search(r"boundary polygon on layer \S+ ([\d.]+) ([\d.]+) to ([\d.]+) ([\d.]+) um", fill)
    if m:
        x1, y1, x2, y2 = (float(v) for v in m.groups())
        return x2 - x1, y2 - y1, "fill/reports/summary.rpt boundary polygon"
    deff = read(f"{src}/pnr/{d}/outputs/{d}.def.gz")
    if deff:
        u = re.search(r"UNITS DISTANCE MICRONS (\d+)", deff)
        a = re.search(r"DIEAREA \( (-?\d+) (-?\d+) \) \( (-?\d+) (-?\d+) \)", deff)
        if u and a:
            s = float(u.group(1))
            x1, y1, x2, y2 = (int(v) / s for v in a.groups())
            return x2 - x1, y2 - y1, "pnr/outputs DEF DIEAREA"
    return None


def area_tables(src, d, missing):
    hier = parse_area(src, d, missing)
    if hier is None:
        return None, None
    pnr_summary = read(f"{src}/pnr/{d}/reports/summary.rpt") or ""
    by_inst = {h[0]: h for h in hier}
    total = hier[0]
    rows = []

    def add(block, area, cells, source):
        rows.append((block, fmt(area), cells if cells is not None else "", source))

    die = die_box(src, d, pnr_summary)
    if die:
        add("die", die[0] * die[1], None, f"{fmt(die[0])} x {fmt(die[1])} um, {die[2]}")
    core = re.search(r"core_box\s+([\d.]+) ([\d.]+) ([\d.]+) ([\d.]+)", pnr_summary)
    if core:
        x1, y1, x2, y2 = (float(v) for v in core.groups())
        add("core", (x2 - x1) * (y2 - y1), None, f"{fmt(x2 - x1)} x {fmt(y2 - y1)} um, pnr summary core_box")
    add("cells_total", total[3], total[2], f"area.rpt {total[0]}")

    listed = 0.0
    core_inst = by_inst.get("u_genasm_core")
    for name, inst in BLOCKS:
        if inst in by_inst:
            h = by_inst[inst]
            add(name, h[3], h[2], f"area.rpt {inst}")
            listed += h[3]
    if core_inst:
        add("core_other", core_inst[3] - listed, None, "area.rpt u_genasm_core less the blocks above")
    if "u_clk_rst_gen" in by_inst:
        h = by_inst["u_clk_rst_gen"]
        add("clk_rst_gen", h[3], h[2], "area.rpt u_clk_rst_gen (includes the PLL macro)")
    pads = [h for h in hier if h[4] == 1 and h[0].startswith("u_pad_")]
    if pads:
        add("signal_pads", sum(h[3] for h in pads), len(pads), f"area.rpt u_pad_* ({len(pads)} instances)")
    top_children = sum(h[3] for h in hier if h[4] == 1)
    add("top_other", total[3] - top_children, None, "area.rpt total less its direct children")

    # Macros, from their placed boxes
    macros = macro_boxes(pnr_summary)
    kinds = {}
    for kind, cell, w, h in macros:
        k = kinds.setdefault(cell, [0, 0.0, w, h])
        k[0] += 1
        k[1] += w * h
    for cell, (n, a, w, h) in sorted(kinds.items()):
        add(f"macro:{cell}", a, n, f"{n} x {fmt(w)} x {fmt(h)} um, pnr summary macro boxes")

    # Derived rows used by the evaluation (D-015)
    def area_of(name):
        for r in rows:
            if r[0] == name:
                return float(r[1])
        return None

    a_arr, a_ctrl, a_sram = area_of("dc_array"), area_of("dc_ctrl"), area_of("dc_sram")
    if None not in (a_arr, a_ctrl, a_sram):
        add("accelerator", a_arr + a_ctrl + a_sram, None, "dc_array + dc_ctrl + dc_sram (D-015)")
        add("accelerator_logic", a_arr + a_ctrl, None, "dc_array + dc_ctrl")
        sram_cells = [c for c in kinds if c.startswith("TS")]
        if sram_cells:
            m_area = sum(kinds[c][1] for c in sram_cells)
            add("dc_sram_macros", m_area, sum(kinds[c][0] for c in sram_cells), "the TS* macros' boxes")
            add("dc_sram_logic", a_sram - m_area, None, "dc_sram less its macros (registers, muxes)")

    hier_rows = [(h[0], h[1], h[2], fmt(h[3]), h[4]) for h in hier]
    return rows, hier_rows


# ---------------------------------------------------------------- timing
def timing_table(src, d, missing):
    rows = []
    sta = read(f"{src}/sta/{d}/reports/summary.rpt")
    if sta is None:
        missing.append("sta/reports/summary.rpt")
    else:
        for status, check, detail in summary_lines(sta):
            m = re.match(r"sta_(setup|hold)_(\w+?)_((?:setup|hold)_\w+)$", check)
            s = re.search(r"worst slack (-?[\d.]+)", detail)
            if m and s:
                view = m.group(3)
                lib, rc = VIEW_CORNER.get(view, ("", ""))
                rows.append(("sta", m.group(1), m.group(2), view, lib, rc, s.group(1), status))
            elif check.startswith("sta_max_"):
                rows.append(("sta", check[len("sta_"):], "", "all", "", "", detail, status))
    syn = read(f"{src}/syn/{d}/reports/summary.rpt")
    if syn:
        for status, check, detail in summary_lines(syn):
            s = re.search(r"worst setup slack (-?[\d.]+) ps over (\d+) views", detail)
            if check == "setup_timing" and s:
                rows.append(("syn", "setup", "", f"{s.group(2)} setup views", "", "",
                             fmt(float(s.group(1)) / 1000.0, 4), status))
    return rows


def paths_table(src, d):
    """The paths of every Tempus setup report (report_timing -max_paths, sta.tcl): one row each,
    with the clock edges, so that a reader can tell full-cycle paths from the others (M3 H3-1)."""
    rows = []
    rpt_dir = f"{src}/sta/{d}/reports"
    if not os.path.isdir(rpt_dir):
        return rows
    for name in sorted(os.listdir(rpt_dir)):
        m = re.match(r"setup_(func|bypass)_(setup_\w+)\.rpt$", name)
        if not m:
            continue
        mode, view = m.groups()
        text = read(os.path.join(rpt_dir, name)) or ""
        for block in re.split(r"^(?=Path \d+: )", text, flags=re.M):
            h = re.match(r"Path (\d+): (\w+) \((-?[\d.]+) ns\) (.+?) with Pin (\S+)", block)
            if not h:
                continue

            def field(label):
                f = re.search(rf"^\s*{label}:\s*(.+)$", block, re.M)
                return f.group(1).strip() if f else ""

            clocks = re.findall(r"^\s*Clock: (\(\w\) \S+)", block, re.M)
            edge = re.search(r"Clock Edge:\+\s+(-?[\d.]+)\s+(-?[\d.]+)", block)
            cap, lau = (float(edge.group(1)), float(edge.group(2))) if edge else (None, None)

            def num(label):
                f = re.search(rf"{label}:[-+=]\s+(-?[\d.]+)", block)
                return f.group(1) if f else ""

            rows.append((mode, view, h.group(1), h.group(3), h.group(4), field("Group"),
                         re.sub(r"^\(\w\) ", "", field("Startpoint")), clocks[0] if clocks else "",
                         re.sub(r"^\(\w\) ", "", field("Endpoint")), clocks[1] if len(clocks) > 1 else "",
                         fmt(cap) if cap is not None else "", fmt(lau) if lau is not None else "",
                         fmt(cap - lau) if cap is not None else "",
                         num("Setup"), num("Uncertainty"), num("Data Path")))
    return rows


# ---------------------------------------------------------------- power
def power_table(src, d, missing):
    summ = read(f"{src}/power/{d}/reports/summary.rpt")
    if summ is None:
        missing.append("power/reports/summary.rpt")
        return None
    view, activity, total = "", "vectorless", None
    blocks = []
    for status, check, detail in summary_lines(summ):
        if check == "view":
            view = detail
        elif check == "activity":
            m = re.match(r"SAIF file (\S+), scope (\S+)", detail)
            activity = f"{os.path.basename(m.group(1))} scope {m.group(2)}" if m else detail
        elif check == "power_report":
            m = re.search(r"total ([\d.]+) mW", detail)
            total = float(m.group(1)) if m else None
        elif check.startswith("power_block_"):
            m = re.match(r"([\d.eE+-]+) mW, ([\d.]+) %.*?(\d+) of (\d+) instances", detail)
            if m:
                blocks.append((check[len("power_block_"):], float(m.group(1)), m.group(3), m.group(4)))
    rows = []
    if total is not None:
        rows.append(("total", fmt(total, 4), "100.0", view, activity, "power/reports/summary.rpt"))
    rpt = read(f"{src}/power/{d}/reports/power.rpt") or ""
    for comp in ("Internal", "Switching", "Leakage"):
        m = re.search(rf"Total {comp} Power:\s+([\d.]+)", rpt)
        if m and total:
            v = float(m.group(1))
            rows.append((comp.lower(), fmt(v, 4), fmt(100 * v / total, 1), view, activity, "power/reports/power.rpt"))
    listed = 0.0
    for name, mw, n, of in blocks:
        listed += mw
        share = fmt(100 * mw / total, 1) if total else ""
        rows.append((name, f"{mw:g}", share, view, activity, f"power summary, {n} of {of} instances"))
    if total is not None and blocks:
        rest = total - listed
        rows.append(("rest", fmt(rest, 4), fmt(100 * rest / total, 1), view, activity,
                     "total less the blocks above (clock tree, top-level cells, other core logic)"))
    return rows


# ---------------------------------------------------------------- runtimes and checks
def runtime_and_checks(src, d):
    run_rows, check_rows = [], []
    prev_end = None
    for st in STAGES:
        log = f"{src}/{st}/{st}.log"
        end = os.path.getmtime(log) if os.path.isfile(log) else None
        summ = read(f"{src}/{st}/{d}/reports/summary.rpt")
        tool_rt, result = "", ""
        if summ is not None:
            m = re.search(r"^runtime\s+(\d+)\s*s", summ, re.M)
            tool_rt = m.group(1) if m else ""
            result = summary_field(summ, "result")
            if st == "gls":
                for line in summ.splitlines():
                    if line.startswith("GLS "):
                        check_rows.append((st, "PASS" if "PASS" in line else ("FAIL" if "FAIL" in line else "INFO"),
                                           "gls", line))
                result = "PASS" if "GLS RESULT: PASS" in summ else ("FAIL" if "RESULT" in summ else "")
            else:
                for status, check, detail in summary_lines(summ):
                    if status in ("PASS", "FAIL", "WARN"):
                        check_rows.append((st, status, check, detail))
        if st == "lec":
            verdicts = []
            for cmp in ("rtl2syn", "syn2route"):
                t = read(f"{src}/lec/{d}/reports/{cmp}.rpt")
                if t:
                    line = t.strip().splitlines()[0]
                    status = "PASS" if ": PASS" in line else "FAIL"
                    check_rows.append((st, status, cmp, line))
                    verdicts.append(status)
            if verdicts:
                result = "PASS" if all(v == "PASS" for v in verdicts) else "FAIL"
        if end is None and summ is None:
            continue
        wall = ""
        if end is not None and prev_end is not None and end > prev_end:
            wall = str(int(round(end - prev_end)))
        end_s = datetime.datetime.fromtimestamp(end).strftime("%Y-%m-%d %H:%M:%S") if end else ""
        run_rows.append((st, result, tool_rt, end_s, wall))
        if end is not None:
            prev_end = end
    return run_rows, check_rows


def clone_commit(src):
    root = os.path.dirname(os.path.dirname(os.path.abspath(src)))
    try:
        return subprocess.run(["git", "-C", root, "rev-parse", "--short", "HEAD"], capture_output=True,
                              text=True, check=True).stdout.strip(), root
    except (OSError, subprocess.CalledProcessError):
        return "", root


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--src", required=True, help="runs/<MS> directory of the run to read")
    ap.add_argument("--design", required=True)
    ap.add_argument("--out", action="append", required=True, help="output directory (repeatable)")
    a = ap.parse_args()

    src = os.path.abspath(a.src)
    d = a.design
    if not os.path.isdir(os.path.join(src, "pnr", d)) and not os.path.isdir(os.path.join(src, "syn", d)):
        sys.exit(f"[results] no run of {d} under {src}")
    for out in a.out:
        os.makedirs(out, exist_ok=True)

    missing = []
    area, hier = area_tables(src, d, missing)
    if area:
        write_csv(a.out, "chip_area.csv", ["block", "area_um2", "cells", "source"], area)
        write_csv(a.out, "area_hier.csv", ["instance", "module", "cells", "area_um2", "depth"], hier)
    timing = timing_table(src, d, missing)
    if timing:
        write_csv(a.out, "chip_timing.csv",
                  ["stage", "check", "mode", "view", "lib_corner", "rc_corner", "worst_slack_ns", "status"], timing)
    paths = paths_table(src, d)
    if paths:
        write_csv(a.out, "chip_paths.csv",
                  ["mode", "view", "path", "slack_ns", "check", "group", "startpoint", "start_clock",
                   "endpoint", "end_clock", "capture_edge_ns", "launch_edge_ns", "edge_gap_ns",
                   "setup_ns", "uncertainty_ns", "data_path_ns"], paths)
    power = power_table(src, d, missing)
    if power:
        write_csv(a.out, "chip_power.csv", ["block", "power_mw", "share_pct", "view", "activity", "source"], power)
    runs, checks = runtime_and_checks(src, d)
    write_csv(a.out, "stage_runtime.csv", ["stage", "result", "tool_runtime_s", "log_end", "wall_s_since_previous_stage"], runs)
    write_csv(a.out, "chip_checks.csv", ["stage", "status", "check", "detail"], checks)

    commit, root = clone_commit(src)
    meta = [
        ("design", d),
        ("src_runs", src),
        ("src_clone", root),
        # HEAD of that clone now, which need not be the commit the run was made from
        # (results/<ms>/summary.md names that one).
        ("src_clone_head_at_collection", commit),
        ("collected", datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")),
        ("collected_on", os.uname().nodename),
        ("missing", "; ".join(missing)),
    ]
    write_csv(a.out, "chip_meta.csv", ["key", "value"], meta)
    for out in a.out:
        print(f"[results] {d}: wrote CSV files to {out}")
    if missing:
        print("[results] not found: " + "; ".join(missing))
    fails = [c for c in checks if c[1] == "FAIL"]
    if fails:
        print(f"[results] {len(fails)} FAIL line(s) in the run's summaries (chip_checks.csv)")


if __name__ == "__main__":
    main()
