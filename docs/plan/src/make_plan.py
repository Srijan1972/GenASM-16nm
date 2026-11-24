#!/usr/bin/env python3
"""Generate the GenASM-on-N16ADFP execution plan PDF (reportlab)."""
import sys
from reportlab.lib.pagesizes import letter
from reportlab.lib.units import inch
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.enums import TA_LEFT, TA_CENTER
from reportlab.platypus import (BaseDocTemplate, PageTemplate, Frame, Paragraph, Spacer, Table,
                                TableStyle, Preformatted, KeepTogether, PageBreak, CondPageBreak,
                                Flowable)
from reportlab.platypus.tableofcontents import TableOfContents
from reportlab.graphics.shapes import Drawing, Rect, String, Line, Polygon
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.lib.fonts import addMapping

OUT = sys.argv[1] if len(sys.argv) > 1 else "plan.pdf"

# ---------------------------------------------------------------- fonts
F = "/usr/share/fonts/"
pdfmetrics.registerFont(TTFont("Sans", F + "liberation-sans/LiberationSans-Regular.ttf"))
pdfmetrics.registerFont(TTFont("Sans-B", F + "liberation-sans/LiberationSans-Bold.ttf"))
pdfmetrics.registerFont(TTFont("Sans-I", F + "liberation-sans/LiberationSans-Italic.ttf"))
pdfmetrics.registerFont(TTFont("Sans-BI", F + "liberation-sans/LiberationSans-BoldItalic.ttf"))
pdfmetrics.registerFont(TTFont("Mono", F + "dejavu-sans-mono-fonts/DejaVuSansMono.ttf"))
pdfmetrics.registerFont(TTFont("Mono-B", F + "dejavu-sans-mono-fonts/DejaVuSansMono-Bold.ttf"))
addMapping("Sans", 0, 0, "Sans"); addMapping("Sans", 1, 0, "Sans-B")
addMapping("Sans", 0, 1, "Sans-I"); addMapping("Sans", 1, 1, "Sans-BI")
addMapping("Mono", 0, 0, "Mono"); addMapping("Mono", 1, 0, "Mono-B")
addMapping("Mono", 0, 1, "Mono"); addMapping("Mono", 1, 1, "Mono-B")

# ---------------------------------------------------------------- palette
INK = colors.HexColor("#1E293B")
MUTED = colors.HexColor("#5B6678")
ACCENT = colors.HexColor("#1D4ED8")
RULE = colors.HexColor("#CBD5E1")
HEAD_BG = colors.HexColor("#EEF2F7")
ZEBRA = colors.HexColor("#F8FAFC")
CODE_BG = colors.HexColor("#F4F6F9")
WARN_BG, WARN_BD = colors.HexColor("#FFF7E6"), colors.HexColor("#C2410C")
TIP_BG, TIP_BD = colors.HexColor("#EEF4FF"), colors.HexColor("#1D4ED8")
OWNER_COL = {
    "Srijan": colors.HexColor("#2563EB"),
    "Lixuan": colors.HexColor("#0F9D74"),
    "Haseeb": colors.HexColor("#D97706"),
    "Shared": colors.HexColor("#7C3AED"),
}

# ---------------------------------------------------------------- styles
base = ParagraphStyle("base", fontName="Sans", fontSize=9.4, leading=13.1, textColor=INK,
                      spaceAfter=5)
S = {
    "body": base,
    "small": ParagraphStyle("small", parent=base, fontSize=8.2, leading=11, spaceAfter=3),
    "cell": ParagraphStyle("cell", parent=base, fontSize=8.1, leading=10.4, spaceAfter=0),
    "cellb": ParagraphStyle("cellb", parent=base, fontName="Sans-B", fontSize=8.1, leading=10.4,
                            spaceAfter=0),
    "cellm": ParagraphStyle("cellm", parent=base, fontName="Mono", fontSize=7.2, leading=9.6,
                            spaceAfter=0),
    "H1": ParagraphStyle("H1", parent=base, fontName="Sans-B", fontSize=15, leading=19,
                         textColor=INK, spaceBefore=6, spaceAfter=7, keepWithNext=1),
    "H2": ParagraphStyle("H2", parent=base, fontName="Sans-B", fontSize=11.2, leading=14.5,
                         textColor=ACCENT, spaceBefore=9, spaceAfter=4, keepWithNext=1),
    "H3": ParagraphStyle("H3", parent=base, fontName="Sans-B", fontSize=9.6, leading=12.5,
                         spaceBefore=6, spaceAfter=2, keepWithNext=1),
    "title": ParagraphStyle("title", parent=base, fontName="Sans-B", fontSize=21, leading=25,
                            spaceAfter=4),
    "subtitle": ParagraphStyle("subtitle", parent=base, fontSize=11.5, leading=15,
                               textColor=MUTED, spaceAfter=8),
    "meta": ParagraphStyle("meta", parent=base, fontSize=8.6, leading=12, textColor=MUTED,
                           spaceAfter=1),
    "bullet": ParagraphStyle("bullet", parent=base, leftIndent=12, bulletIndent=2, spaceAfter=2.5),
    "bullet2": ParagraphStyle("bullet2", parent=base, fontSize=8.8, leading=12, leftIndent=24,
                              bulletIndent=14, spaceAfter=1.5),
    "caption": ParagraphStyle("caption", parent=base, fontSize=8, leading=10.5, textColor=MUTED,
                              spaceBefore=3, spaceAfter=8),
    "code": ParagraphStyle("code", fontName="Mono", fontSize=7.0, leading=8.5, textColor=INK),
    "toc1": ParagraphStyle("toc1", parent=base, fontSize=9.2, leading=12.5, leftIndent=0,
                           spaceAfter=0),
}

W = letter[0] - 2 * 0.72 * inch  # frame width


def P(t, st="body"):
    return Paragraph(t, S[st])


def B(items, st="bullet"):
    out = []
    for it in items:
        out.append(Paragraph(it, S[st], bulletText="•"))
    return out


def M(t):
    """inline mono"""
    return f'<font name="Mono" size="8.2">{t}</font>'


def table(rows, widths, head=True, zebra=True, mono_cols=(), bold_first=False, fs=None,
          valign="TOP", pad=3.2):
    data = []
    for r_i, row in enumerate(rows):
        cells = []
        for c_i, c in enumerate(row):
            if isinstance(c, Flowable) or isinstance(c, list):
                cells.append(c)
                continue
            if r_i == 0 and head:
                st = "cellb"
            elif c_i in mono_cols:
                st = "cellm"
            elif bold_first and c_i == 0:
                st = "cellb"
            else:
                st = "cell"
            cells.append(Paragraph(str(c), S[st]))
        data.append(cells)
    t = Table(data, colWidths=widths, repeatRows=1 if head else 0)
    style = [
        ("VALIGN", (0, 0), (-1, -1), valign),
        ("LEFTPADDING", (0, 0), (-1, -1), pad + 0.6),
        ("RIGHTPADDING", (0, 0), (-1, -1), pad + 0.6),
        ("TOPPADDING", (0, 0), (-1, -1), pad),
        ("BOTTOMPADDING", (0, 0), (-1, -1), pad),
        ("LINEBELOW", (0, 0), (-1, -1), 0.4, RULE),
        ("LINEABOVE", (0, 0), (-1, 0), 0.8, INK),
        ("LINEBELOW", (0, -1), (-1, -1), 0.8, INK),
    ]
    if head:
        style += [("BACKGROUND", (0, 0), (-1, 0), HEAD_BG), ("LINEBELOW", (0, 0), (-1, 0), 0.6, INK)]
    if zebra:
        for i in range(1 if head else 0, len(data)):
            if (i % 2 == 0):
                style.append(("BACKGROUND", (0, i), (-1, i), ZEBRA))
    t.setStyle(TableStyle(style))
    return t


def callout(title, body_flowables, kind="tip"):
    bg, bd = (TIP_BG, TIP_BD) if kind == "tip" else (WARN_BG, WARN_BD)
    inner = [Paragraph(f'<font color="{bd.hexval().replace("0x", "#")}"><b>{title}</b></font>',
                       ParagraphStyle("ct", parent=base, fontSize=9.2, spaceAfter=3))]
    inner += body_flowables
    t = Table([[inner]], colWidths=[W])
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), bg),
        ("LINEBEFORE", (0, 0), (0, -1), 2.6, bd),
        ("LEFTPADDING", (0, 0), (-1, -1), 9), ("RIGHTPADDING", (0, 0), (-1, -1), 9),
        ("TOPPADDING", (0, 0), (-1, -1), 6), ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
    ]))
    return t


def code(text, width=None):
    pre = Preformatted(text.strip("\n"), S["code"])
    t = Table([[pre]], colWidths=[width or W])
    t.setStyle(TableStyle([
        ("BACKGROUND", (0, 0), (-1, -1), CODE_BG),
        ("BOX", (0, 0), (-1, -1), 0.4, RULE),
        ("LEFTPADDING", (0, 0), (-1, -1), 7), ("RIGHTPADDING", (0, 0), (-1, -1), 7),
        ("TOPPADDING", (0, 0), (-1, -1), 5), ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
    ]))
    return t


