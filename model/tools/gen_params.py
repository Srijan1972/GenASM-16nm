#!/usr/bin/env python3
"""Generate the C header of design parameters from rtl/pkg/genasm_pkg.sv.

    python3 -I model/tools/gen_params.py --pkg rtl/pkg/genasm_pkg.sv --out runs/model/include/params.h

Every line of the form `localparam int NAME = <decimal>;` becomes `#define GENASM_NAME <decimal>`.
The package is the single source of design parameters, so the C model picks up a change of W, O
or NUM_PE on the next `make model`.

Until the package exists (M0 task S-2), the header is written from the values proposed in
docs/spec/spec.md section 1, and says so.
"""

import argparse
import os
import re
import sys

# docs/spec/spec.md section 1, used only while rtl/pkg/genasm_pkg.sv does not exist.
SPEC_DEFAULTS = [("NUM_PE", 64), ("WORD", 64), ("W", 64), ("O", 24), ("K_MAX", 64), ("BASE_W", 2)]

# The dump tool cannot be built without these.
REQUIRED = ("W", "O")

LOCALPARAM = re.compile(r"^\s*localparam\s+int\s+(?:unsigned\s+)?([A-Za-z_]\w*)\s*=\s*(\d+)\s*;")


def parse_package(path):
    params = []
    with open(path, encoding="ascii", errors="replace") as f:
        for line in f:
            match = LOCALPARAM.match(line)
            if match:
                params.append((match.group(1), int(match.group(2))))
    return params


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--pkg", required=True, help="path to genasm_pkg.sv")
    ap.add_argument("--out", required=True, help="header to write")
    args = ap.parse_args()

    if os.path.isfile(args.pkg):
        params = parse_package(args.pkg)
        source = "generated from " + os.path.basename(args.pkg)
    else:
        params = list(SPEC_DEFAULTS)
        source = ("%s does not exist yet: values proposed in docs/spec/spec.md section 1"
                  % os.path.basename(args.pkg))
        print("gen_params.py: %s not found, using the spec's proposed values" % args.pkg,
              file=sys.stderr)

    names = [name for name, _ in params]
    missing = [name for name in REQUIRED if name not in names]
    if missing:
        sys.exit("gen_params.py: %s has no 'localparam int %s = <decimal>;' line"
                 % (args.pkg, missing[0]))
    duplicates = sorted({name for name in names if names.count(name) > 1})
    if duplicates:
        sys.exit("gen_params.py: %s defines %s more than once" % (args.pkg, duplicates[0]))

    lines = [
        "// params.h -- %s." % source,
        "// Written by model/tools/gen_params.py. Do not edit.",
        "#ifndef GENASM_PARAMS_H",
        "#define GENASM_PARAMS_H",
        "",
    ]
    lines += ["#define GENASM_%s %d" % (name, value) for name, value in params]
    lines += ["", "#endif", ""]
    text = "\n".join(lines)

    # Leave the file alone if nothing changed, so make does not rebuild the tools.
    try:
        with open(args.out, encoding="ascii") as f:
            if f.read() == text:
                return
    except OSError:
        pass
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="ascii") as f:
        f.write(text)


if __name__ == "__main__":
    main()
