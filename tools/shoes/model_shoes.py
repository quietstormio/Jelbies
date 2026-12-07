"""Model the nine Jelbie shoes in Blender and export <case>.json (see tools/shoes/convert_shoe_art.py for the next step).

  /Applications/Blender.app/Contents/MacOS/Blender -b -P tools/shoes/model_shoes.py -- <foot_bean.json> <outdir> [--preview <pngdir>] [--only name,name]
"""
import sys, os, json, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np
import shoekit as K
from shoekit import *

argv = sys.argv[sys.argv.index("--") + 1:]
BEAN = json.load(open(argv[0])); OUT = argv[1]
PREVIEW = argv[argv.index("--preview") + 1] if "--preview" in argv else None
ONLY = argv[argv.index("--only") + 1].split(",") if "--only" in argv else None
os.makedirs(OUT, exist_ok=True)
skin = K.Skin(BEAN)
SOLE_TOP = 0.034

# ------------------------------------------------------------------ helpers on the skin
def top_y(z, x=0.0):
    h = skin.smooth_hit(np.array([x, 0.5, z]), np.array([0, -1, 0.0]))
    return None if h is None else h[0][1]

def over_path(z, deg0=-80, deg1=80, n=17, yfrac=0.5, lift=0.0, thick=None):
    """Points over the foot at height-position z, from angle deg0 to deg1 around the length axis (0 = straight up); returns P, N (shell-offset)."""
    ty = top_y(z)
    if ty is None: return None
    yc = ty * yfrac
    P, N = [], []
    for d in np.linspace(deg0, deg1, n):
        t = math.radians(d)
        h = skin.smooth_hit(np.array([0, yc, z]), np.array([math.sin(t), math.cos(t), 0]))
        if h is None: continue
        if h[0][1] < SOLE_TOP + 0.004: continue
        P.append(h[0] + h[1] * (thick(h[0][None])[0] + lift if thick else lift)); N.append(h[1])
    return np.array(P), np.array(N)

def back_path(y, deg, n=15, thick=None, lift=0.0, zc=0.0):
    """Round the back of the foot at height y: from the left side (-deg) over the heel (0) to the right side (+deg)."""
    P, N = [], []
    for d in np.linspace(-deg, deg, n):
        t = math.radians(d)
        h = skin.smooth_hit(np.array([0, y, zc]), np.array([math.sin(t), 0, -math.cos(t)]))
        if h is None: continue
        P.append(h[0] + h[1] * ((thick(h[0][None])[0] if thick else 0) + lift)); N.append(h[1])
    return np.array(P), np.array(N)

def front_path(yfn, deg, n=13, thick=None, lift=0.0, zc=0.0):
    P, N = [], []
    for d in np.linspace(-deg, deg, n):
        t = math.radians(d)
        h = skin.smooth_hit(np.array([0, yfn(d), zc]), np.array([math.sin(t), 0, math.cos(t)]))
        if h is None: continue
        P.append(h[0] + h[1] * ((thick(h[0][None])[0] if thick else 0) + lift)); N.append(h[1])
    return np.array(P), np.array(N)

def side_path(sign, zy, lift=0.0, thick=None, yc=None):
    """Points on the side wall (x sign) along the (z, y) polyline `zy`: cast along the x axis from the middle."""
    P, N = [], []
    for z, y in zy:
        h = skin.smooth_hit(np.array([0, y, z]), np.array([sign, 0, 0]))
        if h is None: continue
        P.append(h[0] + h[1] * ((thick(h[0][None])[0] if thick else 0) + lift)); N.append(h[1])
    return np.array(P), np.array(N)

def collar(y, colour, thick, r=0.007, lift=0.0):
    o = outline_at(skin, y, 48, (0.0, 0.0))
    P2, _ = offset2d(o[:, :2], 0.0)
    pts = []
    for x, z in P2:
        d = np.array([x, 0, z]); d = d / max(np.linalg.norm(d), 1e-9)
        h = skin.smooth_hit(np.array([0, y, 0]) + d * 0.0, d) if False else None
        pts.append((x, y, z))
    pts = np.array(pts)
    # push out along the horizontal normal by the shell thickness
    c = pts.mean(0)
    out = pts + normalize((pts - c) * np.array([1, 0, 1])) * (thick(pts)[:, None] + lift)
    return tube(out, r, colour, sides=7, closed=True, caps=False)

PARTS = {}
def shoe(name):
    def deco(fn):
        PARTS[name] = fn
        return fn
    return deco

CLIP = [0.03, 0.19]

def mk_sole(top, flare):
    CLIP[0] = max(CLIP[0], top + 0.003)
    return Sole(skin, top=top, flare=flare, n=36)

def upper_cut(y0=0.026, y1=0.19):
    CLIP[0], CLIP[1] = y0 + 0.004, y1
    c = Cut(skin.V, skin.N, skin.F)
    c.cut(lambda V: V[:, 1] - y0); c.cut(lambda V: y1 - V[:, 1])
    c = c.keep(lambda V: V[:, 1] - y0).keep(lambda V: y1 - V[:, 1])
    return c

def panel_part(field, thick, colour, height=0.004, ramp=0.006, base=None, flag=0, extra=None, fine=False):
    lv = [ramp * k / 3 for k in (1, 2, 3)]
    if base is None:
        base = Cut(skin.V1, skin.N1, skin.F1) if fine else Cut(skin.V, skin.N, skin.F)
        base.cut(lambda V: V[:, 1] - CLIP[0]); base.cut(lambda V: CLIP[1] - V[:, 1])
        base = base.keep(lambda V: V[:, 1] - CLIP[0]).keep(lambda V: CLIP[1] - V[:, 1])
    c = K.panel(skin, field, lv, base=base, fine=fine)
    def raise_fn(V0):
        f = field(V0)
        h = height * K.smooth(0, ramp, f)
        return h if extra is None else h + extra(V0)
    return to_part(c, thick, colour, raise_fn=raise_fn, flag=flag)

# ------------------------------------------------------------------ shared pieces
rng = np.random.default_rng(7)

def piping(c, th, colour, pred, r=0.0065, lift=0.0, sides=6):
    """A tube following the boundary of the cut upper where pred(mid) (a rolled collar / elastic edge)."""
    parts = []
    for loop in K.boundary_loops(c, pred):
        if len(loop) < 6: continue
        loop = loop[::3]
        P = c.V0[loop] + c.N0[loop] * (th(c.V0[loop])[:, None] + lift)
        closed = np.linalg.norm(P[0] - P[-1]) < 0.045 and len(loop) > 10
        parts.append(tube(P, r, colour, sides=sides, closed=closed, caps=not closed))
    return parts

def piping_ring(y, th, colour, lift=0.0, r=0.004, n=28):
    """A thin tube round the boot at height y (the cuff's edge line)."""
    pts = []
    for k in range(n):
        t = 2 * math.pi * k / n
        h = skin.smooth_hit(np.array([0, y, 0.0]), np.array([math.sin(t), 0, math.cos(t)]))
        if h is None: continue
        pts.append(h[0] + h[1] * (th(h[0][None])[0] + lift))
    return [tube(np.array(pts), r, colour, sides=5, closed=True, caps=False)] if len(pts) > 6 else []

