#!/usr/bin/env python3
"""Plots of the M3 evaluation from results/m3/*.csv (M3 task H3-3). Each plot is written as PDF (report) and
PNG (slides) into --out.

    /tmp/$USER/plotenv/bin/python -I eval/plots.py --results results/m3 --out docs/report/figures

  area.pdf        cell area per block after routing (chip_area.csv)
  power.pdf       power per block for the activity of record and the three workloads (chip_power.csv,
                  power_workloads.csv)
  throughput.pdf  tasks/s per workload: the chip (measured), the array fed at its own rate (model), and
                  Edlib with 1, 12 and 32 processes (workloads.csv, throughput.csv, edlib.csv); log scale
  compare.pdf     ours over GenASM's Table 1 scaled to 16 nm (compare_genasm.csv); log scale

matplotlib in a uv venv, as docs/plan/README.md does it. Colours: the categorical slots of the reference
palette, in fixed order; every bar carries a visible label or legend (the light slots are below 3:1).
"""

import argparse
import csv
import os

import matplotlib

matplotlib.use("Agg")
matplotlib.rcParams["font.family"] = "Liberation Sans"
matplotlib.rcParams["pdf.fonttype"] = 42
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.ticker import FuncFormatter  # noqa: E402

SLOTS = ["#257de0", "#f47230", "#00b894", "#f2a600", "#ee7fac"]
REST = "#b5b5b5"
INK, INK2, GRID = "#191919", "#666666", "#e6e6e6"
W = 5.5   # inches, the report's text width


def read_csv(path):
    with open(path, newline="") as f:
        return list(csv.DictReader(l for l in f if l.strip() and not l.startswith("#")))


def val(rows, key, name, col):
    for r in rows:
        if r.get(key) == name:
            return float(r[col])
    raise KeyError(f"{name} {col}")


def style(ax, axis="x"):
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.spines["bottom"].set_color("#9c9c9c")
    ax.tick_params(labelsize=7.5, colors=INK2, length=2)
    ax.tick_params(axis="y", length=0, labelcolor=INK)
    getattr(ax, f"{axis}axis").grid(True, color=GRID, lw=0.6)
    ax.set_axisbelow(True)


def human(x, _=None):
    for div, suf in ((1e6, "M"), (1e3, "K")):
        if x >= div:
            v = x / div
            return f"{v:.0f}{suf}" if v >= 10 or v == int(v) else f"{v:.1f}{suf}"
    return f"{x:g}"


def save(fig, out, name):
    for ext in ("pdf", "png"):
        p = os.path.join(out, f"{name}.{ext}")
        fig.savefig(p, dpi=220)
        os.chmod(p, 0o644)
    plt.close(fig)


def plot_area(R, out):
    a = read_csv(os.path.join(R, "chip_area.csv"))
    um = lambda b: val(a, "block", b, "area_um2")  # noqa: E731
    other = um("cells_total") - sum(um(b) for b in ("dc_array", "dc_ctrl", "dc_sram", "signal_pads")) \
        - val(a, "block", "macro:N16ADFP_PLL", "area_um2")
    bars = [  # (label, um2, accelerator?)
        ("PLL macro", val(a, "block", "macro:N16ADFP_PLL", "area_um2"), False),
        ("signal pads (31)", um("signal_pads"), False),
        ("DC-SRAM (8 macros + logic)", um("dc_sram"), True),
        ("DC array (64 PEs)", um("dc_array"), True),
        ("DC controller", um("dc_ctrl"), True),
        ("streams, SPI, clock and other logic", other, False),
    ]
    fig, ax = plt.subplots(figsize=(W, 2.1))
    y = range(len(bars))[::-1]
    ax.barh(list(y), [b[1] / 1e3 for b in bars], height=0.62, color=[SLOTS[0] if b[2] else REST for b in bars],
            edgecolor="white", linewidth=1)
    for yi, (lab, v, acc) in zip(y, bars):
        ax.text(v / 1e3 + 1.5, yi, f"{v:,.0f}", va="center", fontsize=7, color=INK)
    ax.set_yticks(list(y), [b[0] for b in bars], fontsize=7.5)
    ax.set_xlabel("cell area after routing (thousand µm²)", fontsize=7.5, color=INK2)
    ax.set_xlim(0, 150)
    style(ax)
    ax.text(150, 0.1, "blue: the accelerator (D-015), 0.067 mm²\ngrey: the rest of the chip",
            ha="right", va="bottom", fontsize=7, color=INK2)
    fig.tight_layout()
    save(fig, out, "area")


def plot_power(R, out):
    rec = read_csv(os.path.join(R, "chip_power.csv"))
    wl = read_csv(os.path.join(R, "power_workloads.csv"))
    rows = [("m1_pll (record)", val(rec, "block", "dc_array", "power_mw"), val(rec, "block", "dc_ctrl", "power_mw"),
             val(rec, "block", "dc_sram", "power_mw"), val(rec, "block", "total", "power_mw"))]
    for name in ("S70", "L80", "T16K"):
        rows.append((name, val(wl, "workload", name, "dc_array_mw"), val(wl, "workload", name, "dc_ctrl_mw"),
                     val(wl, "workload", name, "dc_sram_mw"), val(wl, "workload", name, "total_mw")))
    segs = ["DC array", "DC controller", "DC-SRAM", "rest of the chip"]
    fig, ax = plt.subplots(figsize=(W, 1.95))
    y = list(range(len(rows)))[::-1]
    for yi, (name, arr, ctrl, sram, tot) in zip(y, rows):
        left = 0
        for i, v in enumerate((arr, ctrl, sram, tot - arr - ctrl - sram)):
            ax.barh(yi, v, left=left, height=0.62, color=SLOTS[i] if i < 3 else REST, edgecolor="white",
                    linewidth=1, label=segs[i] if yi == y[0] else None)
            left += v
        ax.text(tot + 0.4, yi, f"{tot:.2f} mW", va="center", fontsize=7, color=INK)
    ax.set_yticks(y, [r[0] for r in rows], fontsize=7.5)
    ax.set_xlim(0, 40)
    ax.set_xlabel("power at func_typ_tt25 with gate-level activity (mW)", fontsize=7.5, color=INK2)
    style(ax)
    ax.legend(loc="lower center", bbox_to_anchor=(0.5, 1.0), ncol=4, fontsize=7, frameon=False,
              handlelength=1.2, columnspacing=1.2)
    fig.tight_layout()
    save(fig, out, "power")


