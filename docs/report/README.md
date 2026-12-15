# Final report (M3, E3-2)

ACM small format, as the proposal: `acmart` with `acmsmall,screen,nonacm` only. The server has no
LaTeX, so the report is built in Overleaf.

**Local check build** (optional, not the build of record). Tectonic, a single-binary XeTeX engine that
downloads the TeX Live packages it needs, builds the report without errors or undefined references
(2026-12-15, Tectonic 0.17.0). Its fonts and line breaks can differ slightly from Overleaf's pdfLaTeX.
Keep the binary and its cache outside the repository:

```sh
d=/tmp/$USER/tectonic && mkdir -p $d && cd $d
curl -sSLO "https://github.com/tectonic-typesetting/tectonic/releases/download/tectonic%400.17.0/tectonic-0.17.0-x86_64-unknown-linux-musl.tar.gz"
tar -xzf tectonic-0.17.0-x86_64-unknown-linux-musl.tar.gz
cp -r <repo>/docs/report $d/report && cd $d/report
TECTONIC_CACHE_DIR=$d/cache $d/tectonic -X compile --keep-logs main.tex   # main.pdf, main.log
```

| Path | What |
|---|---|
| `main.tex` | the document; `\pending{...}` (red) marks text that waits for an M3 task |
| `sections/NN_*.tex` | one file per section; the comment at the top names the owner and the sources |
| `refs.bib` | references (the proposal's six, plus those added for the report) |
| `figures/*.pdf` | figures (PNG copies for the slides): `block_diagram`, `milestones` and `layout` from `figures/src/*.py`; `area`, `power`, `throughput` and `compare` from `eval/plots.py` (H3-3) |
| `main.pdf` | the PDF, built with the check build below (2026-12-15) |

**Overleaf.** Create the project from the course's ACM template. Then upload `main.tex`, `refs.bib`,
`sections/` and `figures/*.pdf` over it. Or use "New project → Upload project" with a zip of
`main.tex`, `refs.bib`, `sections/` and `figures/`: Overleaf has `acmart`. At 21:30 on day 1, download the source zip and commit it here,
together with the PDF (E3-4).

**Numbers.** Every number comes from `results/m1/summary.md` or `results/m3/`; name the file in a
comment next to it. No `\pending` may remain in the PDF that is submitted.

**Figures.** The scripts need matplotlib in a `uv` venv, as `docs/plan/README.md` does it:

```sh
uv venv /tmp/$USER/plotenv && VIRTUAL_ENV=/tmp/$USER/plotenv uv pip install matplotlib
/tmp/$USER/plotenv/bin/python -I docs/report/figures/src/block_diagram.py \
    --area results/m3/chip_area.csv --out docs/report/figures/block_diagram.pdf
/tmp/$USER/plotenv/bin/python -I docs/report/figures/src/milestones.py --out docs/report/figures/milestones.pdf
/tmp/$USER/plotenv/bin/python -I eval/plots.py --results results/m3 --out docs/report/figures
L=$PDK_ROOT; /tmp/$USER/plotenv/bin/python -I docs/report/figures/src/layout.py \
    --def $HOME/ASOC/Project/GenASM-16nm/runs/m1/pnr/genasm_top/outputs/genasm_top.def.gz \
    --lef $L/stdio/LEF/N16ADFP_StdIO.lef $L/bondpad/LEF/N16ADFP_BondPad.lef \
          $L/sram/LEF/N16ADFP_SRAM_100a.lef $L/pll/LEF/lef/n16adfp_pll_100a_10lm.lef \
    --out docs/report/figures/layout.pdf     # reads the run of record: sg9109 only
```