def drop(p, n, size, colour):
    """A raindrop decal: a teardrop of raised triangles on the shell (point up)."""
    n = np.asarray(n) / np.linalg.norm(n)
    up = np.array([0, 1.0, 0]); up = up - n * (up @ n); up /= np.linalg.norm(up); side = np.cross(n, up)
    prof = []
    for k in range(12):
        t = 2 * math.pi * k / 12
        x, y = math.sin(t), -math.cos(t)
        # round bottom, pointed top
        r = 1.0 if y < 0.0 else max(0.0, 1.0 - y) * 0.9 + 0.1 * (1 - y)
        prof.append((x * r * 0.7, y * (1.5 if y > 0 else 1.0)))
    V = [p + n * 0.004 * 1.0 + up * 0.0]
    for x, y in prof: V.append(p + n * 0.0015 + side * x * size + up * y * size)
    V.append(p + n * 0.004)
    # fan from the centre
    F = [(0, 1 + k, 1 + (k + 1) % 12) for k in range(12)]
    part = Part(np.array(V[:13]), F, colour, weld=False)
    fn = np.cross(part.V[part.F[:, 1]] - part.V[part.F[:, 0]], part.V[part.F[:, 2]] - part.V[part.F[:, 0]])
    if (fn @ n).sum() < 0: part.F = part.F[:, ::-1].copy()
    return part

def laces(zs, th, colour, deg=72, half=0.0075, height=0.0035, lift=0.0043, eyelet=None, n=11, yfrac=0.5):
    parts = []
    for z in zs:
        r = over_path(z, -deg, deg, n, thick=th, lift=lift, yfrac=yfrac)
        if r is None or len(r[0]) < 4: continue
        P, N = r
        parts.append(make_ribbon(P, N, half, height, colour))
        if eyelet is not None:
            for k in (0, len(P) - 1):
                parts.append(dome(P[k] + N[k] * 0.002, N[k], half, 0.003, eyelet, sides=6, rings=1))
    return parts

def side_stripes(s_list, zy, th, colour, half=0.010, height=0.0035, lift=0.0):
    parts = []
    for s in s_list:
        P, N = side_path(s, zy, lift=lift, thick=th)
        if len(P) > 2: parts.append(make_ribbon(P, N, half, height, colour))
    return parts

def blob(c3, r3):
    c3 = np.asarray(c3, float); r3 = np.asarray(r3, float)
    return lambda V: (1.0 - np.linalg.norm((V - c3) / r3, axis=1)) * float(np.min(r3))

def spot(point_fn_dir, th, colour, rad, height, ramp=0.004, base=None):
    """A round raised patch on the skin around a point found by a ray (origin, direction)."""
    o, d = point_fn_dir
    h = skin.smooth_hit(np.array(o), np.array(d))
    if h is None: return None
    p, n = h
    return panel_part(blob(p, [rad] * 3), th, colour, height, ramp, base=base)

def star_field(cz, cy, R, r, sign, rot=90.0):
    def f(V):
        dz, dy = V[:, 2] - cz, V[:, 1] - cy
        dist = np.sqrt(dz * dz + dy * dy) + 1e-9
        th = np.degrees(np.arctan2(dy, dz)) - rot
        a = np.abs(((th + 36) % 72) - 36)             # 0 at a tip ... 36 at the inner vertex
        rho = R + (r - R) * (a / 36.0)
        return np.minimum(rho - dist, (sign * V[:, 0] - 0.04) * 0.5)
    return f

def hit_over(z, x=0.0, y0=0.5):
    h = skin.smooth_hit(np.array([x, y0, z]), np.array([0, -1, 0.0]))
    return h

def bow(p, n, colour, knot_colour, size=1.0, lat=(1, 0, 0), th_lift=0.0):
    """A little bow on the skin at p (normal n): two ellipse loops (flattened tubes) and a knot."""
    n = np.asarray(n) / np.linalg.norm(n)
    a = np.asarray(lat, float); a = a - n * (a @ n); a /= np.linalg.norm(a)
    b = np.cross(n, a)
    parts = []
    for sgn in (-1, 1):
        pts = []
        for k in range(18):
            t = 2 * math.pi * k / 18
            l = sgn * 0.034 * size * (1 - math.cos(t)) / 2
            f = 0.020 * size * math.sin(t) * (0.45 + 0.55 * (1 - math.cos(t)) / 2)
            u = 0.006 * size * (1 - math.cos(t)) / 2
            pts.append(p + n * (0.005 * size + u) + a * l + b * f)
        parts.append(tube(np.array(pts), 0.0055 * size, colour, sides=6, closed=True, caps=False, squash=0.65, up=n))
    parts.append(uvsphere(p + n * 0.007 * size, [0.0075 * size] * 3, knot_colour, 8, 6))
    # tails
    for sgn in (-1, 1):
        pts = [p + n * 0.004 * size + a * sgn * 0.004 * size + b * (-0.004 * size), p + n * 0.003 * size + a * sgn * 0.018 * size - b * 0.020 * size,
               p + n * 0.003 * size + a * sgn * 0.026 * size - b * 0.034 * size]
        parts.append(tube(np.array(pts), 0.0045 * size, colour, sides=5, caps=True, squash=0.6, up=n))
    return parts

# ------------------------------------------------------------------ 1. mint sneakers
@shoe("sneakerMint")
def mint():
    mint_c, white, teal, navy = hexc("8fe3c4"), hexc("fbfbf6"), hexc("2fb59a"), hexc("2a3f4f")
    th = lambda V: 0.010 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)
    parts = [to_part(up, th, mint_c)]
    parts += piping(up, th, white, lambda m: m[1] > 0.1, r=0.0075, lift=0.001)
    sole = mk_sole(SOLE_TOP, 0.016)
    parts.append(sole.build([(0, 0.010, navy), (0.010, 0.019, white), (0.019, 0.025, teal), (0.025, SOLE_TOP, white)], ledge_colour=white))
    parts.append(panel_part(lambda V: V[:, 2] - 0.095, th, white, 0.005))
    parts.append(panel_part(lambda V: -0.085 - V[:, 2], th, teal, 0.004))
    parts.append(panel_part(lambda V: np.minimum(0.026 - np.abs(V[:, 0]), np.minimum(V[:, 2] + 0.01, 0.085 - V[:, 2])), th, hexc("c8f5e6"), 0.005))
    parts += laces((0.0, 0.030, 0.060), th, white, eyelet=hexc("8c99a0"))
    for off in (0.0, 0.022):             # a pair of slanted side stripes
        parts += side_stripes((-1, 1), [(z + off * 0.0, 0.038 + (z + 0.07 - off) * 0.55) for z in np.linspace(-0.065 + off, 0.045 + off, 8)], th, teal, half=0.0055, height=0.003)
    return parts

# ------------------------------------------------------------------ 2. sunny sandals
@shoe("sneakerSun")
def sandals():
    sun, cork, tan, white = hexc("ffcf3d"), hexc("f4dcae"), hexc("b9814f"), hexc("fff8e8")
    th = lambda V: 0.004 * np.ones(len(V))
    parts = []
    sole = mk_sole(0.036, 0.017)
    parts.append(sole.build([(0, 0.012, tan), (0.012, 0.036, cork)], ledge_colour=cork, ledge_in=0.05))
    for z, half in ((0.075, 0.021), (-0.075, 0.016)):
        r = over_path(z, -118, 118, 21, thick=th, lift=0.0, yfrac=0.45)
        if r is None: continue
        P, N = r
        parts.append(make_ribbon(P, N, half, 0.009, sun))
        for k in (0, len(P) - 1):
            parts.append(dome(P[k] + N[k] * 0.003, N[k], 0.011, 0.007, white, sides=8, rings=1))
    # a daisy on the toe strap
    h = hit_over(0.075)
    if h is not None:
        p, n = h; p = p + n * (0.004 + 0.007)
        a = np.array([1.0, 0, 0]); a = a - n * (a @ n); a /= np.linalg.norm(a); b = np.cross(n, a)
        for k in range(6):
            t = 2 * math.pi * k / 6
            parts.append(uvsphere(p + (a * math.cos(t) + b * math.sin(t)) * 0.0165 + n * 0.001, [0.0105, 0.0045, 0.0105], white, 8, 5, rot=np.column_stack([a, n, b])))
        parts.append(uvsphere(p + n * 0.004, [0.0085, 0.006, 0.0085], hexc("f4a62a"), 8, 5, rot=np.column_stack([a, n, b])))
    for sx in (-1, 1):             # a thin strap from the toe strap down to the sole at each side of the toes
        pass
    return parts