# ---------------------------------------------------------------- figures
def gantt():
    weeks = 8
    label_w, owner_w = 196, 62
    grid_x0 = label_w + owner_w
    grid_w = W - grid_x0 - 4
    wk = grid_w / weeks
    row_h = 11.6
    groups = [
        ("Setup and specification", [
            ("Private repo, env scripts, make targets", "Shared", 0.0, 0.6),
            ("Spec: pads, register map, stream format, SRAM map", "Shared", 0.0, 1.0),
            ("Golden model build + bitvector dump instrumentation", "Lixuan", 0.0, 1.5),
            ("Pipe-cleaner chip through full signoff (M0)", "Haseeb", 0.0, 2.5),
            ("Floorplan study with the real macro set", "Haseeb", 1.5, 3.0),
        ]),
        ("Design (RTL)", [
            ("Param package, SRAM wrappers, clock/reset gen", "Srijan", 0.5, 1.5),
            ("SPI slave, stream RX/TX, async FIFOs", "Srijan", 1.0, 2.5),
            ("DC PE and 64-PE cyclic array", "Srijan", 1.0, 2.5),
            ("DC controller (window sequencer) + DC-SRAM", "Srijan", 2.0, 3.5),
            ("TB-SRAM banks, TB engine, CIGAR emit", "Srijan", 3.5, 5.5),
            ("Scrooge TB memory (stretch, separate GDS)", "Srijan", 5.5, 7.0),
        ]),
        ("Verification", [
            ("BFMs + unit testbenches against C dumps", "Lixuan", 1.0, 3.5),
            ("M1 chip-level tests through the pads", "Lixuan", 3.0, 4.0),
            ("M1 LEC + SDF gate-level sim", "Lixuan", 3.5, 4.0),
            ("Bit-exact CIGAR regression", "Lixuan", 4.0, 6.0),
            ("Edlib, Shouji, PBSIM/Mason datasets", "Lixuan", 4.5, 6.5),
            ("M2/M3 LEC + GLS; activity files for power", "Lixuan", 5.5, 7.0),
        ]),
        ("Integration", [
            ("Integrate M1: DC array + controller + I/O", "Shared", 3.0, 3.75, "Srijan, Lixuan"),
            ("Integrate TB engine and TB-SRAMs with DC chip", "Shared", 5.0, 5.75, "Srijan, Lixuan"),
            ("Chip-level iteration (timing / congestion fixes)", "Shared", 5.0, 6.5, "Srijan, Haseeb"),
        ]),
        ("Physical design", [
            ("M1 synthesis, P&R, signoff", "Haseeb", 3.0, 4.0),
            ("M2 P&R, timing closure, signoff", "Haseeb", 4.5, 6.0),
            ("M3 1 GHz push, Voltus power, final signoff", "Haseeb", 6.0, 7.0),
        ]),
        ("Evaluation and reporting", [
            ("GACT in our flow (BRAM remap, syn, P&R)", "Shared", 4.5, 7.0, "Lixuan, Haseeb"),
            ("CPU baselines (Edlib, Minimap2)", "Lixuan", 5.0, 6.0),
            ("Results tables and plots", "Shared", 6.5, 7.5, "All"),
            ("Write report", "Shared", 6.5, 8.0, "All"),
            ("Slides and rehearsal", "Shared", 7.25, 8.0, "All"),
        ]),
    ]
    milestones = [(2.5, "M0"), (4.0, "M1"), (6.0, "M2"), (7.0, "M3"), (8.0, "Final")]
    n_rows = sum(len(g[1]) + 1 for g in groups)
    head_h = 40
    H = head_h + n_rows * row_h + 26
    d = Drawing(W, H)
    top = H - head_h
    # week header
    for i in range(weeks):
        x = grid_x0 + i * wk
        d.add(Rect(x, top + 2, wk, 14, fillColor=HEAD_BG, strokeColor=colors.white, strokeWidth=1))
        d.add(String(x + wk / 2, top + 6, f"Wk {i + 1}", fontName="Sans-B", fontSize=7.4,
                     fillColor=INK, textAnchor="middle"))
    d.add(String(0, top + 6, "Task", fontName="Sans-B", fontSize=7.6, fillColor=INK))
    d.add(String(label_w, top + 6, "Owner", fontName="Sans-B", fontSize=7.6, fillColor=INK))
    # milestone labels above the week header
    for (w_, name) in milestones:
        x = grid_x0 + w_ * wk
        d.add(String(min(x, grid_x0 + grid_w - 8), top + 27, name, fontName="Sans-B",
                     fontSize=7, fillColor=colors.HexColor("#B91C1C"), textAnchor="middle"))
    y = top - 2
    body_top = y
    for gname, tasks in groups:
        y -= row_h
        d.add(String(0, y + 3.2, gname, fontName="Sans-B", fontSize=7.8, fillColor=ACCENT))
        d.add(Line(0, y + row_h - 0.5, W - 4, y + row_h - 0.5, strokeColor=RULE, strokeWidth=0.4))
        for t in tasks:
            name, owner, s, e = t[:4]
            olabel = t[4] if len(t) > 4 else owner
            y -= row_h
            d.add(String(6, y + 3.3, name, fontName="Sans", fontSize=7.3, fillColor=INK))
            d.add(String(label_w, y + 3.3, olabel, fontName="Sans", fontSize=7.0, fillColor=MUTED))
            c = OWNER_COL[owner]
            d.add(Rect(grid_x0 + s * wk + 1, y + 2.2, max((e - s) * wk - 2, 3), row_h - 4.6,
                       fillColor=c, strokeColor=None, rx=1.5, ry=1.5))
    bottom = y
    # vertical week lines
    for i in range(weeks + 1):
        x = grid_x0 + i * wk
        d.add(Line(x, bottom, x, body_top, strokeColor=RULE, strokeWidth=0.35))
    # milestone lines (stop below the week header) and diamonds (above it)
    for (w_, name) in milestones:
        x = grid_x0 + w_ * wk
        d.add(Line(x, bottom, x, body_top, strokeColor=colors.HexColor("#B91C1C"),
                   strokeWidth=0.7, strokeDashArray=[2, 1.6]))
        d.add(Polygon([x, top + 25, x + 3, top + 22, x, top + 19, x - 3, top + 22],
                      fillColor=colors.HexColor("#B91C1C"), strokeColor=None))
    # legend
    lx = 0
    ly = bottom - 16
    for nm, col in [("Srijan (RTL lead)", OWNER_COL["Srijan"]),
                    ("Lixuan (verification lead)", OWNER_COL["Lixuan"]),
                    ("Haseeb (physical design lead)", OWNER_COL["Haseeb"]),
                    ("Shared task (owners listed)", OWNER_COL["Shared"])]:
        d.add(Rect(lx, ly, 9, 7, fillColor=col, strokeColor=None))
        d.add(String(lx + 12, ly + 0.8, nm, fontName="Sans", fontSize=7.2, fillColor=INK))
        lx += 126
    return d


def flow_figure():
    H = 150
    d = Drawing(W, H)
    boxes = [
        ("RTL + sim", "Xcelium", "vs. C dumps"),
        ("Synthesis", "Genus", "NLDM .lib"),
        ("Place & route", "Innovus", "tech/cell/SRAM/IO LEF"),
        ("Extraction", "Quantus", "qrcTechFile"),
        ("STA + power", "Tempus / Voltus", "CCS .lib, SPEF"),
        ("Fill, DRC, LVS", "Calibre", "TSMC decks"),
    ]
    n = len(boxes)
    gap = 12
    bw = (W - gap * (n - 1)) / n
    bh = 46
    y = H - bh - 8
    for i, (a, b, c) in enumerate(boxes):
        x = i * (bw + gap)
        d.add(Rect(x, y, bw, bh, fillColor=HEAD_BG, strokeColor=INK, strokeWidth=0.6, rx=3, ry=3))
        d.add(String(x + bw / 2, y + bh - 13, a, fontName="Sans-B", fontSize=8, fillColor=INK,
                     textAnchor="middle"))
        d.add(String(x + bw / 2, y + bh - 25, b, fontName="Sans", fontSize=7.8, fillColor=ACCENT,
                     textAnchor="middle"))
        d.add(String(x + bw / 2, y + 7, c, fontName="Sans", fontSize=6.6, fillColor=MUTED,
                     textAnchor="middle"))
        if i < n - 1:
            ax = x + bw + 1
            d.add(Line(ax, y + bh / 2, ax + gap - 3, y + bh / 2, strokeColor=INK, strokeWidth=0.8))
            d.add(Polygon([ax + gap - 2, y + bh / 2, ax + gap - 6, y + bh / 2 + 2.6,
                           ax + gap - 6, y + bh / 2 - 2.6], fillColor=INK, strokeColor=None))
    # side checks row (non-overlapping spans: boxes 1-2 and 3-4)
    y2 = 20
    ch = 40
    checks = [
        (1, 2, "Conformal LEC", "RTL ↔ synthesized ↔ routed netlist", (1, 2)),
        (3, 4, "SDF gate-level sim (Xcelium)", "SDF → GLS → VCD/TCF → Voltus", (4,)),
    ]
    for (i0, i1, a, b, ties) in checks:
        x0 = i0 * (bw + gap)
        x1 = i1 * (bw + gap) + bw
        d.add(Rect(x0, y2, x1 - x0, ch, fillColor=colors.white, strokeColor=ACCENT, strokeWidth=0.6,
                   strokeDashArray=[3, 2], rx=3, ry=3))
        d.add(String((x0 + x1) / 2, y2 + ch - 15, a, fontName="Sans-B", fontSize=7.8,
                     fillColor=ACCENT, textAnchor="middle"))
        d.add(String((x0 + x1) / 2, y2 + 9, b, fontName="Sans", fontSize=7, fillColor=MUTED,
                     textAnchor="middle"))
        for i in ties:
            cx = i * (bw + gap) + bw / 2
            d.add(Line(cx, y, cx, y2 + ch, strokeColor=ACCENT, strokeWidth=0.5,
                       strokeDashArray=[1.5, 1.5]))
    # final output under the Calibre box
    x_last = (n - 1) * (bw + gap)
    cx = x_last + bw / 2
    d.add(Line(cx, y, cx, y2 + ch + 1, strokeColor=INK, strokeWidth=0.8))
    d.add(Polygon([cx, y2 + ch, cx - 2.6, y2 + ch + 4, cx + 2.6, y2 + ch + 4],
                  fillColor=INK, strokeColor=None))
    d.add(Rect(x_last, y2, bw, ch, fillColor=INK, strokeColor=None, rx=3, ry=3))
    d.add(String(cx, y2 + ch - 16, "Tagged GDS", fontName="Sans-B", fontSize=8,
                 fillColor=colors.white, textAnchor="middle"))
    d.add(String(cx, y2 + 9, "one per milestone", fontName="Sans", fontSize=7,
                 fillColor=colors.white, textAnchor="middle"))
    return d


