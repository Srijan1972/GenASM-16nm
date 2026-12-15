#!/usr/bin/env python3
"""Milestones as planned in the proposal (Fig. 3, Oct 22) against the dates they happened (git tags,
docs/milestones/), for the report's section 6 (M3 S3-4). Writes a PDF and a PNG of the same name.

    /tmp/$USER/plotenv/bin/python -I docs/report/figures/src/milestones.py --out docs/report/figures/milestones.pdf
"""

import argparse
import datetime as dt

import matplotlib

matplotlib.use("Agg")
matplotlib.rcParams["font.family"] = "Liberation Sans"
matplotlib.rcParams["pdf.fonttype"] = 42
import matplotlib.dates as mdates  # noqa: E402
import matplotlib.pyplot as plt  # noqa: E402

D = lambda m, d: dt.date(2026, m, d)  # noqa: E731

PLANNED = [  # proposal, Fig. 3: (date, label, label above the line)
    (D(11, 18), "M1 filter", True),
    (D(12, 4), "M2 aligner", True),
    (D(12, 11), "M3 final", True),
    (D(12, 15), "report", True),
    (D(12, 18), "present", True),
]
ACTUAL = [  # tags and milestone files
    (D(11, 19), "repository", True),
    (D(11, 28), "spec v1.0", True),
    (D(12, 3), "pc-v1", True),
    (D(12, 10), "M0 pipe-\ncleaner", False),
    (D(12, 14), "M1 filter", True),
    (D(12, 15), "M3, report", False),
    (D(12, 18), "present", True),
]
PLAN_COLOR, ACT_COLOR = "#7a7a7a", "#1f5fa8"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    fig, ax = plt.subplots(figsize=(5.5, 1.55))
    for y, rows, color in ((1.0, PLANNED, PLAN_COLOR), (0.0, ACTUAL, ACT_COLOR)):
        ax.plot([D(11, 15), D(12, 19)], [y, y], color="#c8c8c8", lw=0.8, zorder=1)
        for d, t, up in rows:
            ax.scatter([d], [y], marker="D", s=22, color=color, zorder=3)
            ax.annotate(t, (d, y), xytext=(0, 6 if up else -7), textcoords="offset points",
                        ha="center", va="bottom" if up else "top", fontsize=6.3, linespacing=1.0)
    ax.annotate("M2 not built", (D(12, 4), 0.0), xytext=(0, -7), textcoords="offset points", ha="center",
                va="top", fontsize=6.3, color="#b03a2e", style="italic")
    ax.plot([D(12, 4)], [0.0], marker="x", color="#b03a2e", ms=4, mew=1.0)
    ax.set_yticks([0.0, 1.0])
    ax.set_yticklabels(["actual", "proposal\n(Oct 22)"], fontsize=7)
    ax.set_ylim(-0.75, 1.65)
    ax.set_xlim(D(11, 13), D(12, 21))
    ax.xaxis.set_major_locator(mdates.WeekdayLocator(byweekday=mdates.MO))
    ax.xaxis.set_major_formatter(mdates.DateFormatter("%b %d"))
    ax.tick_params(axis="x", labelsize=6.5, length=2)
    ax.tick_params(axis="y", length=0)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    fig.tight_layout(pad=0.2)
    fig.savefig(args.out)
    if args.out.endswith(".pdf"):
        fig.savefig(args.out[:-4] + ".png", dpi=220)


if __name__ == "__main__":
    main()
