#!/usr/bin/env python3
"""volley_ledger_table.py <folder> [out.md]: turns <folder>/ledger_real.txt (and ledger_kin.txt, when there) into the point-ledger table (markdown).
Run it with `python3 -I`. Reads the LEDGER / MATCH / HEADER lines written by BobV1Tests/VolleyLedgerTests.swift."""
import sys, os, re, statistics
from collections import Counter, defaultdict

PAYOUT_WIN = [305, 485, 665, 910]; PAYOUT_LOSS = [90, 145, 200, 270]   # VolleyTuning.drops
TIERS = ["sandcastle", "shore", "reef", "tidal"]

def parse(line):
    d = {}
    for m in re.finditer(r'(\w+)=("([^"]*)"|\[[^\]]*\]|\S+)', line):
        v = m.group(3) if m.group(3) is not None else m.group(2)
        d[m.group(1)] = v
    return d

def load(path):
    pts, matches, header = [], [], ""
    for ln in open(path):
        ln = ln.rstrip("\n")
        if ln.startswith("LEDGER "):
            d = parse(ln); d["n"] = int(d["n"]); d["secs"] = float(d["secs"]); pts.append(d)
        elif ln.startswith("MATCH "):
            d = parse(ln); d["secs"] = float(d["secs"]); d["earned"] = int(d["earned"]); d["win"] = int(d["win"]); d["finished"] = int(d["finished"]); d["points"] = int(d["points"]); matches.append(d)
        elif ln.startswith("HEADER ") or ln.startswith("CUTOFF") or ln.startswith("DONE"):
            header += ln + "\n"
    return pts, matches, header

def pct(a, b): return "%.0f%%" % (100.0 * a / b) if b else "-"
def med(xs): return "%.1f" % statistics.median(xs) if xs else "-"

def counts_table(pts, keyf, cols, title, out):
    rows = Counter(p["end"] for p in pts)
    order = sorted(rows, key=lambda e: -rows[e])
    colpts = {c: [p for p in pts if keyf(p) == c] for c in cols}
    out.append("**%s**\n" % title)
    out.append("| how the point ended | " + " | ".join("%s (n=%d)" % (c, len(colpts[c])) for c in cols) + " |")
    out.append("|---|" + "---|" * len(cols))
    for e in order:
        out.append("| %s | " % e + " | ".join("%d (%s)" % (sum(1 for p in colpts[c] if p["end"] == e), pct(sum(1 for p in colpts[c] if p["end"] == e), len(colpts[c]))) for c in cols) + " |")
    out.append("")

