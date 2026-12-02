#!/usr/bin/env python3 -I
"""wear-sweep-r1 board + verdict builder (audit tooling, not shipped).

Reads <dir>/checks_*.csv and <dir>/frames written by BobV1Tests/WearSweepR1Tests.swift and writes
  <dir>/checks.csv            all rows merged, with the derived columns (pen_new, float_delta, ...) and flags
  <dir>/boards/items/<look>.png      one item: bodies down, poses across (flagged cells outlined)
  <dir>/boards/<slot>_rest34_pN.png  items down, bodies across, the 3/4 rest frame
  <dir>/boards/<slot>_worst_pN.png   items down, bodies across, the worst frame of each pair (label = pose + flags)
  <dir>/boards/combos_<kind>_<pose>.png, boards/room_<slot>_pN.png, boards/room_landscape.png
  <dir>/verdict.json, <dir>/verdict_table.md

usage: wear_sweep_boards.py <dir>
Thresholds (see THRESHOLDS) are anchored to bounds the repo already asserts: limb push 0.04 / 0.07 (WearFitAuditTests),
necklace float 0.03, mouth ellipse 0.9 posed / 1.0 at rest (WearTests).
"""
import csv, glob, json, os, sys
from collections import defaultdict
from PIL import Image, ImageDraw, ImageFont

D = sys.argv[1]
CELL = int(os.environ.get("BOARD_CELL", "256"))
THRESHOLDS = {
    "mouth_posed": 0.9,        # WearTests.testNoWearableCoversTheMouthOnAPosedSquashedBody: rest-space ellipse < 0.9
    "mouth_rest": 1.0,         # testNoWearableVertexIsInsideTheMouthKeepOutAtRest: >= 1.0
    "pen_new": 0.04,           # shipped limb bound (testAuditBodyWear): nothing buried more than 4 cm deeper than at rest
    "pen_hard": 0.07,          # testBodyWearNeverSinksIntoALimb bound
    "float": 0.03,             # necklace float bound (testBodyWearNeverSinksIntoALimb)
    "rest_float": 0.06,        # a piece whose closest vertex stands > 6 cm off the body at rest reads as floating
    "rest_sink": 0.03,         # authored buried deeper than 3 cm at rest: review
    "extras_n": 12,            # worn vertices within 3 mm of a species extra
    "bare": 1,                 # shoes: any uncovered low foot vertex
    "sole": 0.02,              # shoes: sole gap changed more than 2 cm from the standing value
    "track": 0.03,             # shoes: shell centre drifted more than 3 cm from the bean centre vs standing
    "cross": 0.003,            # combos: two slots' vertices closer than 3 mm
}
POSES = ["rest_front", "rest_34", "rest_side", "rest_back", "walk", "hop", "spring", "jacks", "sit", "sleep", "land", "hula"]
BODIES = ["Bob", "Pip", "Moss", "Lavender", "Teddy", "Pearl", "Panda", "Tiger", "Berry"]

def fnum(x):
    try: return float(x)
    except Exception: return None

rows = []
for p in sorted(glob.glob(D + "/checks_*.csv")):
    with open(p) as f:
        for r in csv.DictReader(f):
            rows.append(r)
by = {(r["item"], r["body"], r["pose"]): r for r in rows}