# ------------------------------------------------------------------ 3. coral clogs
@shoe("sneakerCoral")
def clogs():
    coral, dark, cream, white = hexc("ff7f6b"), hexc("d94f45"), hexc("f6e6cf"), hexc("fff4e6")
    th = lambda V: 0.014 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)
    parts = [to_part(up, th, coral)]
    parts += piping(up, th, dark, lambda m: m[1] > 0.1, r=0.0085, lift=0.0)
    sole = mk_sole(0.038, 0.018)
    parts.append(sole.build([(0, 0.012, dark), (0.012, 0.038, cream)], ledge_colour=cream, ledge_in=0.05))
    parts.append(panel_part(lambda V: V[:, 2] - 0.10, th, hexc("ff9a88"), 0.006, ramp=0.008))       # the rounded bumper
    # perforations (a hex of dark holes on the toe box)
    holes = [(0.0, 0.085), (0.028, 0.085), (-0.028, 0.085), (0.014, 0.060), (-0.014, 0.060), (0.0, 0.035), (0.028, 0.035), (-0.028, 0.035), (0.014, 0.110), (-0.014, 0.110)]
    for x, z in holes:
        h = hit_over(z, x)
        if h is None: continue
        p, n = h
        parts.append(dome(p + n * (th(p[None])[0] - 0.001), n, 0.0075, 0.0015, hexc("7a2a2a"), sides=10, rings=1))
    # heel strap with pivots: a band round the back, riveted at the sides
    r = back_path(0.105, 100, 19, thick=th, lift=0.0)
    if len(r[0]) > 4:
        P, N = r; parts.append(make_ribbon(P, N, 0.013, 0.006, dark))
        for k in (0, len(P) - 1):
            parts.append(dome(P[k] + N[k] * 0.004, N[k], 0.011, 0.006, white, sides=8, rings=1))
    return parts

# ------------------------------------------------------------------ 4. rain boots
@shoe("rainBoots")
def rainboots():
    yel, dyel, navy, white, blue = hexc("ffc81e"), hexc("ffb000"), hexc("27324f"), hexc("fff6d8"), hexc("4aa8ff")
    th = lambda V: 0.012 * np.ones(len(V))
    up = upper_cut(0.026, 0.185)
    parts = [to_part(up, th, yel)]
    sole = mk_sole(SOLE_TOP, 0.015)
    parts.append(sole.build([(0, 0.012, navy), (0.012, SOLE_TOP, yel)], ledge_colour=yel))
    parts.append(panel_part(lambda V: V[:, 2] - 0.11, th, dyel, 0.004, ramp=0.007))
    parts.append(panel_part(lambda V: np.minimum(V[:, 1] - 0.138, 0.185 - V[:, 1]), th, white, 0.008, ramp=0.008))      # the folded cuff
    parts += piping(up, th, white, lambda m: m[1] > 0.1, r=0.0085, lift=0.005)
    parts += piping_ring(0.138, th, navy, lift=0.0075, r=0.0035)
    for s in (-1, 1):                         # raindrops
        for (z, y) in ((-0.03, 0.085), (0.025, 0.07), (-0.075, 0.07)):
            h = skin.smooth_hit(np.array([0, y, z]), np.array([s, 0, 0]))
            if h is None: continue
            p, n = h
            parts.append(drop(p + n * (th(p[None])[0] - 0.001), n, 0.011, blue))
    return parts

# ------------------------------------------------------------------ 5. glitter shoes (mary janes)
@shoe("glitterShoes")
def glitter():
    pink, gold, rose, white = hexc("ff6fb5"), hexc("ffd86b"), hexc("ffa6d4"), hexc("ffffff")
    th = lambda V: 0.010 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)
    parts = [to_part(up, th, pink)]
    parts += piping(up, th, rose, lambda m: m[1] > 0.1, r=0.006, lift=0.001)
    sole = mk_sole(0.030, 0.014)
    parts.append(sole.build([(0, 0.010, hexc("ffe9f4")), (0.010, 0.030, rose)], ledge_colour=rose))
    parts.append(panel_part(lambda V: V[:, 2] - 0.10, th, hexc("ff9ccc"), 0.003))
    # the mary-jane strap and button
    r = over_path(0.035, -112, 112, 21, thick=th, lift=0.0, yfrac=0.45)
    P, N = r
    parts.append(make_ribbon(P, N, 0.011, 0.005, gold))
    parts.append(dome(P[-1] + N[-1] * 0.004, N[-1], 0.011, 0.007, hexc("fff0b0"), sides=8, rings=1))
    parts.append(dome(P[0] + N[0] * 0.004, N[0], 0.011, 0.007, hexc("fff0b0"), sides=8, rings=1))
    # sequins: little four-pointed diamonds all over (they twinkle in the app)
    pts = []
    V0, N0 = skin.V, skin.N
    cand = np.where((V0[:, 1] > 0.045) & (V0[:, 1] < 0.17) & (np.abs(V0[:, 2] - 0.035) > 0.025))[0]
    rng.shuffle(cand)
    chosen = []
    for i in cand:
        if all(np.linalg.norm(V0[i] - V0[j]) > 0.030 for j in chosen): chosen.append(i)
        if len(chosen) >= 44: break
    for k, i in enumerate(chosen):
        col = [gold, white, hexc("ffd0ea")][k % 3]
        parts.append(octa(V0[i] + N0[i] * (th(V0[i][None])[0] - 0.0005), N0[i], 0.0078 + 0.0015 * (k % 3), col, flag=2))
    return parts

# ------------------------------------------------------------------ 6. high-tops
@shoe("hightopRed")
def hightops():
    red, white, black = hexc("e63a3a"), hexc("fffaf0"), hexc("1f1f26")
    th = lambda V: 0.011 * np.ones(len(V))
    up = upper_cut(0.026, 0.195)
    parts = [to_part(up, th, red)]
    parts += piping(up, th, white, lambda m: m[1] > 0.12, r=0.0095, lift=0.0015)
    sole = mk_sole(0.038, 0.018)
    parts.append(sole.build([(0, 0.010, black), (0.010, 0.026, white), (0.026, 0.031, red), (0.031, 0.038, white)], ledge_colour=white, ledge_in=0.04))
    parts.append(panel_part(lambda V: V[:, 2] - 0.09, th, white, 0.006, ramp=0.007))
    parts.append(panel_part(lambda V: np.minimum(0.028 - np.abs(V[:, 0]), np.minimum(V[:, 2] + 0.06, 0.08 - V[:, 2])), th, hexc("fff0e6"), 0.005))
    parts += laces((-0.04, -0.012, 0.016, 0.044, 0.072), th, white, eyelet=hexc("d9d9d9"), half=0.007, height=0.0038, yfrac=0.55)
    for s in (-1, 1):
        parts.append(panel_part(star_field(-0.035, 0.078, 0.030, 0.013, s), th, white, 0.0045, ramp=0.003, fine=True))
    parts.append(panel_part(lambda V: -0.09 - V[:, 2], th, white, 0.004))
    return parts