# ---------------------------------------------------------------- doc template
class Doc(BaseDocTemplate):
    def __init__(self, fn, **kw):
        super().__init__(fn, **kw)
        frame = Frame(self.leftMargin, self.bottomMargin, self.width, self.height, id="f",
                      leftPadding=0, rightPadding=0, topPadding=0, bottomPadding=0)
        self.addPageTemplates([PageTemplate(id="p", frames=[frame], onPage=self._decor)])
        self._bm = 0

    def _decor(self, canv, doc):
        canv.saveState()
        canv.setStrokeColor(RULE)
        canv.setLineWidth(0.5)
        y = 0.52 * inch
        canv.line(doc.leftMargin, y + 9, doc.leftMargin + doc.width, y + 9)
        canv.setFont("Sans", 7.2)
        canv.setFillColor(MUTED)
        canv.drawString(doc.leftMargin, y,
                        "GenASM on TSMC N16 ADFP · team execution plan · contains TSMC-confidential "
                        "PDK details: keep inside the team, do not post publicly")
        canv.drawRightString(doc.leftMargin + doc.width, y, f"{doc.page}")
        canv.restoreState()

    def afterFlowable(self, fl):
        if isinstance(fl, Paragraph) and fl.style.name in ("H1", "H2"):
            txt = fl.getPlainText()
            import hashlib
            key = "h" + hashlib.md5(txt.encode()).hexdigest()[:10]
            self.canv.bookmarkPage(key)
            lvl = 0 if fl.style.name == "H1" else 1
            self.canv.addOutlineEntry(txt, key, level=lvl, closed=(lvl == 0 and False))
            if lvl == 0:
                self.notify("TOCEntry", (0, txt, self.page, key))


def H1(t):
    return P(t, "H1")


def H2(t):
    return P(t, "H2")


def H3(t):
    return P(t, "H3")


# ================================================================= CONTENT
story = []

# ---------------------------------------------------------------- title + summary
story += [
    P("GenASM on TSMC N16 ADFP", "title"),
    P("Execution plan: what we have to do, how the repository is organized, which server tools "
      "to use, and what we take from the PDK", "subtitle"),
    P("Team: Srijan Gupta (RTL lead) · Abdulhaseeb Khan (physical design lead) · Lixuan Xu "
      "(verification lead)", "meta"),
    P("Sources: Project_Proposal.pdf, the GenASM MICRO 2020 paper and C code, and a survey of "
      "ecs04.poly.edu and /ip/tsmc/tsmc16adfp (Nov 18, 2026). Schedule is given in relative weeks; "
      "the proposal's calendar dates are intentionally not used.", "meta"),
    Spacer(1, 8),
]

story += [
    H1("1  Summary"),
    P("We are rebuilding the GenASM accelerator from the paper in TSMC 16 nm: a 64-PE GenASM-DC "
      "systolic array on 64-bit bitvectors, a GenASM-TB traceback engine that emits CIGAR strings, "
      "about 100 KB of banked SRAM, an SPI slave and 8-bit streams inside an I/O ring. Each "
      "milestone ends in a DRC/LVS/STA-clean GDS: <b>M1</b> edit-distance filter, <b>M2</b> full "
      "aligner, <b>M3</b> final signoff and evaluation, with the Scrooge traceback memory as a "
      "stretch goal. That scope does not change. What the survey adds is a set of facts about the "
      "PDK and server that change how we build it:"),
]

findings = [
    ["#", "Finding", "What we do about it", "§"],
    ["1", "<b>No SRAM compiler.</b> The ADFP ships 10 fixed macros; the biggest single-port one is "
          "1 KB (128×64). The TB-SRAMs become <b>192 × TS1 128×64</b> macros (0.71 mm², 2.8× "
          "GenASM's 0.256 mm² in 28 nm). The count is set by write bandwidth (192 × 64-bit writes "
          "per cycle), not by capacity.",
     "Fix the macro map in week 1. Start floorplanning with a placeholder netlist. Report SRAM "
     "and logic area separately in the evaluation.", "7.1"],
    ["2", "<b>SRAM write energy threatens the 312 mW budget.</b> About 4.2 pJ per 128×64 write "
          "(TT .lib). With all 64 PEs active (k ≥ 64, long reads), TB-SRAM writes alone reach "
          "≈0.8 W while DC runs at 1 GHz.",
     "Gate CEB on idle PEs (d &gt; k). Run Voltus early. Scrooge (stretch) cuts writes 3×. "
     "Report energy per alignment.", "7.2"],
    ["3", "<b>The pads cannot run at 1 GHz.</b> PDCDG GPIO output delay is 0.6 to 2.3 ns at SS. "
          "The proposal's 1 GB/s stream is not achievable.",
     "Generate the 1 GHz core clock with the ADFP PLL. Put SPI and streams on a slow I/O clock "
     "(plan ~100 MHz) behind async FIFOs. 8 bits at ~125 MHz still matches GenASM's 105 to "
     "142 MB/s.", "7.3"],
    ["4", "<b>No asynchronous-set flip-flops.</b> Only DFCNQ (async clear). Bitap R vectors reset "
          "to all ones, and Genus fails with MAP-2 if they use an async reset (we hit this).",
     "Use synchronous reset for datapath registers, async-assert/sync-deassert only for "
     "control that resets to 0.", "7.4"],
    ["5", "<b>The SRAM read loop sets the 1 GHz critical path.</b> CLK→Q is ≈0.49 ns at SS, "
          "and TB's read → decide → next-address loop has to close in one cycle.",
     "Register SRAM inputs and outputs. Pipeline the 64-bank read mux. Keep a 2-cycle TB step "
     "as a fallback (≥ 500 MHz is the hard constraint).", "7.5"],
    ["6", "<b>TSMC ships a complete reference flow.</b> The ADFP Lab directory has working DC, "
          "Innovus, Calibre, QRC, PrimeTime and Voltus scripts for a full chip with PLL, pad ring "
          "and flip-chip bumps.",
     "Port it in weeks 1 and 2 on a pipe-cleaner chip, so the flow is proven before our RTL "
     "exists.", "6.6"],
    ["7", "<b>Every tool in the proposal is installed and licensed.</b> Genus synthesized a test "
          "block against the N16ADFP libraries on this server.",
     "Use the versions in §5. Run batch flows from scripts and use FastX for GUIs.", "5"],
]
story.append(table(findings, [16, 236, 226, 26], mono_cols=(), fs=None))
story.append(Spacer(1, 6))
toc = TableOfContents()
toc.levelStyles = [S["toc1"]]
toc.dotsMinLevel = 0
story += [CondPageBreak(2.2 * inch), H3("Contents"), toc]

# ---------------------------------------------------------------- 2. Work plan
story += [Spacer(1, 10), H1("2  What we have to do, milestone by milestone")]
story.append(P(
    "The milestone structure is the proposal's, plus an <b>M0 pipe-cleaner</b> at the start: a "
    "trivial chip (register block, one SRAM macro, PLL, pad ring) taken through the whole flow. "
    "Flow bring-up does not need our RTL, so physical design can start in week 1 instead of "
    "waiting for the M1 netlist. Every milestone ends with a tagged commit and a GDS that passes "
    "DRC, LVS and setup/hold at every corner."))


def ms_block(title, goal, rows, exit_):
    items = [H2(title), P(f"<b>Goal.</b> {goal}")]
    items.append(table([["Owner", "Task"]] + rows, [62, W - 62], bold_first=True))
    items.append(Spacer(1, 3))
    items.append(P(f"<b>Done when:</b> {exit_}", "small"))
    return items


story += ms_block(
    "M0  Infrastructure and pipe-cleaner chip  (weeks 1 to 2.5)",
    "Every flow stage runs in batch from the repo on a trivial design, so later milestones only "
    "swap the netlist.",
    [
        ["All", "Create the private repo with the layout in §4, env scripts and Makefile skeleton. "
                "Agree on naming, reset and clocking conventions."],
        ["All", "Write the spec: top-level ports and pad list, SPI register map, stream packet "
                "format, parameter set (NUM_PE = 64, W = 64, O = 24, K_MAX), SRAM memory map, "
                "clock and reset scheme (§7.3)."],
        ["Lixuan", "Build the GenASM C code. Instrument a copy to dump, per text iteration, R and "
                   "oldR for every d, the M/I/D bitvectors written to TB-SRAM, each traceback "
                   "step and the CIGAR. Convert the dumps to $readmemh vectors. First tests: the "
                   "worked examples in the paper's Fig. 3 and Fig. 6."],
        ["Srijan", "Parameter package; SRAM wrappers (behavioral model in RTL sim, TSMC macro "
                   "under `SYNTH`); clock/reset generator modeled on the Lab's CLK_GEN.v (PLL plus "
                   "CKMUX2 bypass)."],
        ["Haseeb", "Port the TSMC Lab flow to our paths and tools (§6.6). Run it end to end on "
                   "the pipe-cleaner: syn → P&R with pad ring, bumps and PLL → Quantus → Tempus → "
                   "Calibre fill/DRC/LVS."],
        ["Haseeb", "Floorplan study with a placeholder netlist that instantiates the real macro "
                   "set (192 TB + 8 DC macros + PLL). It sizes the die and fixes the macro "
                   "arrangement before any RTL exists."],
    ],
    "the pipe-cleaner GDS is DRC/LVS/STA clean; make sim, syn, pnr, sta, drc and lvs all work "
    "from a fresh clone; the C model reproduces the paper's examples and dumps vectors.")