def flags_for(r):
    fl = []
    item, body, pose = r["item"], r["body"], r["pose"]
    if r["visible"] != "1":
        return fl, 0.0
    rest = by.get((item, body, "rest_front"))
    mouth = fnum(r["mouth_e"])
    sev = 0.0
    if mouth is not None:
        lim = THRESHOLDS["mouth_rest"] if pose.startswith("rest") else THRESHOLDS["mouth_posed"]
        if mouth < lim:
            fl.append("MOUTH %.2f" % mouth); sev = max(sev, 3.0)
    pen = fnum(r["pen_abs"]) or 0.0
    pen0 = (fnum(rest["pen_abs"]) if rest else 0.0) or 0.0
    r["pen_new"] = "%.4f" % max(0.0, pen - pen0)
    if pen - pen0 > THRESHOLDS["pen_new"]:
        fl.append("BURIED +%.3f in %s" % (pen - pen0, r["pen_owner"])); sev = max(sev, (pen - pen0) / THRESHOLDS["pen_new"] * (2.0 if pen - pen0 > THRESHOLDS["pen_hard"] else 1.0))
    if pose.startswith("rest") and pen > THRESHOLDS["rest_sink"] and r["slot"] not in ("feet",):
        fl.append("REST-SINK %.3f" % pen); sev = max(sev, pen / 0.04)
    smax = fnum(r["seat_max"]); smax0 = fnum(rest["seat_max"]) if rest else None
    if smax is not None and r["slot"] != "feet":
        if smax0 is not None:
            r["float_delta"] = "%.4f" % (smax - smax0)
            if smax - smax0 > THRESHOLDS["float"]:
                fl.append("FLOATS +%.3f" % (smax - smax0)); sev = max(sev, (smax - smax0) / THRESHOLDS["float"])
        if pose.startswith("rest") and smax > THRESHOLDS["rest_float"]:
            fl.append("REST-FLOAT %.3f" % smax); sev = max(sev, smax / THRESHOLDS["rest_float"])
    en = int(r["extras_n"] or 0)
    if en >= THRESHOLDS["extras_n"]:
        fl.append("EXTRAS %d verts" % en); sev = max(sev, 0.5 + en / 100.0)
    cm = fnum(r["cross_min"])
    if cm is not None and cm < THRESHOLDS["cross"]:
        fl.append("CROSS %.4f" % cm); sev = max(sev, 1.5)
    if r["slot"] == "feet":
        if int(r["bare_low"] or 0) >= THRESHOLDS["bare"]:
            fl.append("BARE-FOOT %s" % r["bare_low"]); sev = max(sev, 2.0)
        sg, sg0 = fnum(r["sole_gap"]), fnum(rest["sole_gap"]) if rest else None
        if sg is not None and sg0 is not None and abs(sg - sg0) > THRESHOLDS["sole"]:
            fl.append("SOLE %+.3f" % (sg - sg0)); sev = max(sev, abs(sg - sg0) / THRESHOLDS["sole"])
        if rest:
            t = [fnum(r["track_" + a]) or 0 for a in "xyz"]; t0 = [fnum(rest["track_" + a]) or 0 for a in "xyz"]
            dd = sum((a - b) ** 2 for a, b in zip(t, t0)) ** 0.5
            if dd > THRESHOLDS["track"]:
                fl.append("TRACK %.3f" % dd); sev = max(sev, dd / THRESHOLDS["track"])
    return fl, sev

for r in rows:
    r["pen_new"] = r.get("pen_new", ""); r["float_delta"] = r.get("float_delta", "")
    fl, sev = flags_for(r)
    r["flags"] = "; ".join(fl); r["sev"] = "%.2f" % sev

cols = list(rows[0].keys()) if rows else []
for c in ("pen_new", "float_delta", "flags", "sev"):
    if c not in cols: cols.append(c)
with open(D + "/checks.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=cols); w.writeheader()
    for r in rows: w.writerow(r)

try:
    FONT = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 13)
    BIG = ImageFont.truetype("/System/Library/Fonts/Menlo.ttc", 18)
except Exception:
    FONT = BIG = ImageFont.load_default()

