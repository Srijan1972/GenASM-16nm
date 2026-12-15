#!/usr/bin/env python3
"""Layout of the chip of record from its routed DEF (M3 task H3-3): die, core box, pad ring, bumps, the
8 DC-SRAM macros and the PLL as plain boxes, and every logic cell as a dot coloured by block. No cell
internals and no GDS: only placements from the DEF and macro sizes from the LEF SIZE statements.
Decap, filler, tap and boundary cells are left out. Writes a PDF and a PNG of the same name.

    /tmp/$USER/plotenv/bin/python -I docs/report/figures/src/layout.py \\
        --def $HOME/ASOC/Project/GenASM-16nm/runs/m1/pnr/genasm_top/outputs/genasm_top.def.gz \\
        --lef $PDK_ROOT/stdio/LEF/N16ADFP_StdIO.lef $PDK_ROOT/bondpad/LEF/N16ADFP_BondPad.lef \\
              $PDK_ROOT/sram/LEF/N16ADFP_SRAM_100a.lef $PDK_ROOT/pll/LEF/lef/n16adfp_pll_100a_10lm.lef \\
        --out docs/report/figures/layout.pdf
"""

import argparse
import gzip
import re

import matplotlib

matplotlib.use("Agg")
matplotlib.rcParams["font.family"] = "Liberation Sans"
matplotlib.rcParams["pdf.fonttype"] = 42
import matplotlib.patches as mpatches  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402

PHYSICAL = re.compile(r"^(DCAP|FILL|TAPCELL|BOUNDARY_|PFILLER)")
# Categorical slots 1-3 of the reference palette (validated, all pairs, light surface).
BLOCKS = [
    ("DC array (64 PEs)", "u_genasm_core/u_dc_array/", "#257de0"),
    ("DC controller and DC-SRAM logic", ("u_genasm_core/u_dc_ctrl/", "u_genasm_core/u_dc_sram/"), "#f47230"),
    ("streams, SPI, clocks, resets", "", "#00b894"),
]
INK, INK2, RULE = "#191919", "#666666", "#9c9c9c"


def lef_sizes(paths, wanted):
    size, cur = {}, None
    for p in paths:
        with open(p, errors="replace") as f:
            for line in f:
                m = re.match(r"\s*MACRO\s+(\S+)", line)
                if m:
                    cur = m.group(1)
                    continue
                m = re.match(r"\s*SIZE\s+([\d.]+)\s+BY\s+([\d.]+)", line)
                if m and cur in wanted and cur not in size:
                    size[cur] = (float(m.group(1)), float(m.group(2)))
    return size