story += ms_block(
    "M1  Prealignment filter chip, edit distance only  (to end of week 4)",
    "A tapeout-ready filter: SPI, streams, DC controller, DC-SRAM and the 64-PE DC array inside "
    "the I/O ring, returning edit distance.",
    [
        ["Srijan", "dc_pe (D, S, I, M bitvectors and their AND, one 64-bit word per cycle); "
                   "dc_array (linear cyclic array, PE x handles d ≡ x mod 64, two flops per PE "
                   "forward R[d−1] and oldR[d−1]); dc_ctrl (window loop W = 64, O = 24); DC-SRAM "
                   "banking (one read and one write per cycle); SPI slave; stream RX/TX; top."],
        ["Lixuan", "SPI and stream BFMs. Unit testbenches that compare every cycle's bitvectors "
                   "with the C dumps. Random read/reference pairs at chosen error rates. Edlib "
                   "edit-distance check, allowing GenASM's documented off-by-one on a leading "
                   "deletion."],
        ["Srijan, Lixuan", "Integration. Full-chip tests through the pads gate the hand-off to "
                           "physical design."],
        ["Haseeb", "Genus with MMMC → Innovus (floorplan, endcaps/taps, pads/bumps, PG, place, "
                   "CTS, route, fill) → Quantus → Tempus at all corners → Calibre DRC, antenna "
                   "and LVS."],
        ["Lixuan", "Conformal LEC (RTL ↔ synthesized ↔ routed netlist). SDF gate-level simulation "
                   "on a subset of the regression."],
    ],
    "GDS tagged <b>m1</b>; edit distances match GenASM-DC bit for bit on the regression; LEC "
    "passes; DRC/LVS clean; setup and hold met at all corners.")

story += ms_block(
    "M2  Full aligner with traceback  (to end of week 6)",
    "Add the TB-SRAMs and the TB engine so the chip emits CIGAR strings, completing GenASM.",
    [
        ["Srijan", "TB-SRAM banks (3 × 128×64 per PE, §7.1) and the PE write path (M, I, D; "
                   "substitution recovered as a shift of deletion). TB engine: one bank read per "
                   "cycle, GenASM's fixed priority order, CIGAR emit, next-address logic. Windowed "
                   "traceback (textConsumed / patternConsumed) and hand-off to the next window."],
        ["Lixuan", "Bit-exact CIGAR regression against the C model. Datasets: Edlib set, Shouji "
                   "100 bp and 250 bp, PBSIM and Mason reads against GRCh38. Corner cases: maximum "
                   "k, window boundaries, back-to-back tasks, stream backpressure."],
        ["Haseeb", "Floorplan with roughly 200 macros, closing the SRAM read/write paths, signoff."],
        ["Srijan, Haseeb", "Chip-level iteration: RTL changes driven by timing and congestion."],
    ],
    "GDS tagged <b>m2</b>; CIGAR matches the C model on every regression input; cycle counts "
    "recorded per read length.")

story += ms_block(
    "M3  Final signoff and evaluation  (to end of week 7), then report  (week 8)",
    "Close timing at the target, measure power on real workloads, run the baselines.",
    [
        ["Haseeb", "Push to 1 GHz at the setup corner, or document the highest closed frequency "
                   "(the hard floor is 500 MHz). Final DRC/LVS/STA. Voltus power with switching "
                   "activity from gate-level simulation of short-read and long-read workloads."],
        ["Lixuan, Haseeb", "GACT baseline: yatisht/darwin RTL/GACT (Verilog, MIT license) at 64 "
                           "PEs. Remap its FPGA BRAM models (BRAM.v, DP_BRAM.v) to ADFP macros or "
                           "flops, then synthesize and place it in our flow at the same corner."],
        ["Lixuan", "CPU baselines: single-thread Edlib and 12-thread Minimap2 on the server."],
        ["All", "Result tables (area per block, fmax, power, throughput, throughput per mm² and "
                "per watt), report and slides."],
    ],
    "final GDS tagged <b>m3</b>; result CSVs committed under results/m3; report and slides done.")

story += [
    H2("Stretch  Scrooge traceback memory  (separate GDS, only if M2 lands early)"),
    P("SENE stores the 64-bit state per entry instead of three edge bitvectors and regenerates "
      "edges during traceback. DENT skips rows and bits traceback can never reach, and ET stops a "
      "window early once a match is certain. With ADFP macros, SENE alone drops the TB-SRAM from "
      "192 to 64 macros (0.71 → 0.24 mm²) and cuts TB write energy 3×. That gives a direct, "
      "measured comparison against Scrooge's 3.6× area estimate, and it is the most effective fix "
      "for finding 2."),
]

# ---------------------------------------------------------------- 3. Order of work
story += [PageBreak(), H1("3  Order of work (relative schedule)"),
          P("Weeks are counted from kickoff, not from the calendar. If there is less time, "
            "compress the bars, but keep the order and the overlaps. The proposal's eight-week "
            "window maps onto Wk 1 to Wk 8."),
          gantt(),
          P("Red diamonds are milestones; each one needs a clean GDS. Bars show when a task is "
            "active, not how much effort it takes.", "caption")]
story += [
    H3("Critical path and hand-offs"),
] + B([
    "<b>C dumps → unit tests → M1 integration.</b> Lixuan's dump format is the contract between "
    "the model and the testbenches. Freeze it at the end of week 1.",
    "<b>Pipe-cleaner → M1 physical design.</b> PLL, pad ring, bumps and the Calibre decks are the "
    "riskiest flow steps, and they don't depend on our RTL. Prove them in M0.",
    "<b>Macro floorplan → TB RTL.</b> How the 192 TB-SRAMs are arranged decides the width and "
    "depth of the TB read mux. Haseeb's floorplan study (week 2 to 3) feeds Srijan's TB engine "
    "design (week 4).",
    "<b>GLS activity → power numbers.</b> Voltus needs VCD/TCF from gate-level simulation, so "
    "Lixuan's GLS runs gate the M3 power analysis.",
])

# ---------------------------------------------------------------- 4. Repository
story += [PageBreak(), H1("4  Git repository layout"),
          P("One private repository holds everything we write: RTL, testbenches, the "
            "instrumented model, flow scripts, evaluation scripts and the report. Nothing from "
            "the PDK goes in it. Scripts find PDK files through one variable file "
            "(env/pdk.tcl), and all tool output goes to an ignored runs/ directory.")]

tree = r"""
genasm-n16/
├── README.md                  quick start: clone → source env → make targets
├── Makefile                   top-level targets (table below); MS=m1|m2|m3 selects the milestone
├── .gitignore
├── env/
│   ├── setup.csh  setup.sh    module loads + PDK_ROOT (tcsh / bash+zsh)
│   └── pdk.tcl                every PDK path defined once; sourced by every tool script
├── docs/
│   ├── spec/                  architecture, register map, stream protocol, SRAM map, params
│   ├── decisions.md           dated log of design decisions (macro map, clocks, corners…)
│   └── report/  slides/       final report (LaTeX, acmart) and presentation
├── model/
│   ├── genasm/                upstream GenASM C code, unmodified (submodule)
│   ├── genasm_dump/           instrumented copy: per-iteration R/oldR, M/I/D, TB steps, CIGAR
│   ├── tools/                 dump → $readmemh converters, random pair generator, params.h gen
│   └── tests/                 model self-checks (paper Fig. 3 and Fig. 6 examples)
├── rtl/
│   ├── pkg/genasm_pkg.sv      NUM_PE, W, O, K_MAX, widths: the single source of truth
│   ├── common/                2-flop sync, async FIFO, reset sync, ICG wrapper (CKLNQ)
│   ├── io/                    spi_slave, stream_rx, stream_tx, regfile
│   ├── dc/                    dc_pe, dc_array, dc_ctrl (window sequencer)
│   ├── tb/                    tb_engine, tb_addr_gen, cigar_emit
│   ├── mem/                   sram_sp_128x64, sram_2p_128x64 wrappers
│   │                          (`ifdef SYNTH → TSMC macro, else behavioral model)
│   ├── top/                   genasm_core, chip_top (pads, PLL, clock/reset generation)
│   └── filelists/             core.f  chip.f  sim.f  gls.f
├── verif/
│   ├── common/                SPI + stream BFMs, scoreboard, dump readers
│   ├── unit/<block>/          one testbench + test list per block
│   ├── chip/                  full-chip tests through the pads
│   ├── vectors/               small checked-in golden vectors only (KB-sized)
│   └── regress/               regression lists, run + compare scripts
├── flow/
│   ├── common/                mmmc.tcl, corners.tcl, design_config.tcl (per milestone)
│   ├── syn/                   Genus scripts, SDC (core clock, I/O clock, false paths)
│   ├── pnr/                   Innovus: floorplan, io + bumps, power grid, place, cts, route, export
│   ├── lec/                   Conformal dofiles
│   ├── rc/                    Quantus command files
│   ├── sta/                   Tempus scripts, one per corner set
│   ├── power/                 Voltus: vectorless and VCD/TCF-based runs
│   ├── pv/                    Calibre runsets for fill, DRC, antenna, LVS (decks referenced, not copied)
│   └── gls/                   SDF annotation file, gate-level test list
├── baselines/
│   ├── gact/                  yatisht/darwin (submodule) + BRAM → ADFP SRAM wrappers + flow config
│   ├── cpu/                   build + run scripts for Edlib and Minimap2
│   └── data/                  download scripts only; datasets themselves are ignored
├── eval/                      report parsers → CSV, plotting scripts for the report
├── results/m1/ m2/ m3/        committed summaries: area/timing/power CSVs, GDS path + md5
└── runs/                      (ignored) working directories of every tool run
"""
story.append(code(tree))
story.append(Spacer(1, 6))

story.append(KeepTogether([H2("Make targets"), table([
    ["Target", "What it does"],
    [M("make model"), "Build the C model and the dump tool; regenerate vectors from recorded seeds."],
    [M("make sim TEST=…"), "One RTL test in Xcelium; " + M("WAVES=1") + " writes an SHM database."],
    [M("make regress SUITE=unit|chip|gls"), "Run a regression list and compare against dumps; "
                                           "nonzero exit on any mismatch."],
    [M("make syn MS=m1"), "Genus with the milestone's design_config.tcl; writes netlist, SDC and "
                          "an LEC dofile."],
    [M("make pnr | rc | sta | power"), "Innovus, Quantus, Tempus and Voltus, each reading the "
                                       "previous stage's outputs under runs/MS/."],
    [M("make lec | fill | drc | lvs"), "Conformal and Calibre steps."],
    [M("make signoff MS=m1"), "Everything from syn to lvs, in order, stopping at the first failure."],
    [M("make results MS=m1"), "Parse reports into results/m1/*.csv for the report."],
], [150, W - 150])]))

