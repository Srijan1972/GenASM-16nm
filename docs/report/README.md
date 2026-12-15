# Final report (M3, E3-2)

ACM small format, as the proposal: `acmart` with `acmsmall,screen,nonacm` only. The server has no
LaTeX, so the report is built in Overleaf.

| Path | What |
|---|---|
| `main.tex` | the document; `\pending{...}` (red) marks text that waits for an M3 task |
| `sections/NN_*.tex` | one file per section; the comment at the top names the owner and the sources |
| `refs.bib` | references (the proposal's six, plus those added for the report) |
| `figures/*.pdf` | figures; `figures/src/*.py` draws them, `eval/plots.py` (H3-3) draws the plots |

**Overleaf.** Create the project from the course's ACM template. Then upload `main.tex`, `refs.bib`,
`sections/` and `figures/*.pdf` over it. At 21:30 on day 1, download the source zip and commit it here,
together with the PDF (E3-4).

**Numbers.** Every number comes from `results/m1/summary.md` or `results/m3/`; name the file in a
comment next to it. No `\pending` may remain in the PDF that is submitted.

**Figures.** The scripts need matplotlib in a `uv` venv, as `docs/plan/README.md` does it:

```sh
uv venv /tmp/$USER/plotenv && VIRTUAL_ENV=/tmp/$USER/plotenv uv pip install matplotlib
/tmp/$USER/plotenv/bin/python -I docs/report/figures/src/block_diagram.py \
    --area results/m3/chip_area.csv --out docs/report/figures/block_diagram.pdf
/tmp/$USER/plotenv/bin/python -I docs/report/figures/src/milestones.py --out docs/report/figures/milestones.pdf
```