# ------------------------------------------------------------------ 7. ballet flats
@shoe("balletPink")
def ballet():
    pink, deep, suede, white = hexc("ffb3d1"), hexc("ff86b6"), hexc("e8c9a9"), hexc("fff4f8")
    th = lambda V: 0.008 * np.ones(len(V))
    vamp = lambda V: (0.050 + 0.12 * K.smooth(0.02, 0.085, V[:, 2])) - V[:, 1]       # the opening edge: low at the heel and sides, over the toes up front
    c = Cut(skin.V, skin.N, skin.F)
    CLIP[0], CLIP[1] = 0.024, 0.2
    c.cut(lambda V: V[:, 1] - 0.020); c.cut(vamp)
    up = c.keep(lambda V: V[:, 1] - 0.020).keep(vamp)
    parts = [to_part(up, th, pink)]
    parts += piping(up, th, deep, lambda m: m[1] > 0.04, r=0.0058, lift=0.0)
    sole = mk_sole(0.020, 0.011)
    parts.append(sole.build([(0, 0.008, suede), (0.008, 0.020, pink)], ledge_colour=pink, ledge_in=0.03))
    parts.append(panel_part(lambda V: V[:, 2] - 0.115, th, hexc("ffc6de"), 0.003, ramp=0.006))
    # criss-cross ribbons (from the opening round the ankle) and a bow at the vamp
    h = hit_over(0.108)          # (the vamp's bow stands where the skin does not cover it)
    if h is not None:
        p, n = h
        parts += bow(p + n * th(p[None])[0], n, deep, hexc("ff5fa2"), size=1.7, lat=(1, 0, 0))
    return parts

# ------------------------------------------------------------------ 8. frog boots
@shoe("frogBoots")
def frog():
    green, dg, lime, belly = hexc("66d45a"), hexc("2f8f3a"), hexc("d9f27a"), hexc("e8f8a8")
    th = lambda V: 0.012 * np.ones(len(V))
    up = upper_cut(0.026, 0.18)
    parts = [to_part(up, th, green)]
    parts += piping(up, th, dg, lambda m: m[1] > 0.1, r=0.0085, lift=0.002)
    sole = mk_sole(0.034, 0.015)
    parts.append(sole.build([(0, 0.012, dg), (0.012, 0.034, lime)], ledge_colour=lime))
    parts.append(panel_part(lambda V: V[:, 2] - 0.135, th, belly, 0.004, ramp=0.008))                      # pale chin / belly at the front
    # wide smile across the toes (corners up)
    r = front_path(lambda d: 0.052 + 0.03 * (d / 58.0) ** 2, 58, 15, thick=th, lift=0.0)
    if len(r[0]) > 4:
        P, N = r; parts.append(make_ribbon(P, N, 0.0055, 0.004, hexc("1d5c2a")))
    for sx in (-1, 1):                                                                                      # nostril dots
        h = hit_over(0.14, sx * 0.012)
        if h is not None:
            p, n = h; parts.append(dome(p + n * (th(p[None])[0] - 0.001), n, 0.0045, 0.003, hexc("1d5c2a"), sides=6, rings=1))
    # eyes bulging on top of the toes
    for sx in (-1, 1):
        h = hit_over(0.118, sx * 0.05)
        if h is None: continue
        p, n = h
        base = p + n * th(p[None])[0]
        parts.append(uvsphere(base + n * 0.006, [0.026, 0.022, 0.026], green, 10, 7))
        eye = base + n * 0.019
        parts.append(uvsphere(eye + np.array([0, 0, 0.002]), [0.0215, 0.0215, 0.0215], hexc("ffffff"), 10, 7))
        parts.append(uvsphere(eye + np.array([sx * -0.002, 0.003, 0.0165]), [0.0105, 0.0105, 0.0105], hexc("1d1d24"), 8, 6))
        parts.append(uvsphere(eye + np.array([sx * 0.0005, 0.011, 0.0225]), [0.0038] * 3, hexc("ffffff"), 6, 4))
    for (z, y, s) in ((-0.05, 0.10, 1), (-0.05, 0.10, -1), (-0.09, 0.08, 1), (-0.09, 0.08, -1), (0.0, 0.07, 1), (0.0, 0.07, -1)):
        h = skin.smooth_hit(np.array([0, y, z]), np.array([s, 0, 0]))
        if h is None: continue
        p, n = h
        parts.append(dome(p + n * (th(p[None])[0] - 0.001), n, 0.011, 0.004, dg, sides=8, rings=1))
    return parts

# ------------------------------------------------------------------ 9. light-up sneakers
@shoe("sneakerLightup")
def lightup():
    navy, white, grey = hexc("262a4a"), hexc("f4f6ff"), hexc("8e96b8")
    glow = hexc("48eaff")
    th = lambda V: 0.011 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)
    parts = [to_part(up, th, navy)]
    parts += piping(up, th, white, lambda m: m[1] > 0.1, r=0.0085, lift=0.001)
    sole = mk_sole(0.040, 0.018)
    parts.append(sole.build([(0, 0.010, grey), (0.010, 0.020, white), (0.020, 0.028, glow, 1), (0.028, 0.040, white)], ledge_colour=white, ledge_in=0.04))
    parts.append(panel_part(lambda V: V[:, 2] - 0.09, th, white, 0.005, ramp=0.007))
    parts.append(panel_part(lambda V: V[:, 2] - 0.155, th, glow, 0.007, ramp=0.004, flag=1))      # glowing toe tip
    parts += laces((0.0, 0.030, 0.060), th, hexc("c8d0ff"), eyelet=glow)
    for s in (-1, 1):                                                                                  # glowing side bolts
        parts += side_stripes((s,), [(-0.06, 0.04), (-0.02, 0.085), (0.0, 0.06), (0.04, 0.105)], th, glow, half=0.0085, height=0.0035)
    for p in parts[-2:]:
        p.flag = np.full(len(p.V), 1)
    return parts


# ------------------------------------------------------------------ 10. comfy clogs (clothing pack 2 pilot)
def _sub2(skin):
    """One more midpoint subdivision of the skin's fine mesh (V1) so the vent holes have vertices to stand on."""
    V, N = list(skin.V1), list(skin.N1); edge = {}
    def mid(a, b):
        k = (min(a, b), max(a, b))
        if k not in edge:
            V.append((V[a] + V[b]) / 2); n = N[a] + N[b]; N.append(n / np.linalg.norm(n)); edge[k] = len(V) - 1
        return edge[k]
    F = []
    for a, b, c in skin.F1:
        ab, bc, ca = mid(a, b), mid(b, c), mid(c, a)
        F += [(a, ab, ca), (ab, b, bc), (ca, bc, c), (ab, bc, ca)]
    return np.array(V), np.array(N), np.array(F)

def _emboss(c, n, outline, h, colour):
    """A raised charm lying on a surface at c (normal n): `outline` = 2D points (CCW) in the surface plane, a raised centre."""
    n = np.asarray(n) / np.linalg.norm(n)
    a = np.cross(n, [1.0, 0, 0])
    if np.linalg.norm(a) < 0.1: a = np.cross(n, [0, 0, 1.0])
    a = a / np.linalg.norm(a); b = np.cross(n, a)
    m = len(outline)
    base = [c + a * x + b * y - n * 0.003 for x, y in outline]
    top = [c + a * x * 0.86 + b * y * 0.86 + n * h * 0.95 for x, y in outline]
    V = np.array(base + top + [c + n * h]); F = []
    for i in range(m):
        j = (i + 1) % m
        F += [(i, j, m + j), (i, m + j, m + i), (m + i, m + j, 2 * m)]
    p = Part(V, F, colour, weld=True)
    fn = np.cross(V[p.F[:, 1]] - V[p.F[:, 0]], V[p.F[:, 2]] - V[p.F[:, 0]])
    if (fn * (V[p.F].mean(1) - c)).sum() < 0: p.F = p.F[:, ::-1].copy()
    return p