def plot_throughput(R, out):
    wm = read_csv(os.path.join(R, "workloads.csv"))
    th = read_csv(os.path.join(R, "throughput.csv"))
    ed = read_csv(os.path.join(R, "edlib.csv"))

    def edlib(name, procs):
        for r in ed:
            if r["workload"] == name and r["error_rate_pct"] == "all" and r["processes"] == str(procs):
                return float(r["tasks_per_s"])
        raise KeyError(name)

    names = ["S70", "L80", "T16K"]
    series = [
        ("chip, measured (8-bit stream)", [val(wm, "workload", n, "tasks_per_s") for n in names]),
        ("array fed at its own rate (model)", [val(th, "workload", n, "core_tasks_per_s") for n in names]),
        ("Edlib, 1 process", [edlib(n, 1) for n in names]),
        ("Edlib, 12 processes", [edlib(n, 12) for n in names]),
        ("Edlib, 32 processes", [edlib(n, 32) for n in names]),
    ]
    fig, ax = plt.subplots(figsize=(W, 2.5))
    bw = 0.15
    for i, (lab, vals) in enumerate(series):
        xs = [j + (i - 2) * (bw + 0.012) for j in range(len(names))]
        ax.bar(xs, vals, width=bw, color=SLOTS[i], edgecolor="white", linewidth=0.8, label=lab)
        if i == 0:
            for x, v in zip(xs, vals):
                ax.text(x, v * 1.15, human(v), ha="center", va="bottom", fontsize=6.5, color=INK)
    ax.set_yscale("log")
    ax.set_ylim(1e4, 1e8)
    ax.yaxis.set_major_formatter(FuncFormatter(human))
    ax.set_xticks(range(len(names)), [f"{n}" for n in names], fontsize=8)
    ax.set_ylabel("tasks per second", fontsize=7.5, color=INK2)
    style(ax, "y")
    ax.tick_params(axis="x", length=0, labelcolor=INK)
    ax.legend(loc="upper right", fontsize=6.8, frameon=False, ncol=1, handlelength=1.0)
    fig.tight_layout()
    save(fig, out, "throughput")


def plot_compare(R, out):
    c = read_csv(os.path.join(R, "compare_genasm.csv"))
    pick = [  # (item in compare_genasm.csv, label)
        ("area: DC logic (GenASM-DC 64 PEs; ours DC array + dc_ctrl)", "area, DC logic"),
        ("area: DC-SRAM 8 KB", "area, DC-SRAM (8 KB)"),
        ("area: DC logic + DC-SRAM (the accelerator)", "area, accelerator"),
        ("power: accelerator, S70 workload", "power, accelerator (S70)"),
        ("energy per DC cycle at full utilization (estimate)", "energy per DC cycle, full use (est.)"),
        ("DC cycles per task, S70 (m = 64, k = 6)", "DC cycles per task (S70)"),
        ("DC energy per task at the array rate, S70", "DC energy per task (S70)"),
    ]
    rows = [(lab, float(val(c, "item", it, "ours_over_genasm_hp")), float(val(c, "item", it, "ours_over_genasm_lp")))
            for it, lab in pick]
    fig, ax = plt.subplots(figsize=(W, 2.4))
    y = list(range(len(rows)))[::-1]
    # Bars grow from 1x (parity) towards the ratio, on a log axis.
    ax.barh(y, [abs(r[1] - 1) for r in rows], left=[min(r[1], 1) for r in rows], height=0.6, color=SLOTS[0],
            edgecolor="white", linewidth=1)
    ax.set_xscale("log")
    ax.set_xlim(0.3, 300)
    ax.axvline(1, color=INK2, lw=0.8)
    for yi, (lab, hp, lp) in zip(y, rows):
        txt = f"{hp:.2g}×" if abs(hp - lp) < 1e-9 else f"{hp:.2g}× (LP scaling {lp:.2g}×)"
        ax.text(max(hp, 1) * 1.12, yi, txt, va="center", fontsize=6.8, color=INK)
    ax.set_yticks(y, [r[0] for r in rows], fontsize=7.5)
    ax.xaxis.set_major_formatter(FuncFormatter(lambda x, _: f"{x:g}×"))
    ax.set_xlabel("ours ÷ GenASM's Table 1 scaled to 16 nm (HP scaling); below 1×, ours is smaller",
                  fontsize=7, color=INK2)
    style(ax)
    fig.tight_layout()
    save(fig, out, "compare")


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--results", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    plot_area(a.results, a.out)
    plot_power(a.results, a.out)
    plot_throughput(a.results, a.out)
    plot_compare(a.results, a.out)
    print(f"[plots] area, power, throughput, compare written to {a.out} (pdf and png)")


if __name__ == "__main__":
    main()
