#!/usr/bin/env python3
"""Block diagram of the M1 chip genasm_top for the report (M3 S3-4), with the cell area of each
block from results/m3/chip_area.csv. Drawn at its printed size (5.5 in wide), in points, so the
text sizes are the sizes on the page. Writes a PDF and a PNG of the same name.

    uv venv /tmp/$USER/plotenv && VIRTUAL_ENV=/tmp/$USER/plotenv uv pip install matplotlib
    /tmp/$USER/plotenv/bin/python -I docs/report/figures/src/block_diagram.py \
        --area results/m3/chip_area.csv --out docs/report/figures/block_diagram.pdf
"""

import argparse
import csv

import matplotlib

matplotlib.use("Agg")
matplotlib.rcParams["font.family"] = "Liberation Sans"
matplotlib.rcParams["pdf.fonttype"] = 42
import matplotlib.pyplot as plt  # noqa: E402
from matplotlib.patches import FancyArrowPatch, Rectangle  # noqa: E402

CORE = "#dbe8f6"      # our RTL on clk_core
CDC = "#dff0d8"       # our RTL with a clock-domain crossing (stream clock, SPI clock)
IP = "#d4d4d4"        # TSMC macro
EDGE = "#303030"
FS = 6.5              # body text (pt)
LH = 7.6              # line pitch (pt)
W_PT, H_PT = 396, 292  # figure size in points (5.5 x 4.06 in)


def areas(path):
    with open(path, newline="") as f:
        return {r["block"]: float(r["area_um2"]) for r in csv.DictReader(f)}


def box(ax, x, y, w, h, title, lines, color, hatch=None):
    ax.add_patch(Rectangle((x, y), w, h, facecolor=color, edgecolor=EDGE, lw=0.7, hatch=hatch))
    ax.text(x + w / 2, y + h - 3, title, ha="center", va="top", fontsize=FS + 0.8, weight="bold",
            bbox=dict(facecolor=color, edgecolor="none", pad=0.3) if hatch else None)
    for i, t in enumerate(lines):
        ax.text(x + w / 2, y + h - 13 - i * LH, t, ha="center", va="top", fontsize=FS,
                bbox=dict(facecolor=color, edgecolor="none", pad=0.2) if hatch else None)


def arrow(ax, p, q, both=False, dashed=False):
    ax.add_patch(FancyArrowPatch(p, q, arrowstyle="<|-|>" if both else "-|>", mutation_scale=6, lw=0.7,
                                 color=EDGE, ls=(0, (3, 2)) if dashed else "-", shrinkA=0, shrinkB=0))