def read_def(path):
    op = gzip.open if path.endswith(".gz") else open
    with op(path, "rt") as f:
        text = f.read()
    dbu = float(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
    die = [float(v) / dbu for v in re.search(r"DIEAREA \( (\d+) (\d+) \) \( (\d+) (\d+) \)", text).groups()]
    core = [float(re.search(rf"FE_CORE_BOX_{k} REAL ([\d.]+)", text).group(1)) for k in ("LL_X", "LL_Y", "UR_X", "UR_Y")]
    body = text[text.index("\nCOMPONENTS"):text.index("END COMPONENTS")]
    comps = []
    for m in re.finditer(r"^\s*- (\S+) (\S+)(.*?);", body, re.M | re.S):
        name, cell, rest = m.groups()
        pm = re.search(r"\+ (?:PLACED|FIXED|COVER) \( (-?\d+) (-?\d+) \) (\S+)", rest)
        if pm:
            comps.append((name, cell, float(pm.group(1)) / dbu, float(pm.group(2)) / dbu, pm.group(3)))
    return die, core, comps


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--def", dest="deff", required=True)
    ap.add_argument("--lef", nargs="+", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    die, core, comps = read_def(a.deff)
    big = {c for _, c, *_ in comps if not c.endswith(("LVT", "BWP20P90")) and "BWP" not in c and not PHYSICAL.match(c)}
    big |= {c for _, c, *_ in comps if c.startswith("PFILLER")}
    size = lef_sizes(a.lef, big)

    fig, ax = plt.subplots(figsize=(5.5, 5.5))
    ax.add_patch(mpatches.Rectangle((die[0], die[1]), die[2] - die[0], die[3] - die[1], fill=False, ec=INK, lw=0.8))
    ax.add_patch(mpatches.Rectangle((core[0], core[1]), core[2] - core[0], core[3] - core[1], fill=False,
                                    ec=RULE, lw=0.6, ls=(0, (4, 2))))

    pts = {label: ([], []) for label, _, _ in BLOCKS}
    sram = []
    for name, cell, x, y, orient in comps:
        if cell in size:
            w, h = size[cell]
            if orient in ("E", "W", "FE", "FW"):
                w, h = h, w
            if cell.startswith("PAD80"):           # bumps
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fill=False, ec="#c8c8c8", lw=0.3))
            elif cell.startswith("PFILLER") or cell == "PCORNER":
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fc="#ececec", ec="none"))
            elif cell.startswith("PDCDG"):          # signal pads
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fc="#8c8c8c", ec="white", lw=0.3))
            elif cell.startswith("PVDD") or cell.startswith("PVSS"):
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fc="#4d4d4d", ec="white", lw=0.3))
            elif cell.startswith("TS6"):
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fc="white", ec=INK, lw=0.7))
                sram.append((x, y, w, h))
            elif cell == "N16ADFP_PLL":
                ax.add_patch(mpatches.Rectangle((x, y), w, h, fc="white", ec=INK, lw=0.7))
                ax.text(x + w / 2, y + h / 2, "PLL", ha="center", va="center", fontsize=8, color=INK)
            continue
        if "BWP" not in cell or PHYSICAL.match(cell):
            continue
        label = BLOCKS[-1][0]
        for lab, prefix, _ in BLOCKS[:-1]:
            if name.startswith(prefix if isinstance(prefix, tuple) else (prefix,)):
                label = lab
                break
        pts[label][0].append(x)
        pts[label][1].append(y)

    for label, _, color in BLOCKS:
        xs, ys = pts[label]
        ax.scatter(xs, ys, s=0.15, c=color, marker="s", linewidths=0, rasterized=True,
                   label=f"{label} ({len(xs):,} cells)")
    if sram:
        x0 = min(s[0] for s in sram)
        x1 = max(s[0] + s[2] for s in sram)
        y1 = max(s[1] + s[3] for s in sram)
        ax.text((x0 + x1) / 2, y1 + 12, "DC-SRAM: 8 × 1 KB", ha="center", va="bottom", fontsize=8, color=INK)

    ax.text(die[2] / 2, die[1] + 60, "pad ring: 31 signal pads (grey), 5 supply pads (dark); open squares: 98 bumps",
            ha="center", va="center", fontsize=6.5, color=INK2)
    ax.text(core[0] + 6, core[3] - 6, "core box", ha="left", va="top", fontsize=6.5, color=INK2)
    ax.set_xlim(die[0] - 10, die[2] + 10)
    ax.set_ylim(die[1] - 10, die[3] + 10)
    ax.set_aspect("equal")
    ax.set_xlabel("µm", fontsize=7, color=INK2)
    ax.tick_params(labelsize=6.5, colors=INK2, length=2)
    for s in ax.spines.values():
        s.set_visible(False)
    leg = ax.legend(loc="upper center", bbox_to_anchor=(0.5, -0.07), ncol=1, fontsize=7, frameon=False,
                    markerscale=18, handletextpad=0.4)
    for t in leg.get_texts():
        t.set_color(INK)
    fig.tight_layout()
    fig.savefig(a.out, dpi=300)
    fig.savefig(a.out.rsplit(".", 1)[0] + ".png", dpi=200)
    print({k: len(v[0]) for k, v in pts.items()}, {c: size[c] for c in sorted(size)})


if __name__ == "__main__":
    main()
