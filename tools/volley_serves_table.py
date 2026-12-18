#!/usr/bin/env python3
"""volley_serves_table.py <folder> [out.md]: the serve table from <folder>/ledger_serves.txt (the serve-only loop): per server side and level, how many serves were never struck, out, into the net,
landed untouched, or received (end `forced` with 2+ touches = received). Run with `python3 -I`."""
import sys, os, re
from collections import defaultdict
def parse(line):
    d = {}
    for m in re.finditer(r'(\w+)=("([^"]*)"|\[[^\]]*\]|\S+)', line):
        d[m.group(1)] = m.group(3) if m.group(3) is not None else m.group(2)
    return d
folder = sys.argv[1]; dest = sys.argv[2] if len(sys.argv) > 2 else os.path.join(folder, "serves_table.md")
pts = [parse(l) for l in open(os.path.join(folder, "ledger_serves.txt")) if l.startswith("LEDGER ")]
def cls(p):
    n = int(p["n"]); e = p["end"]
    if e == "serve_never_struck": return "never struck"
    if e == "serve_net": return "into net"
    if e == "serve_out": return "out"
    if e == "serve_short_own_side": return "short"
    if e.startswith("serve_landed_untouched"): return "untouched (receiver missed)"
    return "received"
cols = ["never struck", "out", "into net", "short", "untouched (receiver missed)", "received"]
out = ["# Serve-only loop, real bodies\n", "Serves: %d\n" % len(pts)]
def table(title, sel_fn):
    out.append("**%s**\n" % title)
    out.append("| group | serves | " + " | ".join(cols) + " | fault % (out+net+short) |\n|---|---|" + "---|" * (len(cols) + 1))
    groups = defaultdict(list)
    for p in pts:
        g = sel_fn(p)
        for k in (g if isinstance(g, list) else [g]): groups[k].append(p)
    for k in sorted(groups):
        v = groups[k]; c = defaultdict(int)
        for p in v: c[cls(p)] += 1
        f = c["out"] + c["into net"] + c["short"]
        out.append("| %s | %d | " % (k, len(v)) + " | ".join(str(c[x]) for x in cols) + " | %.1f%% |" % (100.0 * f / len(v)))
    out.append("")
table("By server side and level", lambda p: "%s / %s" % (p["server"], p["tier"]))
table("By server side", lambda p: p["server"])
table("By server side and script (player serves: quality of the serve matters)", lambda p: "%s / %s" % (p["server"], p["script"]))
table("All", lambda p: "ALL")
# quality of the player's serves
out.append("**Player serves by quality of the serve touch** (the first touch's quality)\n")
out.append("| quality | serves | never struck | out | into net |\n|---|---|---|---|---|")
q = defaultdict(list)
for p in pts:
    if p["server"] == "player":
        m = re.search(r'serve:(\w+)@', p["touches"]); q[m.group(1) if m else "none"].append(p)
for k in sorted(q):
    v = q[k]; out.append("| %s | %d | %d | %d | %d |" % (k, len(v), sum(1 for p in v if cls(p) == "never struck"), sum(1 for p in v if cls(p) == "out"), sum(1 for p in v if cls(p) == "into net")))
q = defaultdict(list)
out.append("\n**Computer serves by quality of the serve touch**\n")
out.append("| quality | serves | never struck | out | into net |\n|---|---|---|---|---|")
for p in pts:
    if p["server"] == "computer":
        m = re.search(r'serve:(\w+)@', p["touches"]); q[m.group(1) if m else "none"].append(p)
for k in sorted(q):
    v = q[k]; out.append("| %s | %d | %d | %d | %d |" % (k, len(v), sum(1 for p in v if cls(p) == "never struck"), sum(1 for p in v if cls(p) == "out"), sum(1 for p in v if cls(p) == "into net")))
open(dest, "w").write("\n".join(out) + "\n"); print("wrote", dest)