story.append(H2("Rules"))
story += B([
    "<b>Keep the repo private and keep the PDK out of it.</b> No .lib/.db/.lef/.gds/.v files "
    "from /ip/tsmc, no deck copies, and no TSMC documents. The ADFP is TSMC-confidential "
    "teaching material.",
    "<b>main always passes</b> " + M("make regress SUITE=unit") + ". Work on short-lived branches "
    "(" + M("rtl/dc-array") + ", " + M("pd/m1-floorplan") + ", " + M("verif/tb-regress") + "), "
    "and have one other member review each merge.",
    "<b>Tag each milestone</b> (" + M("m0") + ", " + M("m1") + ", " + M("m2") + ", " + M("m3") +
    "). The GDS itself stays out of git, in the run directory of whoever produced it (it "
    "contains merged TSMC layout). Record its path and md5 in results/MS/.",
    "<b>One source for parameters.</b> genasm_pkg.sv is authoritative, and model/tools generates "
    "params.h from it so the C model and RTL cannot drift.",
    "<b>Large data is never committed.</b> Datasets, waveforms and big vector sets are "
    "regenerated from scripts and recorded seeds.",
    "<b>Scripts, not GUI clicks.</b> Anything done in a GUI to explore a problem gets written "
    "back as Tcl before it counts.",
])
story.append(H3("Suggested .gitignore"))
story.append(code(r"""
runs/            *.log  *.logv  *.history  innovus.cmd*  genus.cmd*  tempus.cmd*  voltus.cmd*
xcelium.d/  INCA_libs/  *.shm/  *.trn  *.dsn  *.vcd  *.fsdb  *.tcf  *.saif  waves*/
*.enc  *.enc.dat/  *.ddc  *.svf  .cadence/  fv/  timingReports/
*.gds  *.gds.gz  *.oas  *.oas.gz  *.def  *.def.gz  *.spef*  *.sdf  *.lvs.v  *.sp  *.svdb/
baselines/data/*   !baselines/data/*.sh
"""))

# ---------------------------------------------------------------- 5. Tools
story += [PageBreak(), H1("5  Tools on the server and how to use them")]
story.append(H2("5.1  Environment"))
story += B([
    "<b>Host:</b> ecs04.poly.edu, 128 cores, about 990 GB RAM. Tools live under /eda "
    "(cadence, siemens, synopsys). Be considerate: 8 to 16 threads per job is plenty for our "
    "design size.",
    "<b>Setup:</b> the shared module files set PATH and the license variables. A tcsh login "
    "already loads them through ~/.tcshrc. bash and zsh terminals, such as VS Code's, do not set "
    "the license variables, so source env/setup.sh there:",
])
story.append(code(r"""
# env/setup.sh (bash/zsh).  tcsh users: ~/.tcshrc already does the module loads.
module load /home/shared/modules/cadence/IC251     # Genus, Innovus, Xcelium, Conformal, SSV, Quantus, Pegasus
module load /home/shared/modules/siemens           # Calibre 2026.1, Questa
module load /home/shared/modules/synopsys          # DC, PrimeTime, VCS, Verdi, StarRC, ICC2
# licenses come from pyke.poly.edu (Cadence 5281, Synopsys 27020, Siemens 1717)
export PDK_ROOT=/ip/tsmc/tsmc16adfp
export ADFP_KIT=$PDK_ROOT/source/DAFP0203001_2_X/Executable_Package   # Collaterals/ + Lab/
"""))
story += B([
    "<b>GUIs:</b> a plain SSH or VS Code terminal has no X display (Genus prints \"No DISPLAY... "
    "reverting to shell mode\"). Use a FastX session for Innovus, SimVision, Calibre RVE and "
    "DESIGNrev, and run everything else in batch.",
    "<b>Long runs:</b> start them inside tmux (installed) or with nohup, so a dropped "
    "connection doesn't kill a 2-hour route.",
    "<b>Lab PDFs:</b> don't copy commands out of the course or TSMC lab PDFs; the text layer "
    "turns underscores and dashes into look-alike characters (from our Lab 4 notes).",
])

story.append(H2("5.2  Tool map"))
story.append(P("Versions are what is installed today. Every tool listed in the proposal's "
               "Table 1 is present and licensed. Alternatives are listed so we know the "
               "fallbacks, but each stage should use one tool."))
tools = [
    ["Stage", "Tool (version)", "Invocation", "Tips"],
    ["RTL + gate-level sim", "Cadence Xcelium 26.03 (xrun)",
     M("xrun -64bit -sv -f sim.f -top tb -access +rwc"),
     "GLS: add stdcell/VERILOG/N16ADFP_StdCell.v and sram/VERILOG/N16ADFP_SRAM_100a.v, annotate "
     "with " + M("-sdf_cmd_file") + ", and use " + M("+neg_tchk") + ". Waves: " + M("$shm_probe") +
     " + SimVision. VCS/Verdi Y-2026.03 and Questa 2026.2 are also installed (course labs used VCS)."],
    ["Synthesis", "Cadence Genus 25.10",
     M("genus -batch -files syn.tcl"),
     "Verified on this server. The \"build will expire on 7/22/2025\" banner is harmless. Read "
     "the SRAM and PLL .lib with the stdcell .lib. Use TSMC's dont_use list (§6.2). "
     + M("write_do_lec") + " generates the Conformal dofile. DC Y-2026.03 is also licensed; the "
     "TSMC Lab and our course Lab 3 use DC."],
    ["Place and route", "Cadence Innovus 25.10",
     M("innovus -stylus -no_gui -batch -files run.tcl"),
     "From Labs 4 and 5: start with " + M("-stylus") + ", or you get the legacy UI. The tech LEF "
     "goes first in read_physical. Endcaps go before welltaps, and endcap left/right names are "
     "mirrored. The TSMC Lab script is legacy syntax and runs unmodified in plain " + M("innovus")
     + "."],
    ["Equivalence", "Cadence Conformal 25.20",
     M("lec -xl -nogui -dofile rtl2syn.do"),
     "Check RTL → synthesized netlist, then synthesized → routed netlist (after CTS and hold "
     "buffering). Treat SRAM macros as black boxes."],
    ["RC extraction", "Cadence Quantus 25.1",
     M("qrc -cmd qrc.ccl"),
     "qrcTechFile exists only for worst and best (no typical). The Lab's 03_signoff/02_extractRC "
     "has a working command file and layer map."],
    ["STA", "Cadence Tempus 25.10",
     M("tempus -stylus -no_gui -batch -files sta.tcl"),
     "Use SPEF from Quantus per RC corner and run all corners in §6.5. PrimeTime Y-2026.03 is "
     "available; the TSMC Lab signs off with pt_shell."],
    ["Power / IR", "Cadence Voltus 25.10",
     M("voltus -stylus -no_gui -batch -file pwr.tcl"),
     "Note " + M("-file") + " (singular) here, " + M("-files") + " elsewhere. Run vectorless "
     "first, then VCD/TCF from GLS. PGV views for rail analysis are in stdcell/PGV and sram/PGV."],
    ["Fill, DRC, LVS", "Siemens Calibre 2026.1",
     M("calibre -drc -hier -turbo 16 drc.run"),
     "TSMC decks are encrypted SVRF. Copy each one and comment out its LAYOUT/SOURCE/REPORT lines "
     "with sed, as the Lab run.csh files do, then point to it from your own runset. Before LVS "
     "run " + M("v2lvs") + " and include source.added. View results with calibredrv (DESIGNrev) "
     "+ RVE. Pegasus 26.1 with ADFP Pegasus decks is a backup."],
    ["Formal (optional)", "Cadence JasperGold 2026.09", M("jg"),
     "Worth it for the async FIFO and SPI handshake; not needed for the datapath, which the "
     "C dumps cover exhaustively per cycle."],
    ["Software", "gcc, make, python3, uv", "–",
     "Not installed: yosys, verilator, iverilog, klayout, minimap2, edlib, pbsim, mason. Build "
     "the baselines from source under baselines/cpu, and use " + M("uv pip install edlib")
     + " for the Python binding. GACT's own testbench expects iverilog, so run it in Xcelium."],
]
story.append(table(tools, [62, 84, 128, W - 274], valign="TOP"))
story.append(Spacer(1, 6))
story.append(KeepTogether([H2("5.3  Flow at a glance"), flow_figure(),
                           P("Each box reads only the previous stage's outputs under runs/MS/. "
                             "LEC and gate-level simulation run beside the main flow at every "
                             "milestone.", "caption")]))

story.append(H2("5.4  General tips"))
story += B([
    "<b>One Tcl file per stage,</b> driven by make. Each script starts by sourcing env/pdk.tcl "
    "and flow/common/design_config.tcl, so there are no hard-coded paths and one variable "
    "switches milestones.",
    "<b>Fail loudly.</b> make should grep each log for " + M("ERROR") + " and for unexpected "
    "unconstrained paths, and exit nonzero. Save a known-good list of warnings and diff against it.",
    "<b>Constrain the CDC paths explicitly</b> (" + M("set_clock_groups -asynchronous") + " "
    "between core and I/O clocks, plus max-delay on the gray-coded FIFO pointers) so STA does "
    "not hide or invent paths.",
    "<b>Iterate on the smallest design.</b> NUM_PE is a parameter. Run P&R experiments at "
    "NUM_PE = 8 or 16 and scale up once the scripts are stable.",
    "<b>Use Innovus's built-in extraction during iteration</b> and save Quantus + Tempus for "
    "signoff runs.",
])

# ---------------------------------------------------------------- 6. PDK
story += [PageBreak(), H1("6  The PDK: what is in /ip/tsmc/tsmc16adfp and what we use")]
story.append(P(
    "This is TSMC's <b>N16 ADFP (Academic Design Foster Package)</b> for the CLN16FFC process. "
    "TSMC states it is for university teaching only, not for commercial use or manufacturing, so "
    "our GDS is a design artifact, not a tapeout. The top-level entries are symlinks into "
    "source/: DAFP0203001_2_X is the executable package (collaterals plus a reference Lab "
    "flow), DAFP0103001_3_X holds the documents, and DAFP0303001_1_X holds the videos."))