def label(ax, x, y, t, ha="center", va="center", fs=FS - 0.5, bg=True):
    ax.text(x, y, t, ha=ha, va=va, fontsize=fs, linespacing=1.1,
            bbox=dict(facecolor="white", edgecolor="none", pad=0.3) if bg else None)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--area", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()
    a = areas(args.area)

    def mm2(key):
        return f"{a[key] / 1e6:.4f} mm²" if key in a else ""

    fig = plt.figure(figsize=(W_PT / 72, H_PT / 72))
    ax = fig.add_axes([0, 0, 1, 1])
    ax.set_xlim(0, W_PT)
    ax.set_ylim(-20, H_PT - 20)
    ax.axis("off")

    # pad ring and core box
    ax.add_patch(Rectangle((40, 22), 316, 226, facecolor="#f0f0f0", edgecolor=EDGE, lw=1.0, hatch="////"))
    ax.add_patch(Rectangle((48, 30), 300, 210, facecolor="white", edgecolor=EDGE, lw=0.6))
    label(ax, 262, 244, "pad ring: 31 signal pads, 5 supply pads, 98 bumps", fs=FS - 0.8)

    # column 1: clocks and resets
    box(ax, 54, 180, 52, 52, "PLL", ["N16ADFP_PLL", "25 MHz → 1 GHz", mm2("macro:N16ADFP_PLL")], IP)
    box(ax, 54, 96, 52, 58, "clk_rst_gen", ["bypass mux", "(25 MHz ref.),", "reset sync,", "clk_core"], CORE)
    arrow(ax, (80, 180), (80, 154))

    # column 2: streams and controller
    box(ax, 118, 198, 74, 36, "stream_tx", ["async FIFO 8×8 bits", "4-byte result", mm2("stream_tx")], CDC)
    box(ax, 118, 100, 74, 76, "dc_ctrl", ["loader: 2 task slots,", "bitmasks PM[A,C,G,T]", "runner: text tokens",
                                        "i = n−1 … 0", "result: hit/miss, ed", mm2("dc_ctrl")], CORE)
    box(ax, 118, 36, 74, 38, "stream_rx", ["async FIFO 8×8 bits", "header parse, unpack", mm2("stream_rx")], CDC)

    # column 3: array and SRAM
    box(ax, 214, 152, 74, 82, "dc_array", ["64 × dc_pe, linear", "PE d computes R[d]", "64-bit bitvectors",
                                         "1 text base per cycle", mm2("dc_array")], CORE)
    for i in range(16):
        ax.add_patch(Rectangle((218.5 + i * 4.1, 156), 3.2, 6, facecolor="white", edgecolor=EDGE, lw=0.3))
    box(ax, 214, 36, 74, 94, "dc_sram", ["8 × TS6 128×64 (1R1W)", "2 halves = 2 task", "slots of 16,384 bases",
                                       mm2("dc_sram")], CORE)
    for i in range(8):
        ax.add_patch(Rectangle((218.5 + i * 8.3, 40), 6.6, 24, facecolor=IP, edgecolor=EDGE, lw=0.4))

    # column 4: SPI and registers
    box(ax, 298, 84, 46, 112, "spi_slave", ["+ registers:", "ID, CTRL,", "STATUS,", "counters,", "cycle counts,",
                                          "DC-SRAM", "read", mm2("spi")], CDC)

    # connections inside the core
    arrow(ax, (155, 74), (155, 100))
    label(ax, 170, 87, "tokens")
    arrow(ax, (155, 176), (155, 198))
    label(ax, 170, 187, "result")
    arrow(ax, (192, 170), (214, 170))
    label(ax, 203, 175.5, "tokens", fs=FS - 1.2)
    arrow(ax, (214, 158), (192, 158))
    label(ax, 203, 153, "result", fs=FS - 1.2)
    arrow(ax, (192, 118), (214, 118), both=True)
    label(ax, 203, 108, "text\nwords", fs=FS - 1.2)
    arrow(ax, (298, 141), (192, 141), both=True, dashed=True)
    label(ax, 251, 141, "status, counters", fs=FS - 1.0)
    arrow(ax, (106, 125), (118, 125))

    # pads
    arrow(ax, (155, 6), (155, 36))
    label(ax, 155, 3, "si_data[7:0], si_valid, si_ready, stream_clk", va="top", bg=False)
    arrow(ax, (155, 234), (155, 264))
    label(ax, 155, 266, "so_data[7:0], so_valid, so_ready", va="bottom", bg=False)
    arrow(ax, (4, 205), (54, 205))
    label(ax, 22, 220, "ref_clk,\npll_pd,\npll_lock", bg=False, fs=FS - 1.0)
    arrow(ax, (4, 120), (54, 120))
    label(ax, 22, 135, "rst_n,\npll_bypass,\nheartbeat", bg=False, fs=FS - 1.0)
    arrow(ax, (344, 141), (392, 141), both=True)
    label(ax, 376, 153, "SPI\n(4 pads)", bg=False, fs=FS - 1.0)

    # legend
    for x, c, h, t in [(40, CORE, None, "our RTL, core clock (1 GHz)"),
                       (150, CDC, None, "our RTL, clock crossing (stream, SPI)"),
                       (290, IP, None, "TSMC macro")]:
        ax.add_patch(Rectangle((x, -16), 9, 6, facecolor=c, edgecolor=EDGE, lw=0.4, hatch=h))
        ax.text(x + 12, -13, t, fontsize=FS - 0.5, va="center")

    fig.savefig(args.out)
    if args.out.endswith(".pdf"):
        fig.savefig(args.out[:-4] + ".png", dpi=220)


if __name__ == "__main__":
    main()