def _star_pts(R, r):
    return [((R if i % 2 == 0 else r) * math.cos(math.pi / 2 + math.pi * i / 5), (R if i % 2 == 0 else r) * math.sin(math.pi / 2 + math.pi * i / 5)) for i in range(10)]

def _heart_pts(R, n=24):
    out = []
    for i in range(n):
        t = 2 * math.pi * i / n
        out.append((R * 16 * math.sin(t) ** 3 / 17.0, R * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) / 17.0))
    return out

def _circle_pts(c, n, R, k=16):
    n = np.asarray(n) / np.linalg.norm(n)
    a = np.cross(n, [1.0, 0, 0])
    if np.linalg.norm(a) < 0.1: a = np.cross(n, [0, 0, 1.0])
    a = a / np.linalg.norm(a); b = np.cross(n, a)
    return np.array([c + (a * math.cos(2 * math.pi * i / k) + b * math.sin(2 * math.pi * i / k)) * R for i in range(k)])

@shoe("clogsComfy")
def comfy_clogs():
    lime, lime_d, lime_dd, hole, pale, star, heart = hexc("86e24f"), hexc("5cbb33"), hexc("3f8f22"), hexc("17420f"), hexc("e9ffd2"), hexc("ffd93b"), hexc("ff6fa8")
    Y0, Y1 = 0.026, 0.150
    def th(V):
        z = V[:, 2]; y = V[:, 1]
        puff = 0.014 * np.clip((z - 0.03) / 0.10, 0, 1) * np.clip((0.15 - y) / 0.08, 0, 1)        # a puffy, chunky toe box
        taper = 0.008 * np.clip((y - 0.11) / 0.04, 0, 1)          # (the opening hugs the ankle: the upper's stand-off falls from 26 mm to 18 mm over the last 4 cm below the rim)
        return 0.026 + puff - taper
    # the soft moulded upper: a smooth ring grid cast onto the foot
    NR, NC = 26, 56          # (a finer grid: the vent rings and charms stand on the real mesh, not on the smooth skin the facets cut under)
    ys = np.linspace(Y0, Y1, NR)
    G = np.zeros((NR, NC, 3)); ok = np.ones((NR, NC), bool)
    for j_, yy in enumerate(ys):
        for i_ in range(NC):
            t = 2 * math.pi * i_ / NC
            h = skin.smooth_hit(np.array([0, yy, 0.02]), np.array([math.sin(t), 0, math.cos(t)]))
            if h is None: ok[j_, i_] = False; continue
            pt, nn = h
            G[j_, i_] = pt + nn * th(pt[None])[0]
    F = []
    for j_ in range(NR - 1):
        for i_ in range(NC):
            i2 = (i_ + 1) % NC
            if not (ok[j_, i_] and ok[j_, i2] and ok[j_ + 1, i_] and ok[j_ + 1, i2]): continue
            a, b, c2, d = j_ * NC + i_, j_ * NC + i2, (j_ + 1) * NC + i2, (j_ + 1) * NC + i_
            F += [(a, b, c2), (a, c2, d)]
    upper = K.Part(G.reshape(-1, 3), np.array(F), lime, name="upper")
    fn = np.cross(upper.V[upper.F[:, 1]] - upper.V[upper.F[:, 0]], upper.V[upper.F[:, 2]] - upper.V[upper.F[:, 0]])
    if (fn * (upper.V[upper.F].mean(1) - np.array([0, 0.1, 0.02]))).sum() < 0: upper.F = upper.F[:, ::-1].copy()
    CLIP[0], CLIP[1] = Y0 + 0.004, Y1
    parts = [upper]
    CLIP[0] = max(CLIP[0], 0.034 + 0.003)
    sole = Sole(skin, top=0.034, flare=0.012, n=36, dome=0.0)          # a flat chunky slab (no dome under the bottom: a lifted foot shows a flat sole, not a spike)
    tread = hexc("cdeea6")
    parts.append(sole.build([(0, 0.012, tread), (0.012, 0.034, lime_d)], ledge_colour=lime_d, ledge_in=0.03))
    # a rolled rim round the opening
    cc = Cut(skin.V1, skin.N1, skin.F1); cc.cut(lambda V: V[:, 1] - Y0); cc.cut(lambda V: Y1 - V[:, 1])
    cc = cc.keep(lambda V: V[:, 1] - Y0).keep(lambda V: Y1 - V[:, 1])
    parts += piping(cc, th, lime_d, lambda mid_: mid_[1] > Y1 - 0.01, r=0.0095, lift=0.0)
    # round vent holes in tidy rows: a smooth raised ring round a dark disc set into the surface
    # (the opening's front edge + its rolled rim stand at z 0.101..0.120: no hole or charm may reach under it, or the skin / rim cuts it to an arc; so the two holes of the row at z 0.112 are gone and the star moved up the toe)
    HOLES = [(-0.040, 0.160), (0.040, 0.160), (-0.072, 0.140), (0.072, 0.140), (-0.072, 0.084), (0.0, 0.084), (0.072, 0.084)]
    def on_top(x, z):
        """The point and outward face normal of the UPPER's own mesh straight under (x, z): rings and charms are laid on what is drawn, so they never sink into a facet or hover over it."""
        V_, F_ = upper.V, upper.F
        a = V_[F_[:, 0]]; e1 = V_[F_[:, 1]] - a; e2 = V_[F_[:, 2]] - a
        d = np.array([0, -1.0, 0]); o = np.array([x, 0.5, z])
        h = np.cross(d, e2); det = (e1 * h).sum(1)
        ok_ = np.abs(det) > 1e-12
        f = np.where(ok_, 1.0 / np.where(ok_, det, 1.0), 0.0)
        sv = o - a; u = f * (sv * h).sum(1); q = np.cross(sv, e1); w = f * (q * d).sum(1); t = f * (e2 * q).sum(1)
        hit = ok_ & (u >= 0) & (w >= 0) & (u + w <= 1) & (t > 0)
        if not hit.any(): return None
        k = np.where(hit)[0][np.argmin(t[hit])]
        pt = o + d * t[k]
        nn = np.cross(e1[k], e2[k]); nn = nn / np.linalg.norm(nn)
        if nn[1] < 0: nn = -nn
        hh = skin.smooth_hit(np.array([x, 0.5, z]), np.array([0, -1, 0.0]))          # (the same cut-off as before: only where the foot's own top is below 0.128)
        return None if hh is None or hh[0][1] > 0.128 else (pt, nn)
    def fit(x, z, rad):
        """The point under (x, z) with the normal of the plane fitted over a disc of radius `rad` (a ring or charm lies flat on the toe box, not tilted by one facet)."""
        c = on_top(x, z)
        if c is None: return None
        e, w_, n_, s_ = on_top(x + rad, z), on_top(x - rad, z), on_top(x, z + rad), on_top(x, z - rad)
        if None in (e, w_, n_, s_): return c
        nn = np.cross(n_[0] - s_[0], e[0] - w_[0]); nn = nn / np.linalg.norm(nn)
        if nn[1] < 0: nn = -nn
        return c[0], nn
    for (x, z) in HOLES:
        r_ = fit(x, z, 0.0165)
        if r_ is None: continue
        pt, nn = r_
        parts.append(tube(_circle_pts(pt + nn * 0.0018, nn, 0.0165), 0.0048, lime_dd, sides=6, closed=True, caps=False))
        parts.append(dome(pt - nn * 0.0006, nn, 0.0160, 0.0012, hole, sides=16, rings=1))
    # heel strap: a band that wraps round behind the heel, with a round rivet button each side
    def thk(V): return 0.027 * np.ones(len(V))
    r = back_path(0.098, 104, 21, thick=thk, lift=0.0)
    if len(r[0]) > 4:
        P, N = r
        parts.append(make_ribbon(P, N, 0.0155, 0.009, lime_dd))
        for k in (0, len(P) - 1):
            parts.append(dome(P[k] + N[k] * 0.006, N[k], 0.0175, 0.011, pale, sides=12, rings=2))
    # two crisp clip-on charms on top of the toe, between the holes
    for (x, z, kind) in ((0.0, 0.136, "star"), (0.0, 0.178, "heart")):
        r_ = fit(x, z, 0.016)
        if r_ is None: continue
        pt, nn = r_
        parts.append(_emboss(pt + nn * 0.002, nn, _star_pts(0.019, 0.0088) if kind == "star" else _heart_pts(0.021), 0.0115, star if kind == "star" else heart))
    return parts