story.append(H2("6.1  Collateral map"))
pdk = [
    ["Directory", "Contents", "We use it for"],
    [M("stdcell/"), "1,480 cells. NLDM and CCS .lib/.db at 5 corners, LEF, GDS, Verilog "
                    "(with/without PG pins), SPICE netlist, PGV, NDM/Milkyway",
     "NLDM for Genus; CCS for Tempus/Voltus; LEF for Innovus; GDS for the stream-out merge; "
     "Verilog for GLS; SPICE for LVS; PGV for Voltus rail analysis"],
    [M("sram/"), "10 fixed SRAM macros (§6.3): .lib/.db at 5 corners, LEF, GDS, Verilog model, "
                 "SPICE, PGV", "DC-SRAM and TB-SRAMs"],
    [M("stdio/"), "GPIO pads PDCDG_H/V (bidirectional, 1.8 V VDDPST), core and I/O power pads "
                  "PVDD1CDGM / PVDD2CDGM, PCORNER, PFILLER*, PRCUT", "the I/O ring"],
    [M("bondpad/"), "PAD80APB_LF_BU, 84 × 84 µm bump (LEF/GDS)",
     "flip-chip bumps on the AP (RDL) layer, as in the Lab"],
    [M("pll/"), "N16ADFP_PLL: .lib, LEF, GDS, Verilog, SPICE. VCO 1.49 to 3.03 GHz, about "
                "360 × 360 µm", "generating the 1 GHz core clock"],
    [M("tech/APR/…Innovus"), "11-metal tech LEF (M1 to M11 + AP), GDS stream map, QRC layer maps",
     "Innovus: read first, stream out"],
    [M("tech/RC/"), "QRC qrcTechFile worst and best; StarRC nxtgrd", "Quantus and Innovus extraction"],
    [M("tech/DRC/…Calibre"), "LOGIC_TopMr_DRC (main deck) and ANTENNA_DRC, encrypted",
     "Calibre DRC and antenna"],
    [M("tech/LVS/…Calibre"), "MAIN_DECK/CCI_FLOW/N16ADFP_LVS_Calibre and source.added", "Calibre LVS"],
    [M("tech/DUMMY/…Calibre"), "FEOL and BEOL dummy-fill decks", "fill before final DRC"],
    [M("tech/SPICE, tech/iPDK"), "SPICE models; Virtuoso/Custom Compiler PDK",
     "not needed (no custom layout)"],
    [M("docs/"), "DRM V1.1, deck-usage notes, LVS/DRC switch guides, tutorial decks",
     "reference; the DRM gives tap and latch-up rules"],
    [M("videos/"), "Lecture and lab videos (chip design, layout, SPICE)",
     "onboarding: Chip Design Lab parts 1 and 2"],
    [M("source/…/Lab/"), "TSMC's reference chip flow, RTL to signed-off GDS (§6.6)",
     "template for all our flow scripts"],
    [M("source/…/IP/cpucore"), "BOOM CPU netlist used by the Lab", "not used"],
]
story.append(table(pdk, [102, 210, W - 312]))

story.append(H2("6.2  Standard cells"))
story += B([
    "<b>Four Vt and gate-length classes</b>, named by suffix: <b>BWP16P90</b> (Lg 16 nm, SVT), "
    "<b>BWP16P90LVT</b> (fastest, leakiest), <b>BWP20P90</b> (Lg 20 nm, slower, lower leakage) "
    "and <b>BWP20P90LVT</b>. Row height is 0.576 µm and poly pitch 90 nm. Let Genus mix all four; "
    "in our smoke test it chose BWP16P90 and BWP16P90LVT cells for a 64-bit PE register at 1 GHz "
    "(SS).",
    "<b>Sequential cells:</b> DFQ, DFNQ, DFCNQ/DFCNQN (async <i>clear</i>); scan SDFQ, SDFQN, "
    "SDFCNQ, SDFKCNQ, SDFSYNQ, SEDFQ; latches LHQ/LNQ; clock gate CKLNQ. <b>There is no "
    "async-set flop</b> (§7.4).",
    "<b>Physical cells:</b> BOUNDARY_* endcaps, TAPCELL (Lab tap rule 50.76 µm, checkerboard), "
    "FILL*, DCAP*, TIEH/TIEL. Clock-tree cells: CKND2 to CKND16 BWP16P90LVT inverters with NDRs, "
    "as in the Lab. Hold fixing: BUFFD1/2 and DEL025/050/075 in BWP20P90(LVT).",
    "<b>TSMC's synthesis dont_use list:</b> " + M("TIE* DEL* CK* G* BHD* DCCK* *D0* *D18* *D20* "
                                                 "*D24* *D28* *D48* FCICO*") + ". It keeps "
    "clock, ECO and delay cells and extreme drive strengths out of synthesis. Reuse it.",
])

story.append(H2("6.3  SRAM macros (all of them)"))
story.append(P("TS1 = single-port (CLK, CEB, WEB, A, D, BWEB, Q). TS6 = two-port, one read plus "
               "one write (CLKW/AA/D/BWEB/WEB and CLKR/AB/REB/Q). Timing is from the .lib at "
               "SS 0.72 V, worst of −40 °C and 125 °C, sharp clock edge. CLK→Q is approximate "
               "(small load)."))
srams = [
    ["Macro", "Type", "Words × bits", "W × H (µm)", "Area (µm²)", "Min period", "CLK→Q"],
    ["TS1N16ADFPCLLLVTA128X64M4SWSHOD", "1-port", "128 × 64", "25.7 × 143.9", "3,704", "0.66 ns", "0.49 ns"],
    ["TS1N16ADFPCLLLVTA512X45M4SWSHOD", "1-port", "512 × 45", "43.0 × 105.6", "4,541", "0.68 ns", "0.48 ns"],
    ["TS1N16ADFPCLLLVTA16X96M2SWSHOD", "1-port", "16 × 96", "24.1 × 111.6", "2,692", "0.63 ns", "0.46 ns"],
    ["TS1N16ADFPCLLLVTA16X88M2SWSHOD", "1-port", "16 × 88", "24.1 × 103.5", "2,498", "0.63 ns", "0.46 ns"],
    ["TS6N16ADFPCLLLVTA128X64M4FWSHOD", "1R1W", "128 × 64", "28.4 × 205.0", "5,818", "0.73 ns", "0.42 ns"],
    ["TS6N16ADFPCLLLVTA128X32M4FWSHOD", "1R1W", "128 × 32", "28.4 × 112.8", "3,202", "0.65 ns", "0.37 ns"],
    ["TS6N16ADFPCLLLVTA16X120M2FWSHOD", "1R1W", "16 × 120", "24.8 × 193.4", "4,795", "0.66 ns", "0.40 ns"],
    ["TS6N16ADFPCLLLVTA16X72M2FWSHOD", "1R1W", "16 × 72", "24.8 × 124.3", "3,082", "0.59 ns", "0.36 ns"],
    ["TS6N16ADFPCLLLVTA32X32M2FWSHOD", "1R1W", "32 × 32", "26.2 × 66.7", "1,750", "0.58 ns", "0.34 ns"],
    ["TS6N16ADFPCLLLVTA16X32M2FWSHOD", "1R1W", "16 × 32", "24.8 × 66.7", "1,654", "0.56 ns", "0.33 ns"],
]
story.append(table(srams, [168, 40, 58, 64, 52, 58, 64 - 0], mono_cols=(0,)))
story.append(Spacer(1, 5))
story += B([
    "These are the sizes TSMC needed for the BOOM reference CPU; there is no compiler to make "
    "others. Any other shape has to be built by tiling these.",
    "<b>Tie-offs TSMC uses</b> (Lab sram_replace.pl): TS1 " + M("RTSEL=2'b01 WTSEL=2'b01") + "; "
    "TS6 " + M("RCT=2'b01 WCT=2'b01 KP=3'b011") + "; both " + M("SLP=0 DSLP=0 SD=0") + ", "
    "PUDELAY unconnected. Put these in our wrappers.",
    "All macros cycle faster than 1 GHz, but CLK→Q uses about half a 1 ns cycle (§7.5).",
])

story.append(H2("6.4  I/O, bumps and PLL"))
story += B([
    "<b>PDCDG_H / PDCDG_V</b> are the only signal pads, horizontal and vertical variants of "
    "the same bidirectional GPIO. Ports: I, OEN, IE, C, PAD. The Lab ties them as inputs with "
    + M("I=0 OEN=1 IE=1") + " (read C) and as outputs with " + M("OEN=0 IE=0") + " (drive I). "
    "Output delay at SS is 0.6 to 2.3 ns depending on load, so treat them as roughly 100 MHz "
    "pads.",
    "<b>Power pads:</b> PVDD1CDGM supplies the core (VDD) and PVDD2CDGM the I/O (VDDPST, 1.8 V). "
    "Ring cells: PCORNER, PFILLER*, PRCUT. The Lab places the pads with ioPlace.tcl and puts C4 "
    "bumps on a 214 µm pitch with c4Place.tcl. apSig.tcl and apPg.tcl route the AP (RDL) layer "
    "with fcroute.",
    "<b>PLL</b> (N16ADFP_PLL): reference in FIN, dividers R[4:0], F[7:0] and an output divider, "
    "PD and LD (lock detect), separate analog and digital supplies (AVDD/DVDD). The Lab runs "
    "PLL_FOUT at 1 GHz, muxes it against the pad clock with a CKMUX2 (CLK_GEN.v), and has its "
    "own PG script (pllPg.tcl).",
])

