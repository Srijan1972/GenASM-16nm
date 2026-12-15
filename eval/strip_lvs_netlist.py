#!/usr/bin/env python3
import gzip
import re
import sys
from collections import Counter

if len(sys.argv) != 3:
    sys.exit("usage: strip_lvs_netlist.py <in.lvs.v or .v.gz> <out.lvs.v>")
src, dst = sys.argv[1], sys.argv[2]
opener = gzip.open if src.endswith(".gz") else open
with opener(src, "rt") as fh:
    text = fh.read()

pattern = re.compile(r"^[ \t]*((?:TAPCELL|BOUNDARY_|FILL)\w*)[ \t]+[^;]*;[ \t]*\n", re.M)
dropped = Counter()


def drop(match):
    dropped[match.group(1)] += 1
    return ""


out = pattern.sub(drop, text)
before = len(re.findall(r"^[ \t]*module\b", text, re.M)), len(re.findall(r"^[ \t]*endmodule\b", text, re.M))
after = len(re.findall(r"^[ \t]*module\b", out, re.M)), len(re.findall(r"^[ \t]*endmodule\b", out, re.M))
if before != after or before[0] != before[1]:
    sys.exit("module count changed (%s -> %s): nothing written" % (before, after))
left = re.findall(r"^[ \t]*((?:TAPCELL|BOUNDARY_|FILL)\w*)[ \t]", out, re.M)
if left:
    sys.exit("%d physical-only instances still present (%s): nothing written" % (len(left), left[0]))
with open(dst, "w") as fh:
    fh.write(out)
for cell in sorted(dropped):
    print("%8d  %s" % (dropped[cell], cell))
print("%8d  instances removed, %d modules kept, written to %s" % (sum(dropped.values()), after[0], dst))
