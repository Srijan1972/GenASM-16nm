#!/usr/bin/env python3
"""flow/gls/sync_flops.py -- list the first-stage synchronizer flops of a gate-level netlist.

usage: sync_flops.py NETLIST TOP SCOPE

Prints one line per instance whose name matches *_sync_q1_reg* (sync2: data_sync_q1,
reset_sync: rst_sync_q1; docs/spec/spec.md section 6.3), as an xrun -tfile entry that turns
its timing checks off:

    PATH <SCOPE>.<hierarchical instance> -tcheck

These flops sample asynchronous signals by design, so a setup/hold or recovery/removal
violation on them is expected in gate-level simulation and would only inject X.
The netlist is structural Verilog as written by Genus or Innovus; hierarchy is followed
from TOP. Exit status 1 if TOP is not in the netlist.
"""

import re
import sys

KEYWORDS = {"input", "output", "inout", "wire", "assign", "supply0", "supply1", "tri", "reg",
            "parameter", "localparam", "defparam"}


def parse(text):
    """module name -> list of (cell or module type, instance name)."""
    text = re.sub(r"//[^\n]*", "", text)
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    modules = {}
    for m in re.finditer(r"\bmodule\s+(\S+?)\s*[(;].*?\bendmodule\b", text, flags=re.S):
        name = m.group(1)
        body = m.group(0)
        body = body[body.index(";") + 1:]
        insts = []
        for stmt in body.split(";"):
            # <type> <name> ( ...   where <name> may be an escaped identifier: \name<space>
            s = re.match(r"\s*([A-Za-z_][\w$]*)\s+(\\\S+|[A-Za-z_][\w$]*)\s*\(", stmt)
            if s and s.group(1) not in KEYWORDS:
                insts.append((s.group(1), s.group(2)))
        modules[name] = insts
    return modules


def walk(modules, module, path, out):
    for cell, inst in modules[module]:
        # An escaped identifier keeps its backslash and needs the trailing space in a path.
        here = path + "." + (inst + " " if inst.startswith("\\") else inst)
        if cell in modules:
            walk(modules, cell, here, out)
        elif re.search(r"_sync_q1_reg", inst):
            out.append(here)


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    netlist, top, scope = sys.argv[1:]
    opener = open
    if netlist.endswith(".gz"):
        import gzip
        opener = gzip.open
    with opener(netlist, "rt", errors="replace") as f:
        modules = parse(f.read())
    if top not in modules:
        print(f"sync_flops: module {top} is not in {netlist}", file=sys.stderr)
        return 1
    out = []
    walk(modules, top, scope, out)
    for path in out:
        print(f"PATH {path} -tcheck")
    return 0


if __name__ == "__main__":
    sys.exit(main())