story.append(H2("6.5  Corners"))
story.append(table([
    ["Purpose", "Std-cell / SRAM / IO library corner", "RC corner", "Notes"],
    ["Setup signoff (primary)", "ss0p72v, −40 °C", "cworst", "TSMC Lab's setup view. At 0.72 V, "
                                                             "FinFET logic is often slowest cold."],
    ["Setup (secondary)", "ss0p72v, 125 °C", "cworst", "SRAMs are slightly slower hot; check both."],
    ["Hold signoff", "ff0p88v, 125 °C", "cbest", "TSMC Lab's hold view."],
    ["Hold (secondary)", "ff0p88v, −40 °C", "cbest", ""],
    ["Power reporting", "tt0p8v, 25 °C", "cworst", "There is no typical RC file; state this in "
                                                    "the report."],
], [92, 150, 52, W - 294]))
story.append(P("Library files follow one pattern, e.g. stdcell/CCS/N16ADFP_StdCellss0p72vm40c_ccs.lib, "
               "sram/NLDM/N16ADFP_SRAM_ss0p72v0p72vm40c_100a.lib, "
               "stdio/NLDM/N16ADFP_StdIOss0p72v1p62vm40c.lib, pll/LIB/n16adfp_pllss0p72v1p62vm40c.lib.",
               "small"))

story.append(H2("6.6  The reference flow, and how to port it"))
story.append(P("Location: " + M("$ADFP_KIT/Lab") + ". Design/top holds the reference RTL (IO_PAD.v, "
               "CLK_GEN.v, top), SDC and UPF. Work/{sub_block,top} holds one directory per stage, "
               "each with run.csh and scr/."))
story.append(table([
    ["Lab stage (Work/top/…)", "Tool in Lab", "What to take"],
    ["01_rtl_to_netlist", "DC 2019", "Library setup (lib.cmd, lib.setup.tcl), dont_use list, "
                                     "compile settings. Translate to Genus or run DC as is."],
    ["02_netlist_to_gds", "Innovus 20.15", "runset.cmd (floorplan → endcap/tap → IO → bumps → "
                                           "PG → place_opt → CCOpt with NDR → route → fillers → "
                                           "OASIS + LVS netlist), mmmc.tcl, "
                                           "aprCommonSetting_N16.tcl (N16 place/route modes), "
                                           "ioPlace/c4Place/apSig/apPg/PG_runset/pllPg.tcl"],
    ["03_signoff/01_ipmerge_insertDummy", "Calibre", "IP GDS merge, FEOL and BEOL dummy insertion, "
                                                     "final merge"],
    ["03_signoff/02_extractRC", "QRC 21.1", "Quantus command file and layer maps"],
    ["03_signoff/03_sta", "PrimeTime", "Setup and hold scripts (translate to Tempus or use pt_shell)"],
    ["03_signoff/03_pdna", "Voltus 21.1", "Static and dynamic power/IR"],
    ["03_signoff/03_pv", "Calibre", "v2lvs, DRC and LVS run scripts, including the sed edits "
                                    "on the decks"],
], [150, 70, W - 220]))
story.append(Spacer(1, 5))
story.append(callout("Porting checklist", B([
    "Replace " + M("ProjRoot = /FSIM/N16_ADFP/") + " with " + M("$PDK_ROOT/source/DAFP0203001_2_X")
    + ". It holds Executable_Package/, so ProjRoot/Executable_Package/... resolves.",
    "Delete the " + M("source /tools/dotfile_new/cshrc.*") + " lines; our module environment "
    "provides the tools.",
    "The Lab's tools are 2019 to 2021 versions and its Innovus script uses legacy commands "
    "(floorPlan, addEndCap, setNanoRouteMode). Run it in legacy " + M("innovus") + " first to "
    "reproduce TSMC's result, then translate to Stylus incrementally.",
    "Keep the Lab's NanoRoute settings (routing M2 to M9, on-grid rules) and CTS settings "
    "(CKND* inverters, trunk and leaf NDRs). They encode N16 rules we would otherwise "
    "rediscover through DRC.",
], "bullet2"), kind="tip"))

# ---------------------------------------------------------------- 7. Design consequences
story += [PageBreak(), H1("7  What the PDK means for the design")]

story.append(H2("7.1  SRAM mapping"))
story.append(P(
    "Each PE writes a 192-bit word (64-bit M, I and D) every DC cycle, for W = 64 text positions "
    "per window: 64 × 192 bits = 1.5 KB per PE, as in GenASM. The widest single-port macro is "
    "64 bits, so 64 PEs × 192 bits per cycle needs at least 192 macros accessed in parallel. "
    "<b>Write bandwidth, not capacity, sets the macro count.</b>"))
story.append(table([
    ["Option", "Macros per PE", "Total macros", "Macro area", "Notes"],
    ["<b>A. TS1 128×64, one each for M, I, D (recommended)</b>", "3", "192", "0.711 mm²",
     "Uses 64 of 128 rows. Single port is enough because DC writes and TB reads happen in "
     "different phases."],
    ["B. TS6 128×64 (1R1W)", "3", "192", "1.117 mm²",
     "Ping-pong halves let DC of window i+1 overlap TB of window i. 57% more area; about 32% "
     "lower write energy."],
    ["C. TS1 16×96 tiles (2 wide × 4 deep)", "8", "512", "1.378 mm²", "No benefit. Rejected."],
    ["S. Scrooge SENE on TS1 128×64 (stretch)", "1", "64", "0.237 mm²",
     "Stores the 64-bit state only; 3× fewer macros and writes."],
    ["F. Fold to 32 PEs (2 levels per PE)", "3", "96", "0.356 mm²",
     "Fills all 128 rows but halves DC throughput when k &gt; 32. Fallback only."],
], [150, 52, 50, 56, W - 308]))
story.append(Spacer(1, 4))
story += B([
    "<b>DC-SRAM (8 KB, one read and one write per cycle):</b> 8 × TS6 128×64 = 0.047 mm². "
    "Banked TS1 is smaller but complicates the controller.",
    "<b>Total with option A:</b> about 0.76 mm² of macros (200 KB instantiated for 104 KB used), "
    "against GenASM's 0.269 mm² of SRAM in 28 nm. Node-scaled area will not favor us because of "
    "macro granularity. Report logic and SRAM separately, and report instantiated bits as well "
    "as used bits.",
])

story.append(H2("7.2  Power"))
story.append(table([
    ["Per-access energy (TT 0.8 V, .lib)", "Read", "Write", "Deselected (CEB = 1)", "Leakage"],
    ["TS1 128×64", "≈4.5 pJ", "≈4.2 pJ (3.8 pJ even fully masked)", "≈0.05 pJ", "≈22 µW"],
    ["TS6 128×64", "≈1.8 pJ", "≈2.9 pJ", "≈0.01 pJ", "≈37 µW"],
], [150, 60, 150, 90, W - 450]))
story.append(Spacer(1, 4))
story += B([
    "While DC runs at 1 GHz, the TB-SRAM writes cost 3 × (active PEs) × 4.2 pJ per cycle. "
    "In the windowed C code the per-window error count is min(k, W), so the active PEs number "
    "min(k, 64) + 1.",
    "<b>Long reads (k ≥ 64):</b> 192 writes per cycle ≈ <b>0.8 W</b> during DC. Even at 50% DC "
    "duty this exceeds the 312 mW budget. <b>Short reads (k ≈ 8):</b> 27 writes per cycle ≈ "
    "0.11 W during DC.",
    "<b>Mitigations, in order:</b> (1) hold CEB high for PEs with d &gt; k, which costs nothing; "
    "(2) clock-gate idle PEs with CKLNQ; (3) option B's cheaper writes; (4) Scrooge SENE, 3× "
    "fewer writes; (5) report energy per alignment, which does not depend on frequency.",
    "These are .lib estimates. Voltus with GLS activity gives the real number, so run a first "
    "Voltus pass on M1 to see where we stand.",
])

story.append(H2("7.3  Clocking and I/O"))
story += B([
    "<b>Two clock domains.</b> The core clock comes from the PLL at 1 GHz, with a CKMUX2 bypass "
    "to a pad clock for bring-up and test, as in the Lab's CLK_GEN.v. The I/O clock is a pad "
    "clock (~100 MHz) for the SPI and both streams.",
    "<b>CDC:</b> gray-code async FIFOs on stream in and stream out, and 2-flop synchronizers "
    "for SPI configuration and status. Declare the clocks asynchronous in the SDC.",
    "<b>Bandwidth check:</b> 8 bits at 100 to 125 MHz is 100 to 125 MB/s, close to GenASM's "
    "105 to 142 MB/s per accelerator. If pins allow, make the input stream 16 bits wide.",
    "<b>Pad budget:</b> list every pad in week 1: 8 in + valid/ready, 8 out + valid/ready, 4 SPI, "
    "2 clocks, reset, PLL control and lock, plus core and I/O power pairs. The Lab's 30-signal "
    "pad ring is a good template.",
])

story.append(H2("7.4  Resets"))
story += B([
    "There are no async-set flops, and R and oldR initialize to all ones. Either use a "
    "<b>synchronous</b> reset on those registers (simplest), or store them inverted so they "
    "reset to 0 and swap AND/OR by De Morgan. Choose one in the spec and use it everywhere.",
    "Use DFCNQ (async clear) with a reset synchronizer only for control registers that reset "
    "to 0. A smoke test confirmed that Genus maps the sync-reset version cleanly.",
])

story.append(H2("7.5  Timing at 1 GHz"))
story += B([
    "<b>SRAM paths:</b> CLK→Q is 0.42 to 0.49 ns at SS, which leaves about 0.45 ns for logic and "
    "setup. Register SRAM outputs directly (no logic before the flop) and drive address, data "
    "and enables straight from flops.",
    "<b>TB loop:</b> each step reads one of 64 banks, picks M/I/D by fixed priority and computes "
    "the next address. That recurrence cannot be pipelined without adding cycles per step. Plan "
    "a pipelined 64:1 read mux and a deterministic 2-cycle-per-step fallback, and report cycle "
    "counts for both against GenASM.",
    "<b>DC array:</b> shallow logic (shifts, OR, 4-input AND) plus nearest-neighbor forwarding. "
    "It should close easily if each PE sits next to its three TB-SRAMs.",
])