@shoe("bootsFuzzy")
def fuzzy_boots():
    """Cosy UGG-style fuzzy boots (DMV-batch D, 2026-12-02): a smooth blush suede shaft hugging the foot up to just under the body, a big cream fleece cuff of overlapping round fur lumps,
    and a clean flat, slightly darker sole slab (no dome, so no blue skin shows under or beside it)."""
    suede, fleece, fleece_d, sole_a, sole_b = hexc("f2bec8"), hexc("ffffff"), hexc("fbf1e6"), hexc("d98f9d"), hexc("e6a9b5")
    Y0, Y1 = 0.026, 0.150
    def th(V):
        z = V[:, 2]; y = V[:, 1]
        puff = 0.012 * np.clip((z - 0.02) / 0.10, 0, 1) * np.clip((0.15 - y) / 0.08, 0, 1)        # a puffy toe box
        return 0.030 + puff + 0.002 * np.clip((y - 0.10) / 0.07, 0, 1)                            # smooth: no ripple
    NR, NC = 18, 38
    ys = np.linspace(Y0, Y1, NR)
    G = np.zeros((NR, NC, 3)); ok = np.ones((NR, NC), bool)
    for j_, yy in enumerate(ys):
        for i_ in range(NC):
            t = 2 * math.pi * i_ / NC
            h = skin.smooth_hit(np.array([0, yy, 0.02]), np.array([math.sin(t), 0, math.cos(t)]))
            if h is None: ok[j_, i_] = False; continue
            pt, nn = h
            G[j_, i_] = pt + nn * th(pt[None])[0]
    F = []
    for j_ in range(NR - 1):
        for i_ in range(NC):
            i2 = (i_ + 1) % NC
            if not (ok[j_, i_] and ok[j_, i2] and ok[j_ + 1, i_] and ok[j_ + 1, i2]): continue
            a, b, c2, d = j_ * NC + i_, j_ * NC + i2, (j_ + 1) * NC + i2, (j_ + 1) * NC + i_
            F += [(a, b, c2), (a, c2, d)]
    upper = K.Part(G.reshape(-1, 3), np.array(F), suede, name="upper")
    fn = np.cross(upper.V[upper.F[:, 1]] - upper.V[upper.F[:, 0]], upper.V[upper.F[:, 2]] - upper.V[upper.F[:, 0]])
    if (fn * (upper.V[upper.F].mean(1) - np.array([0, 0.1, 0.02]))).sum() < 0: upper.F = upper.F[:, ::-1].copy()
    CLIP[0], CLIP[1] = Y0 + 0.004, Y1
    parts = [upper]
    CLIP[0] = max(CLIP[0], 0.034 + 0.003)
    sole = mk_sole(0.034, 0.016)          # the standard chunky domed sole (ShoeFitTests: centred, level, covers the foot's belly)
    parts.append(sole.build([(0, 0.014, sole_a), (0.014, 0.034, sole_b)], ledge_colour=sole_b, ledge_in=0.03))
    # the fleece cuff: a fat ring and two rows of overlapping round fur lumps round the top of the shaft
    CUFF_DZ = 0.016          # the cuff sits a touch forward so the whole boot is centred on the foot
    def ring_pts(y, n):
        o = outline_at(skin, y, n, (0.0, 0.0))
        P2, _ = offset2d(o[:, :2], 0.0)
        pts = np.array([(x, y, z + CUFF_DZ) for x, z in P2]); c = pts.mean(0)
        out = normalize((pts - c) * np.array([1, 0, 1]))
        return pts, out
    ty = Y1 - 0.010          # (the cuff sits just down the shaft: the top of the foot is under the body)
    NP = 56
    pts, out = ring_pts(ty, NP)
    base_off = float(th(pts[:1])[0]) + 0.004
    ang = 2 * math.pi * np.arange(NP) / NP
    rad1 = 0.019 + 0.0035 * np.sin(7 * ang) + 0.0025 * np.sin(11 * ang + 1.0)          # a fat soft roll with big round lumps of fur
    parts.append(tube(pts + out * (base_off + 0.004) + np.array([0, 0.004, 0]), rad1, fleece, sides=10, closed=True, caps=False))
    pts2, out2 = ring_pts(ty - 0.026, NP)
    rad2 = 0.017 + 0.0035 * np.sin(9 * ang + 2.0) + 0.0025 * np.sin(13 * ang)
    parts.append(tube(pts2 + out2 * (base_off + 0.010), rad2, fleece_d, sides=8, closed=True, caps=False))
    pts3, out3 = ring_pts(ty + 0.014, NP)
    rad3 = 0.014 + 0.003 * np.sin(8 * ang + 0.7)
    parts.append(tube(pts3 + out3 * (base_off - 0.004), rad3, fleece, sides=8, closed=True, caps=False))
    return parts

# ------------------------------------------------------------------ 13. city kicks (Capital pack)
def side_star(cz, cy, R, r, sgn, th, colour):
    """A small raised five-point star lying ON the side wall x = sgn: its outline and an inner ring are cast onto the skin along x (so it follows the wall exactly), 0.8 mm up at the edge to 2.6 mm at the middle."""
    def on(z, y, lift):
        h = skin.smooth_hit(np.array([0.0, y, z]), np.array([sgn, 0.0, 0.0]))
        return None if h is None else h[0] + h[1] * (th(h[0][None])[0] + lift)
    out = []
    for k in range(10):
        a = math.radians(90 + 36 * k); rr = R if k % 2 == 0 else r
        out.append((cz + rr * math.cos(a), cy + rr * math.sin(a)))
    V = []
    for z, y in out: V.append(on(z, y, 0.0008))
    for z, y in out: V.append(on(cz + (z - cz) * 0.55, cy + (y - cy) * 0.55, 0.0021))
    V.append(on(cz, cy, 0.0026))
    if any(v is None for v in V): return None
    F = []
    for k in range(10):
        k2 = (k + 1) % 10
        F += [(k, k2, 10 + k2), (k, 10 + k2, 10 + k), (10 + k, 10 + k2, 20)]
    part = Part(np.array(V), F, colour)
    return orient_out(part, np.array([sgn, 0, 0.0]), np.array(V).mean(0))

def lean_panel(field, thick, colour, height, ramp):
    """panel_part with ONE ramp iso-line instead of three (a lean panel for the triangle budget)."""
    base = Cut(skin.V, skin.N, skin.F)
    base.cut(lambda V: V[:, 1] - CLIP[0]); base.cut(lambda V: CLIP[1] - V[:, 1])
    base = base.keep(lambda V: V[:, 1] - CLIP[0]).keep(lambda V: CLIP[1] - V[:, 1])
    c = K.panel(skin, field, [ramp], base=base)
    return to_part(c, thick, colour, raise_fn=lambda V0: height * K.smooth(0, ramp, field(V0)))