def load(path, size=CELL):
    try:
        im = Image.open(os.path.join(D, path)).convert("RGB")
        return im.resize((size, size), Image.LANCZOS)
    except Exception:
        im = Image.new("RGB", (size, size), (60, 60, 60)); ImageDraw.Draw(im).text((8, size // 2), "no frame", fill=(200, 200, 200), font=FONT); return im

def cell(path, label, flagged=False, size=CELL):
    im = load(path, size)
    d = ImageDraw.Draw(im)
    d.rectangle([0, 0, size, 17], fill=(0, 0, 0)); d.text((3, 2), label[: size // 7], fill=(255, 90, 90) if flagged else (255, 255, 255), font=FONT)
    if flagged: d.rectangle([0, 0, size - 1, size - 1], outline=(255, 40, 40), width=3)
    return im

def sheet(grid, title, path, size=CELL):
    rows_n = len(grid); cols_n = max((len(r) for r in grid), default=0)
    if rows_n == 0: return
    W, H = cols_n * size, rows_n * size + 30
    out = Image.new("RGB", (W, H), (30, 30, 30)); ImageDraw.Draw(out).text((6, 6), title, fill=(255, 255, 255), font=BIG)
    for ri, row in enumerate(grid):
        for ci, im in enumerate(row):
            if im is not None: out.paste(im, (ci * size, 30 + ri * size))
    os.makedirs(os.path.dirname(path), exist_ok=True); out.save(path)

UNLISTED = {"hoodie", "raincoat"}
items = []
for r in rows:
    if r["item"] not in items and r["item"] not in UNLISTED and not r["item"].startswith("combo_"): items.append(r["item"])
slot_of = {r["item"]: r["slot"] for r in rows}
bodies_present = [b for b in BODIES if any(r["body"] == b for r in rows)]

# 1. per-item boards
for it in items:
    grid = []
    for b in bodies_present:
        row = []
        for p in POSES:
            r = by.get((it, b, p))
            if not r: continue
            if r["frame"] == "hidden-by-rule":
                im = Image.new("RGB", (CELL, CELL), (45, 45, 70)); ImageDraw.Draw(im).text((8, CELL // 2), "%s %s: hidden by rule" % (b, p), fill=(200, 200, 255), font=FONT); row.append(im); continue
            row.append(cell(r["frame"], "%s %s %s" % (b, p, r["flags"][:40]), bool(r["flags"])))
        grid.append(row)
    sheet(grid, it, "%s/boards/items/%s.png" % (D, it))

# 2. per-slot overview boards
PER = 8
for slot in sorted(set(slot_of.values())):
    its = [i for i in items if slot_of[i] == slot]
    for pg in range(0, len(its), PER):
        chunk = its[pg: pg + PER]
        g1, g2 = [], []
        for it in chunk:
            row1, row2 = [], []
            for b in bodies_present:
                r = by.get((it, b, "rest_34"))
                row1.append(cell(r["frame"], "%s %s" % (it, b), bool(r["flags"])) if r else None)
                cand = [by[(it, b, p)] for p in POSES if (it, b, p) in by and by[(it, b, p)]["visible"] == "1"]
                if cand:
                    w = max(cand, key=lambda x: float(x["sev"] or 0))
                    row2.append(cell(w["frame"], "%s %s %s" % (it[:14], b[:3], w["pose"]) + (" " + w["flags"] if w["flags"] else ""), bool(w["flags"])))
                else: row2.append(None)
            g1.append(row1); g2.append(row2)
        n = pg // PER
        sheet(g1, "%s: rest 3/4, columns %s" % (slot, ", ".join(bodies_present)), "%s/boards/%s_rest34_p%d.png" % (D, slot, n))
        sheet(g2, "%s: WORST frame per item x body (red = flagged), columns %s" % (slot, ", ".join(bodies_present)), "%s/boards/%s_worst_p%d.png" % (D, slot, n))

# 3. combos
combos = sorted({r["item"] for r in rows if r["item"].startswith("combo_")})
for kind in ("hf", "tn", "sr", "full"):
    cs = [c for c in combos if c.startswith("combo_" + kind + "_")]
    for pose in ("rest_34", "rest_back", "walk", "hop"):
        g = []
        for c in cs:
            g.append([cell(by[(c, b, pose)]["frame"], "%s %s" % (c[6:], b[:3]), bool(by[(c, b, pose)]["flags"])) if (c, b, pose) in by else None for b in bodies_present])
        sheet(g, "combos %s %s" % (kind, pose), "%s/boards/combos_%s_%s.png" % (D, kind, pose))

# 4. room camera (portrait set + landscape sample)
for slot in sorted(set(slot_of.values())):
    its = [i for i in items if slot_of[i] == slot]
    for pg in range(0, len(its), PER):
        chunk = its[pg: pg + PER]
        g = [[cell("frames_room/%s_%s.png" % (it, b), "%s %s" % (it[:16], b[:3])) for b in bodies_present] for it in chunk]
        if any(os.path.exists(os.path.join(D, "frames_room/%s_%s.png" % (it, bodies_present[0]))) for it in chunk):
            sheet(g, "room camera portrait: %s" % slot, "%s/boards/room_%s_p%d.png" % (D, slot, pg // PER))
land = sorted(glob.glob(D + "/frames_land/*.png"))
if land:
    sz = 384
    cols = 4
    g = []
    for i in range(0, len(land), cols):
        g.append([cell(os.path.relpath(p, D), os.path.basename(p)[:-4], False, sz) for p in land[i: i + cols]])
    sheet(g, "room camera LANDSCAPE sample", D + "/boards/room_landscape.png", sz)

# 5. verdict table
verdict = {}
for it in items:
    rs = [r for r in rows if r["item"] == it]
    flagged = [r for r in rs if r["flags"]]
    kinds = defaultdict(lambda: {"bodies": set(), "poses": set(), "worst": 0.0, "frame": "", "detail": ""})
    for r in flagged:
        for f in r["flags"].split("; "):
            k = f.split(" ")[0]
            e = kinds[k]; e["bodies"].add(r["body"]); e["poses"].add(r["pose"])
            if float(r["sev"]) >= e["worst"]: e["worst"] = float(r["sev"]); e["frame"] = r["frame"]; e["detail"] = f
    verdict[it] = {"slot": slot_of[it], "status": "FLAG" if kinds else "PASS",
                   "reasons": {k: {"bodies": sorted(v["bodies"]), "poses": sorted(v["poses"]), "worst": v["detail"], "frame": v["frame"]} for k, v in kinds.items()}}
json.dump(verdict, open(D + "/verdict.json", "w"), indent=1)
with open(D + "/verdict_table.md", "w") as f:
    f.write("| item | slot | verdict | reasons (bodies; poses; worst; frame) |\n|---|---|---|---|\n")
    for it in items:
        v = verdict[it]
        why = " ; ".join("%s: %s; %s; %s; %s" % (k, ",".join(x["bodies"]), ",".join(x["poses"]), x["worst"], x["frame"]) for k, x in v["reasons"].items())
        f.write("| %s | %s | %s | %s |\n" % (it, v["slot"], v["status"], why))
n_flag = sum(1 for v in verdict.values() if v["status"] == "FLAG")
print("items %d flagged %d" % (len(items), n_flag))