story.append(H2("7.6  Area and floorplan"))
story += B([
    "The budget is a core of at most 2 mm², and macros take about 0.76 mm² before halos. The "
    "64-PE logic is small: a 64-bit PE register stage was about 90 µm² in the Genus smoke test, "
    "so the real PE should be a few times that. Expect the core to be macro- and "
    "routing-limited, not logic-limited.",
    "Suggested starting point: tile each PE with its 3 TB macros (≈ 80 × 145 µm), arrange the 64 "
    "tiles in a grid with routing channels, and put the TB engine centrally behind the "
    "pipelined read mux. Haseeb validates this in the M0 floorplan study.",
    "The Lab die is 1.9 × 1.9 mm with a 200 µm pad/bump margin, a useful reference for sizing "
    "ours.",
])

# ---------------------------------------------------------------- 8. Risks
story += [CondPageBreak(3 * inch), H1("8  Risks and open decisions")]
story.append(table([
    ["Risk / decision", "Impact", "Mitigation", "Owner", "Decide by"],
    ["Macro map and floorplan for about 200 macros", "M2 slips on congestion or timing",
     "Placeholder-netlist floorplan study in M0; NUM_PE parameter; option F as fallback",
     "Haseeb", "Wk 2"],
    ["TB-SRAM write power above 312 mW for long reads", "Hard constraint violated",
     "CEB gating, early Voltus, option B or Scrooge, energy-per-alignment metric",
     "Srijan, Haseeb", "Wk 5"],
    ["TB loop misses 1 GHz", "Cycle counts differ from GenASM",
     "Registered SRAM I/O, pipelined mux, 2-cycle fallback reported honestly", "Srijan", "Wk 4"],
    ["Pad speed limits I/O", "Proposal's 1 GB/s claim is wrong",
     "Separate I/O clock, async FIFOs, optional 16-bit input; fix the proposal text in the report",
     "Srijan", "Wk 1"],
    ["PLL integration (analog supplies, PG, UPF)", "M0/M1 slip",
     "Pipe-cleaner includes the PLL; bypass mux so a pad clock also works", "Haseeb", "Wk 2"],
    ["Lab scripts are on old tool versions", "Porting time",
     "Reproduce in legacy mode first, translate stage by stage", "Haseeb", "Wk 1"],
    ["GACT RTL uses FPGA BRAM models", "Baseline delayed",
     "Map BRAM.v/DP_BRAM.v to ADFP macros or flops early; fall back to the paper's GACT numbers",
     "Lixuan", "Wk 5"],
    ["Comparison with GenASM is skewed by macro granularity", "Misleading evaluation",
     "Report logic and SRAM separately, with instantiated vs. used bits", "All", "Wk 6"],
    ["Confidential PDK data leaks", "Course/TSMC terms",
     "Private repo, no PDK files committed, report quotes only aggregate numbers", "All", "Wk 1"],
], [118, 82, 176, 54, W - 430]))

# ---------------------------------------------------------------- Appendix A
story += [PageBreak(), H1("Appendix A  Command cheat sheet")]
story.append(code(r"""
# ---- environment ---------------------------------------------------------------
source env/setup.sh                       # bash/zsh; tcsh gets the modules from ~/.tcshrc

# ---- RTL simulation (Xcelium) ----------------------------------------------------
xrun -64bit -sv -f rtl/filelists/sim.f verif/unit/dc_pe/tb_dc_pe.sv -top tb_dc_pe -access +rwc
xrun ... -gui                             # SimVision; needs a FastX/X session

# ---- gate-level simulation with SDF ----------------------------------------------
xrun -64bit -f rtl/filelists/gls.f \
     $PDK_ROOT/stdcell/VERILOG/N16ADFP_StdCell.v $PDK_ROOT/sram/VERILOG/N16ADFP_SRAM_100a.v \
     -sdf_cmd_file flow/gls/chip_top.sdf_cmd +neg_tchk -access +rwc -top tb_chip

# ---- synthesis / P&R / equivalence -------------------------------------------------
genus   -batch -files flow/syn/syn.tcl
innovus -stylus -no_gui -batch -files flow/pnr/run.tcl -log runs/m1/pnr/innovus
lec     -xl -nogui -dofile flow/lec/rtl2syn.do

# ---- extraction, timing, power ---------------------------------------------------
qrc     -cmd flow/rc/qrc.ccl
tempus  -stylus -no_gui -batch -files flow/sta/sta.tcl
voltus  -stylus -no_gui -batch -file  flow/power/pwr.tcl     # note: -file, not -files

# ---- physical verification (Calibre) -----------------------------------------------
calibre -drc -hier -64 -turbo 16 -hyper flow/pv/drc.runset            # main DRC
calibre -drc -hier -64 -turbo 16 -hyper flow/pv/ant.runset            # antenna
v2lvs   -v runs/m1/pnr/chip_top.lvs.v -o runs/m1/pv/chip_top_subckt.sp
calibre -spice runs/m1/pv/chip_top.layspi -64 -hier -turbo 16 flow/pv/lvs.runset   # extract
calibre -lvs -hier -64 -turbo 16 -layout runs/m1/pv/chip_top.layspi flow/pv/lvs.runset
calibredrv runs/m1/pnr/chip_top.oas.gz                                # view layout (DESIGNrev)

# ---- deck preparation (what the TSMC Lab run.csh does) ------------------------------
cp $PDK_ROOT/tech/DRC/N16ADFP_DRC_Calibre/LOGIC_TopMr_DRC/N16ADFP_DRC_Calibre_11M.11_1a.encrypt runs/drc.deck
sed -i -e 's/^LAYOUT PATH/\/\/LAYOUT PATH/' -e 's/^LAYOUT PRIMARY/\/\/LAYOUT PRIMARY/' \
       -e 's/^LAYOUT SYSTEM/\/\/LAYOUT SYSTEM/' -e 's/^DRC RESULTS DATABASE "/\/\/DRC RESULTS DATABASE "/' \
       -e 's/^DRC SUMMARY REPORT/\/\/DRC SUMMARY REPORT/' -e 's/\/\/#DEFINE UseprBoundary/#DEFINE UseprBoundary/' \
       runs/drc.deck                       # then INCLUDE runs/drc.deck from flow/pv/drc.runset
"""))
story.append(Spacer(1, 4))
story.append(P("The Calibre flags mirror the TSMC Lab scripts. Check the exact deck switches "
               "(DUMMY_PRE_CHECK, WITH_SEALRING, VDD_TEXT) against the Lab run.csh and "
               "docs/Tech/DRC/…/N16_DRC_Switch_Usage before signoff.", "small"))

# ---------------------------------------------------------------- Appendix B
story += [H1("Appendix B  Path quick reference")]
story.append(table([
    ["What", "Path (PDK_ROOT = /ip/tsmc/tsmc16adfp)"],
    ["Tech LEF (read first)", "tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_11M.10a.tlef"],
    ["GDS stream map", "tech/APR/N16ADFP_APR_Innovus/N16ADFP_APR_Innovus_Gdsout_11M.10a.map"],
    ["Std-cell LEF / GDS", "stdcell/LEF/lef/N16ADFP_StdCell.lef · stdcell/GDS/N16ADFP_StdCell.gds"],
    ["Std-cell timing", "stdcell/NLDM/N16ADFP_StdCell&lt;corner&gt;.lib · stdcell/CCS/N16ADFP_StdCell&lt;corner&gt;_ccs.lib"],
    ["Std-cell Verilog / SPICE", "stdcell/VERILOG/N16ADFP_StdCell.v · stdcell/SPICE/N16ADFP_StdCell_100b.spi"],
    ["SRAM LEF / GDS / Verilog", "sram/LEF/N16ADFP_SRAM_100a.lef · sram/GDS/N16ADFP_SRAM_100a.gds · sram/VERILOG/N16ADFP_SRAM_100a.v"],
    ["SRAM timing", "sram/NLDM/N16ADFP_SRAM_&lt;corner&gt;_100a.lib"],
    ["IO pads", "stdio/{LEF,GDS,NLDM,VERILOG,SPICE}/N16ADFP_StdIO*"],
    ["Bump", "bondpad/LEF/N16ADFP_BondPad.lef · bondpad/GDS/N16ADFP_BondPad.gds"],
    ["PLL", "pll/{LIB,LEF/lef,GDS,VERILOG,SPICE}/n16adfp_pll*"],
    ["QRC tech files", "tech/RC/N16ADFP_QRC/{worst,best}/qrcTechFile"],
    ["Calibre DRC / antenna", "tech/DRC/N16ADFP_DRC_Calibre/{LOGIC_TopMr_DRC,ANTENNA_DRC}/*.encrypt"],
    ["Calibre LVS", "tech/LVS/N16ADFP_LVS_Calibre/MAIN_DECK/CCI_FLOW/N16ADFP_LVS_Calibre · …/source.added"],
    ["Calibre dummy fill", "tech/DUMMY/N16ADFP_Dummy_Calibre/{FEOL,BEOL}/*.encrypt"],
    ["Design rule manual", "docs/Tech/DRM/N16ADFP_DRM/N16ADFP_DRM_V1.1_1.pdf"],
    ["Reference flow + tutorials", "source/DAFP0203001_2_X/Executable_Package/Lab · "
                                   "source/DAFP0103001_3_X/Document_Package/Tutorial"],
    ["GenASM C code (ours)", "~/ASOC/Project/GenASM (aligner, aligner_withDQ, filter)"],
    ["Earlier Innovus notes", "~/ASOC/Lab4/Lab4_commands.md · ~/ASOC/Lab5/finishing.tcl"],
], [120, W - 120], mono_cols=(1,), pad=2.0))

# ---------------------------------------------------------------- build
doc = Doc(OUT, pagesize=letter, leftMargin=0.72 * inch, rightMargin=0.72 * inch,
          topMargin=0.7 * inch, bottomMargin=0.82 * inch,
          title="GenASM on TSMC N16 ADFP: Execution Plan",
          author="Srijan Gupta, Abdulhaseeb Khan, Lixuan Xu",
          subject="Project plan: tasks, repository layout, tools, PDK usage")
doc.multiBuild(story)
print("wrote", OUT)