@shoe("sneakerCity")
def city_kicks():
    """Low-top street sneakers drawn for how a Jelmiko wears them (the belly hides everything on top of the shoe): a smooth white upper with a low padded collar and nothing standing above it,
    the same sole footprint and bottom as sneakerMint (white wall, one thin red line, no wider flange), two red bars across the toe cap, three small red stars on each side wall
    (clipped onto the skin like the beanie's stars) and a red heel panel. The pack's red is #d8243a."""
    white, red = hexc("ffffff"), hexc("d8243a")
    th = lambda V: 0.011 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)                                      # the upper starts under the sole top (0.026) so no slit shows when lying down
    parts = [to_part(up, th, white)]
    parts += piping(up, th, white, lambda m: m[1] > 0.1, r=0.0090, lift=0.001)          # low padded collar (same height as the cut, nothing above it)
    sole = mk_sole(SOLE_TOP, 0.016)                                   # exactly sneakerMint's sole: top, flare, footprint, lowest point
    parts.append(sole.build([(0, 0.016, white), (0.016, 0.021, red), (0.021, SOLE_TOP, white)], ledge_colour=white))
    parts.append(lean_panel(lambda V: np.minimum(np.minimum(np.abs(V[:, 0]) - 0.040, V[:, 2] + 0.125), np.minimum(-0.030 + 0.20 * (V[:, 1] - 0.06) - V[:, 2], 0.150 - V[:, 1])), th, red, 0.0055, 0.004))   # red heel panels (the front edge stays behind the stars)
    for z0 in (0.103, 0.1315):                                                                                                                                # two red bars across the toe cap, side to side: each 1.2 cm wide, gap 1.6 cm
        r = over_path(z0, -72, 72, 25, thick=th, lift=0.0014)
        if r is not None: parts.append(make_ribbon(r[0], r[1], 0.0060, 0.0030, red))
    for sgn in (-1, 1):                                                                                                                                      # three small stars in a row on each side wall, between the heel panel and the toe bars
        for cz in (0.002, 0.040, 0.078):
            st = side_star(cz, 0.076, 0.0205, 0.0086, sgn, th, red)
            if st is not None: parts.append(st)
    return parts

# ------------------------------------------------------------------ 11. gold stage sneakers (Showtime pack)
def _gold_shade(part, lo, mid, hi, deep=None, k=1.0):
    """Three clear tones through vertex colours: pale champagne on the upward-facing top of the toe and on the collar, warm gold on the panels,
    deep bronze low on the shell and in a band under the collar. (lo = bronze, mid = gold, hi = champagne; deep / k kept for the old call shape.)"""
    N = K.vnormals(part.V, part.F); V = part.V
    y = V[:, 1]
    sm = lambda a, b, x: np.clip((x - a) / (b - a), 0.0, 1.0) ** 2 * (3 - 2 * np.clip((x - a) / (b - a), 0.0, 1.0))
    streak = 0.5 + 0.5 * np.sin(V[:, 2] * 40.0 + y * 18.0)
    hi_w = np.clip(sm(0.42, 0.80, N[:, 1]) * 0.95 + sm(0.136, 0.152, y) * 0.9 + 0.10 * streak * sm(0.2, 0.6, N[:, 1]), 0.0, 1.0)
    bz_w = np.clip(sm(0.050, 0.030, y) * 0.8 + np.exp(-((y - 0.123) / 0.007) ** 2) * 0.75, 0.0, 1.0)
    C = mid + (hi - mid) * hi_w[:, None]
    C = C + (lo - C) * bz_w[:, None]
    part.C = C
    return part

@shoe("sneakerGold")
def gold_stage():
    gl_lo, gl_mid, gl_hi, gl_deep = hexc("8a5210"), hexc("ffb81a"), hexc("fff0b4"), hexc("6a3d0a")
    seam, white, pale = hexc("6a3d0a"), hexc("fffdf6"), hexc("fff2bd")
    th = lambda V: 0.011 * np.ones(len(V))
    up = upper_cut(0.026, 0.170)                                      # 0.158 left a 12-vertex band of the foot (ring 9, y 16.4 to 17.0 cm) bare above the rim: the same top as City kicks and Sweetheart
    upper = to_part(up, th, gl_mid)
    parts = [_gold_shade(upper, gl_lo, gl_mid, gl_hi, gl_deep)]
    # a rolled, polished collar in light gold
    parts += piping(up, th, hexc("ffeaa6"), lambda m: m[1] > 0.11, r=0.0092, lift=0.0015)
    sole = mk_sole(0.040, 0.018)
    parts.append(sole.build([(0, 0.010, hexc("ddd9cc")), (0.010, 0.026, white), (0.026, 0.031, hexc("efe9d8")), (0.031, 0.040, white)], ledge_colour=white, ledge_in=0.04))
    # lighter highlight panels: the toe cap, the vamp / tongue strip under the laces, and a darker heel counter
    toe = panel_part(lambda V: V[:, 2] - 0.100, th, gl_mid, 0.005, ramp=0.007)
    parts.append(_gold_shade(toe, gl_lo, gl_mid, gl_hi))
    tongue = panel_part(lambda V: np.minimum(0.030 - np.abs(V[:, 0]), np.minimum(V[:, 2] + 0.070, 0.085 - V[:, 2])), th, gl_mid, 0.0055, ramp=0.006)
    parts.append(_gold_shade(tongue, gl_lo, gl_mid, gl_hi))
    heel = panel_part(lambda V: -0.088 - V[:, 2], th, gl_lo, 0.0045, ramp=0.006)
    parts.append(_gold_shade(heel, gl_lo, gl_mid, gl_hi))
    # dark seams along the panel edges
    def runs(P, N, ymax=0.148):
        out, cur = [], []
        for q, nn in zip(P, N):
            if q[1] <= ymax: cur.append((q, nn))
            else:
                if len(cur) > 3: out.append(cur)
                cur = []
        if len(cur) > 3: out.append(cur)
        return [(np.array([a for a, _ in c]), np.array([b for _, b in c])) for c in out]
    for zz, deg in ((0.100, 95), (-0.088, 95)):
        r = over_path(zz, -deg, deg, 19, thick=th, lift=0.0012, yfrac=0.5)
        if r is not None:
            for P_, N_ in runs(r[0], r[1]): parts.append(make_ribbon(P_, N_, 0.0030, 0.0030, seam))
    for sgn in (-1, 1):
        P, N = side_path(sgn, [(-0.075, 0.050), (-0.045, 0.062), (-0.010, 0.056), (0.035, 0.050), (0.085, 0.052)], lift=0.0010, thick=th)
        if len(P) > 2: parts.append(make_ribbon(P, N, 0.0030, 0.0030, seam))
    # laces: chunky white ribbons with pale eyelets and a bow
    zs = (-0.045, -0.018, 0.009, 0.036, 0.063)
    parts += laces(zs, th, white, eyelet=pale, half=0.0088, height=0.0062, lift=0.0050, yfrac=0.55, deg=60)
    r = over_path(0.063, -60, 60, 11, thick=th, lift=0.0050, yfrac=0.55)
    if r is not None:
        P, N = r; m = len(P) // 2
        parts += bow(P[m] + N[m] * 0.004, N[m], white, white, size=0.95, lat=(1, 0, 0))
    # a raised white five-point star on the outer side (+x), ringed by a gold edge
    parts.append(panel_part(star_field(-0.020, 0.086, 0.046, 0.020, 1), th, hexc("a86400"), 0.0050, ramp=0.003, fine=True))
    parts.append(panel_part(star_field(-0.020, 0.086, 0.038, 0.0160, 1), th, white, 0.0090, ramp=0.003, fine=True))
    return parts

