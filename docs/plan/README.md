# Execution plan

`GenASM_N16_Execution_Plan.pdf` is the overall plan: work by milestone, relative schedule, repository
layout, server tools, PDK contents and their design consequences, risks. It contains TSMC-derived
numbers, so keep it inside the team.

To regenerate it after editing `src/make_plan.py` (needs reportlab; fonts are the server's
Liberation Sans and DejaVu Sans Mono):

```sh
uv venv /tmp/$USER/pdfenv && VIRTUAL_ENV=/tmp/$USER/pdfenv uv pip install reportlab
/tmp/$USER/pdfenv/bin/python -I docs/plan/src/make_plan.py docs/plan/GenASM_N16_Execution_Plan.pdf
```