def section(route, pts, matches, header, out):
    out.append("## Route: %s\n" % route)
    out.append("```\n" + header.strip() + "\n```\n")
    scripts = [s for s in ["ideal", "sloppy", "idle"] if any(p["script"] == s for p in pts)] + sorted({p["script"] for p in pts} - {"ideal", "sloppy", "idle"})
    out.append("Points: %d in %d matches (%d unfinished matches).\n" % (len(pts), len(matches), sum(1 for m in matches if not m["finished"])))
    # 1. how points end, by script x server
    for s in scripts:
        sp = [p for p in pts if p["script"] == s]
        counts_table(sp, lambda p: p["server"] + " serves", ["player serves", "computer serves"], "How points end, script `%s` (%d points), split by who served" % (s, len(sp)), out)
    counts_table(pts, lambda p: p["script"], scripts, "How points end, all points, by script", out)
    counts_table(pts, lambda p: p["tier"], [t for t in TIERS if any(p["tier"] == t for p in pts)], "How points end, all scripts, by level (rank)", out)
    # 2. who got the point
    out.append("**Who scored, by who served (share of points the SERVING side won)**\n")
    out.append("| script | player serves: player scored | computer serves: computer scored |\n|---|---|---|")
    for s in scripts:
        a = [p for p in pts if p["script"] == s and p["server"] == "player"]; b = [p for p in pts if p["script"] == s and p["server"] == "computer"]
        out.append("| %s | %s of %d | %s of %d |" % (s, pct(sum(1 for p in a if p["winner"] == "player"), len(a)), len(a), pct(sum(1 for p in b if p["winner"] == "computer"), len(b)), len(b)))
    out.append("")
    # 3. free points: the end needs no opposing touch
    FREE = {"serve_never_struck", "serve_net", "serve_out", "serve_short_own_side", "rally_out", "rally_ball_into_net", "rally_short_own_side", "fourth_touch"}
    out.append("**Points handed over by an error of the side that LOST it** (serve never struck / into net / out / short, rally out / into net / short, fourth touch)\n")
    out.append("| script | player lost the point this way | computer lost the point this way | points total |\n|---|---|---|---|")
    for s in scripts:
        sp = [p for p in pts if p["script"] == s]
        pl = sum(1 for p in sp if p["end"] in FREE and p["winner"] == "computer"); co = sum(1 for p in sp if p["end"] in FREE and p["winner"] == "player")
        out.append("| %s | %d (%s) | %d (%s) | %d |" % (s, pl, pct(pl, len(sp)), co, pct(co, len(sp)), len(sp)))
    out.append("")
    # 4. serve table: the computer's serve and the player's serve
    out.append("**What happens to a serve (first touch of the point), by who served**\n")
    out.append("| server | serves | never struck | struck into net | struck out | short on own side | landed untouched, receiver still | ... moved, no jump | ... jumped/dived (honest) | ... rolled off a body | ... teammate mix-up | in play (a receiver touched it) |\n|---|---|---|---|---|---|---|---|---|---|---|---|")
    for who in ["player", "computer"]:
        sp = [p for p in pts if p["server"] == who]
        def c(*e): return sum(1 for p in sp if p["end"] in e)
        mix = c("serve_landed_untouched_receiver_mixup")
        inplay = len(sp) - c("serve_never_struck", "serve_net", "serve_out", "serve_short_own_side", "serve_landed_untouched_receiver_still", "serve_landed_untouched_receiver_moved", "serve_landed_untouched_receiver_attempt", "serve_landed_untouched_receiver_rolled_off", "serve_landed_untouched_receiver_mixup")
        out.append("| %s | %d | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (who, len(sp), *(("%d (%s)" % (x, pct(x, len(sp)))) for x in [c("serve_never_struck"), c("serve_net"), c("serve_out"), c("serve_short_own_side"), c("serve_landed_untouched_receiver_still"), c("serve_landed_untouched_receiver_moved"), c("serve_landed_untouched_receiver_attempt"), c("serve_landed_untouched_receiver_rolled_off"), mix, inplay])))
    out.append("")
    dm = [p for p in pts if "designed_miss=Y" in p["detail"] and p["end"].startswith("serve_")]
    out.append("Serve ends that carry a DESIGNED miss (the computer's `mishit` roll): %d of %d serve-phase point ends; by level: %s\n" % (len(dm), sum(1 for p in pts if p["end"].startswith("serve_")), dict(Counter(p["tier"] for p in dm))))
    # 5. rally length
    out.append("**Rally length (touches in the point, serve included; seconds from the toss)**\n")
    out.append("| script | points | median touches | 0-1 touches | 4+ touches | median seconds | mean seconds |\n|---|---|---|---|---|---|---|")
    for s in scripts + ["ALL"]:
        sp = [p for p in pts if s == "ALL" or p["script"] == s]
        out.append("| %s | %d | %s | %s | %s | %s | %.1f |" % (s, len(sp), med([p["n"] for p in sp]), pct(sum(1 for p in sp if p["n"] <= 1), len(sp)), pct(sum(1 for p in sp if p["n"] >= 4), len(sp)), med([p["secs"] for p in sp]), statistics.mean([p["secs"] for p in sp]) if sp else 0))
    out.append("")
    # 6. matches
    out.append("**Matches (first to 3, rally scoring): length, player win rate, coin payout**\n")
    out.append("| script | level | matches | player win rate | mean points/match | mean match seconds | mean coins/match | win pays | loss pays |\n|---|---|---|---|---|---|---|---|---|")
    for s in scripts:
        for t in TIERS + ["ALL"]:
            ms = [m for m in matches if m["script"] == s and (t == "ALL" or m["tier"] == t) and m["finished"]]
            if not ms: continue
            i = TIERS.index(t) if t != "ALL" else None
            out.append("| %s | %s | %d | %s | %.1f | %.0f | %.0f | %s | %s |" % (s, t, len(ms), pct(sum(m["win"] for m in ms), len(ms)), statistics.mean(m["points"] for m in ms), statistics.mean(m["secs"] for m in ms), statistics.mean(m["earned"] for m in ms), PAYOUT_WIN[i] if i is not None else "", PAYOUT_LOSS[i] if i is not None else ""))
    out.append("")
    # 6b. why own-side passes were dropped
    od = [p for p in pts if "own_drop=" in p["detail"]]
    if od:
        out.append("**Own-side drops (a pass, set or dig that came down on the hitter's own side): why nobody played it**\n")
        whys = ["designed_wild_pass", "teammate_went_missed", "teammate_did_not_go_reachable", "unreachable_in_time"]
        out.append("| team that dropped it | all | " + " | ".join(whys) + " |\n|---|---|" + "---|" * len(whys))
        for lab, who in [("player team", "computer"), ("computer team", "player")]:
            sel = [p for p in od if p["winner"] == who]
            out.append("| %s | %d | " % (lab, len(sel)) + " | ".join(str(sum(1 for p in sel if "own_drop=" + w in p["detail"])) for w in whys) + " |")
        out.append("")
    # 7. bug watch
    out.append("**Looks like a bug rather than a design (check the detail column of the ledger lines)**\n")
    nv = [p for p in pts if p["end"] == "serve_never_struck"]
    out.append("- serve never struck by the server: %d points (player serving %d, computer serving %d); of these the server never jumped: %d; jumped but the body never met the ball: %d" % (len(nv), sum(1 for p in nv if p["server"] == "player"), sum(1 for p in nv if p["server"] == "computer"), sum(1 for p in nv if "jumped=never" in p["detail"]), sum(1 for p in nv if "jumped=never" not in p["detail"])))
    for k in ["rally_teammate_mixup", "rally_pass_dropped_own_side", "fourth_touch", "soft_lock_60s", "rally_short_own_side", "forced", "other"]:
        out.append("- %s: %d" % (k, sum(1 for p in pts if p["end"] == k)))
    out.append("")

def main():
    folder = sys.argv[1]; dest = sys.argv[2] if len(sys.argv) > 2 else os.path.join(folder, "ledger_table.md")
    out = ["# Jelly Volleyball point ledger\n"]
    routes = {}
    for r in ["real", "kin"]:
        f = os.path.join(folder, "ledger_%s.txt" % r)
        if os.path.exists(f):
            routes[r] = load(f)
    if not routes: sys.exit("no ledger_real.txt / ledger_kin.txt in %s" % folder)
    for r, (pts, matches, header) in routes.items():
        section(r, pts, matches, header, out)
    if len(routes) == 2:
        out.append("## Cross-check: serve outcome on real soft bodies vs the kinematic stand-in\n")
        out.append("| route | serves | never struck | into net | out | landed untouched | received |\n|---|---|---|---|---|---|---|")
        for r, (pts, _, _) in routes.items():
            n = len(pts); c = lambda *e: sum(1 for p in pts if p["end"] in e)
            unt = sum(1 for p in pts if p["end"].startswith("serve_landed_untouched"))
            out.append("| %s | %d | %s | %s | %s | %s | %s |" % (r, n, pct(c("serve_never_struck"), n), pct(c("serve_net"), n), pct(c("serve_out"), n), pct(unt, n), pct(n - c("serve_never_struck", "serve_net", "serve_out", "serve_short_own_side") - unt, n)))
        out.append("")
    open(dest, "w").write("\n".join(out) + "\n")
    print("wrote", dest)

main()