# ------------------------------------------------------------------ 12. sweetheart sneakers (Heart Pack, 2026-12-06)
def _heart_puff(c, n, up, R, h, col_lo, col_hi):
    """A puffy raised heart standing on a surface at c (normal n), upright along `up`: rounded rings from the edge up to a domed centre, shaded lighter on top."""
    n = np.asarray(n) / np.linalg.norm(n)
    b = np.asarray(up, float); b = b - n * (b @ n); b /= np.linalg.norm(b)
    a = np.cross(b, n)                  # (a, b, n) right-handed; a points toward the viewer's right when n points at them
    base = _heart_pts(R, 30)
    rings = [(1.00, -0.003), (0.985, 0.30), (0.88, 0.70), (0.58, 0.97), (0.24, 1.04)]
    V, C = [], []; m = len(base)
    for sc, hh in rings:
        for (x, y) in base:
            V.append(c + a * x * sc + b * y * sc + n * (h * hh if hh > 0 else hh))
            C.append(np.asarray(col_lo) * (1 - max(0.0, hh)) + np.asarray(col_hi) * max(0.0, hh))
    V.append(c + n * h * 1.06); C.append(col_hi)
    F = []
    for k in range(len(rings) - 1):
        for i in range(m):
            j = (i + 1) % m
            p0, p1, q0, q1 = k * m + i, k * m + j, (k + 1) * m + i, (k + 1) * m + j
            F += [(p0, p1, q1), (p0, q1, q0)]
    last = (len(rings) - 1) * m
    for i in range(m): F.append((last + i, last + (i + 1) % m, len(V) - 1))
    p = Part(np.array(V), F, np.array(C), weld=True)
    fn = np.cross(p.V[p.F[:, 1]] - p.V[p.F[:, 0]], p.V[p.F[:, 2]] - p.V[p.F[:, 0]])
    if (fn * (p.V[p.F].mean(1) - c)).sum() < 0: p.F = p.F[:, ::-1].copy()
    return p

@shoe("sneakerHeart")
def sweetheart():
    white, pink, pink_d, red, red_d, red_hi, gum = hexc("ffffff"), hexc("ffb3cf"), hexc("ff8fb8"), hexc("e8203e"), hexc("c8162f"), hexc("ff7088"), hexc("fff8f2")
    th = lambda V: 0.010 * np.ones(len(V))
    up = upper_cut(0.026, 0.17)
    parts = [to_part(up, th, white)]
    parts += piping(up, th, white, lambda m: m[1] > 0.1, r=0.0085, lift=0.001)                   # a plump collar roll
    sole = mk_sole(SOLE_TOP, 0.019)                                                              # a thick cupsole (flare 19 mm, the mint is 16)
    parts.append(sole.build([(0, 0.012, gum), (0.012, 0.020, white), (0.020, 0.0235, pink_d), (0.0235, SOLE_TOP, white)], ledge_colour=white))
    parts.append(panel_part(lambda V: np.minimum(V[:, 2] - 0.098, 0.118 - V[:, 1]), th, pink, 0.0055, ramp=0.006))                            # the toe bumper: a rubber cap along the bottom of the toe
    parts.append(panel_part(lambda V: np.minimum(-0.080 - V[:, 2], V[:, 1] - 0.070), th, pink, 0.0055, ramp=0.006))                         # the heel tab
    for xx in (0.0,):                                                                            # one red heart on the front-top of the toe cap, tip pointing forward-down (laces / bow / tongue are gone: the belly covers the top of the shoe)
        for zz in (0.140,):
            hh = skin.smooth_hit(np.array([xx, 0.5, zz]), np.array([0, -1, 0.0]))
            pt, nn = hh
            parts.append(_heart_puff(pt + nn * (th(pt[None])[0] + 0.0005), nn, (0, 0, -1), 0.025, 0.0095, red, red_hi))
    for sgn in (1, -1):                                                                          # the raised red heart on the side wall (the outer side of whichever foot wears it; both sides carry it)
        hh = skin.smooth_hit(np.array([0, 0.088, -0.004]), np.array([sgn, 0, 0]))
        if hh is None: continue
        pt, nn = hh
        parts.append(_heart_puff(pt + nn * (th(pt[None])[0] + 0.0005), nn, (0, 1, 0), 0.036, 0.0115, red_d, red_hi))
    return parts

# ------------------------------------------------------------------ build + preview
def build(name):
    parts = PARTS[name]()
    if "--counts" in argv: print(name, [len(p.V) for p in parts])
    V, F, C, fl, N = K.finish(parts, name, OUT)
    print(name, len(V), "verts", len(F), "tris")
    return V, F, C, fl, N

def preview(results):
    import bpy
    from mathutils import Vector
    scene = bpy.context.scene
    for o in list(bpy.data.objects): bpy.data.objects.remove(o)
    scene.render.engine = "BLENDER_WORKBENCH"
    sh = scene.display.shading
    sh.light = "STUDIO"; sh.color_type = "VERTEX"; sh.show_shadows = False; sh.show_cavity = False
    scene.view_settings.view_transform = "Standard"
    RES = int(argv[argv.index("--res") + 1]) if "--res" in argv else 640
    scene.render.resolution_x = RES; scene.render.resolution_y = RES
    scene.world = bpy.data.worlds.new("w"); scene.world.color = (0.9, 0.85, 0.8)
    for name, (V, F, C, fl, N) in results.items():
        for o in list(bpy.data.objects): bpy.data.objects.remove(o)
        def addmesh(V, F, C, nm, norms=None):
            me = bpy.data.meshes.new(nm)
            me.from_pydata([tuple(v) for v in V], [], [tuple(f) for f in F])
            me.update()
            ca = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
            for i, c in enumerate(C): ca.data[i].color = (c[0], c[1], c[2], 1)
            for p in me.polygons: p.use_smooth = True
            if norms is not None: me.normals_split_custom_set_from_vertices([tuple(n) for n in norms])
            ob = bpy.data.objects.new(nm, me); ob.rotation_euler = (math.pi / 2, 0, 0); scene.collection.objects.link(ob); return ob
        addmesh(V, F, C, name, N)
        bean = np.array(BEAN["pos"]); bt = np.array(BEAN["tris"]).reshape(-1, 3)
        addmesh(bean, bt, np.tile(K.srgb(0.55, 0.72, 0.97), (len(bean), 1)), "bean", np.array(BEAN["nrm"]))
        cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); scene.collection.objects.link(cam); scene.camera = cam
        views = {"q": (0.55, 0.9, 0.35), "side": (1.0, 0.0, 0.25), "front": (0.3, 1.0, 0.65)}
        conv = lambda v: Vector((v[0], -v[2], v[1]))
        tgt = conv((0, 0.07, 0.02))
        for vn, (dx, dz, el) in views.items():
            d = conv(Vector((dx, el, dz)).normalized())
            cam.location = tgt + d * 1.1
            cam.rotation_euler = (tgt - cam.location).to_track_quat("-Z", "Y").to_euler()
            cam.data.type = "ORTHO"; cam.data.ortho_scale = 0.55
            scene.render.filepath = "%s/%s_%s.png" % (PREVIEW, name, vn)
            bpy.ops.render.render(write_still=True)

res = {}
for n in PARTS:
    if ONLY and n not in ONLY: continue
    res[n] = build(n)
if PREVIEW:
    os.makedirs(PREVIEW, exist_ok=True)
    preview(res)
