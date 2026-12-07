"""Premium Dapper Pack additions (2026-12-06): two bow ties, a grey fedora, a silk top hat and a gold dress watch.
  bowtie_satin  (neck) black satin butterfly bow tie, puffy pleated loops + a proud wrapped knot, NO band part
  bowtie_dots   (neck) burgundy polka-dot "diamond" bow tie, slim pointed loops, NO band part
  fedora_grey   (head) charcoal felt fedora: pinched crown with a centre dent, snapped brim, black grosgrain band with a small flat bow
  tophat_silk   (head) tall glossy black top hat: flared crown, curled brim, midnight-blue satin band
  watch_dress   (hands, wrist) slim round gold dress watch on a stitched brown leather strap (arm-local frame, mirrored by the carry like watch_sport)
Same pipeline as items10: kit5 / wl helpers, vertex colours only, bow ties built as ONE pillowed surface per loop lying on the belly (body_pt)."""
from kit5 import *
import items_other as IO
from items_other import axes, B_, NECK_ANCHOR
from items2_head import torus, eloop, hdir, basis_to
import items2_other as I2O
from items_head import TOP
from items10 import _shade, _check_mouth, _ell

def _sm(a, b, x):
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)

def _clip_report(tag):
    """Self-cull: the lowest body-SDF over every vertex (> 0 = clear of the skin) and the part list."""
    allp = np.array([q for p in PARTS for q in p['P']])
    sd = B.sdf_pts(allp)
    print("CULL", tag, "min body sdf", round(float(sd.min()), 4), "tris", tri_count(), "parts", len(PARTS))

# ============================ BOW TIES =========================================
YC = 0.47                                    # bow centre height (the existing bow ties' NECK_Y)

def _wing_fn(sp, s):
    """S(u, v): u 0..1 from the knot to the tip, v -1..1 across the loop. A pillow: skin + 4 mm at the rim, rising to the loop height in the middle,
    pleat ripples fan out from the knot, the tip curls a little forward. Returns (point, body normal)."""
    def S(u, v):
        x = s * (sp['xk'] + sp['L'] * u)
        hh = sp['hh'](u)
        y = YC + v * hh + sp['yoff'](u)
        base, nb = body_pt(x, y, 0.0)
        pil = math.sqrt(max(0.0, 1 - v * v))
        rip = sp['A'] * _sm(0.04, 0.45, u) * math.cos(sp['npl'] * math.pi * v)
        off = 0.004 + (sp['H'](u) + rip) * sp['tip'](u) * pil + sp['curl'] * u * u * pil
        return base + nb * off, nb
    return S

def _surf_n(S, u, v, nb, e=0.01):
    du = S(min(1.0, u + e), v)[0] - S(max(0.0, u - e), v)[0]
    dv = S(u, min(0.999, v + e))[0] - S(u, max(-0.999, v - e))[0]
    n = np.cross(du, dv); n /= max(np.linalg.norm(n), 1e-9)
    return n if np.dot(n, nb) > 0 else -n

def _bow(sp, base_c, hi_c, dot_c=None, dots=()):
    reset()
    nu, nv = sp['nu'], sp['nv']
    vs = [math.sin(math.pi / 2 * (-1 + 2 * j / (nv - 1))) for j in range(nv)]       # rows crowd toward the rim: a round, thick-looking edge
    us = [i / (nu - 1) for i in range(nu)]
    for s in (-1, 1):
        S = _wing_fn(sp, s)
        def fn(i, j, S=S): return S(us[i], vs[j])[0]
        def gcol(i, j):
            u, v = us[i], vs[j]
            ridge = 0.5 + 0.5 * math.cos(sp['npl'] * math.pi * v)
            pil = math.sqrt(max(0.0, 1 - v * v))
            sheen = (ridge ** sp['rpow']) * (0.30 + 0.70 * _sm(0.08, 0.5, u)) * (0.35 + 0.65 * pil)
            c = mix(base_c, hi_c, sp['sheen'] * sheen)
            return mix(deep(c, 0.30), c, 0.55 + 0.45 * ridge) if sp['valley'] else c
        grid_surface('wing%+d' % s, fn, nu, nv, base_c, closed_u=False, hint=lambda p: full_n(p), gcol=gcol)
        for k, (u0, v0) in enumerate(dots):
            S = _wing_fn(sp, s)
            p0, nb0 = S(u0, v0)
            r = sp['dot_r']; hh = sp['hh'](u0); nd, nr = 12, 3
            def dfn(i, j, S=S, u0=u0, v0=v0, r=r, hh=hh):
                rho = [0.0, 0.58, 1.0][j]; th = 2 * math.pi * i / nd
                uu = u0 + r * rho * math.cos(th) / sp['L']; vv = v0 + r * rho * math.sin(th) / hh
                p, nb = S(uu, vv); n = _surf_n(S, uu, vv, nb)
                return p + n * [0.0030, 0.0026, 0.0007][j]
            grid_surface('dot%+d_%d' % (s, k), dfn, nd, nr, dot_c, closed_u=True, hint=lambda p: full_n(p))
    # the knot: a barrel wrapped round the middle, standing 6.6 cm off the belly, two wrap grooves, flat on the skin underneath
    c0, n0 = body_pt(0.0, YC, 0.0); x_, y_, nn = axes(n0)
    ka, kt = sp['knot_a'], 9
    def kfn(i, j):
        a = 2 * math.pi * i / ka; t = math.sin(math.pi / 2 * (-1 + 2 * j / (kt - 1)))
        r = math.sqrt(max(0.0, 1 - t * t)) ** 0.75 * (1 - 0.13 * math.exp(-((abs(t) - 0.52) / 0.12) ** 2)) * (1 + 0.04 * math.cos(3 * a))
        up = max(0.0, math.sin(a))
        return c0 + x_ * (t * sp['knot_hx']) + y_ * (math.cos(a) * sp['knot_hy'] * r) + nn * (0.004 + sp['knot_h'] * r * up ** 0.85)
    def kcol(i, j):
        a = 2 * math.pi * i / ka; t = -1 + 2 * j / (kt - 1)
        top = max(0.0, math.sin(a))
        groove = math.exp(-((abs(t) - 0.52) / 0.12) ** 2)
        c = mix(deep(base_c, 0.05), hi_c, 0.50 * sp['sheen'] * top ** 3 * (1 - abs(t) ** 2))
        return mix(c, deep(base_c, 0.35), 0.55 * groove)
    grid_surface('knot', kfn, ka, kt, base_c, closed_u=True, hint=lambda p: full_n(p), gcol=kcol)
    _clip_report(sp['name'])
    # self-cull numbers asked for: top of the bow inside |x| < 0.15, half width, knot standing height
    allp = np.array([q for p in PARTS for q in p['P']])
    near = allp[np.abs(allp[:, 0]) < 0.15]
    kn = np.array([q for p in PARTS if p['name'] == 'knot' for q in p['P']])
    skin = np.array([B.front_surface(q[0], q[1])[2] for q in kn])
    print("CULL", sp['name'], "top y (|x|<0.15)", round(float(near[:, 1].max()), 3), "half width", round(float(np.abs(allp[:, 0]).max()), 3),
          "knot stands", round(float((kn[:, 2] - skin).max()), 3), "y range", round(float(allp[:, 1].min()), 3), round(float(allp[:, 1].max()), 3))
    _check_mouth(sp['name'])

def bowtie_satin(**k):
    base = hx('#090A0E'); hi = hx('#7584A8')
    def hh(u):
        r = max(0.0, (u - 0.90) / 0.10)
        return (0.028 + 0.050 * u ** 1.5) * (1 - r ** 3) ** (1 / 3)
    sp = dict(name='bowtie_satin', xk=0.022, L=0.172, nu=17, nv=11, hh=hh, yoff=lambda u: 0.0,
              H=lambda u: 0.014 + 0.030 * math.sin(math.pi * (0.15 + 0.75 * u)),
              tip=lambda u: (1 - max(0.0, (u - 0.90) / 0.10) ** 2) ** 0.5, A=0.0095, npl=3, curl=0.012, sheen=0.95, rpow=3, valley=True,
              knot_a=14, knot_hx=0.034, knot_hy=0.037, knot_h=0.062)
    _bow(sp, base, hi)
    return dict(anchor='neck', slot='neck', tags=['cool', 'sweet'], price=0, title='Black satin bow tie', batch=6,
                desc='Classic butterfly bow tie in deep black satin: two thick pillowed loops (3 pleat folds each, fanning out from the knot, lighter grey-blue sheen along the fold crests) '
                     'flaring to squared, rounded ends, and a proud wrapped knot standing ~6.5 cm off the belly. Bow ONLY, no band part. Centred at y 0.47, top below y 0.55, clear of the mouth keep-out.')

def bowtie_dots(**k):
    base = hx('#6B1630'); hi = hx('#B8506C'); cream = hx('#F3E8CE')
    def hh(u):                                   # the satin butterfly outline x 1.1 (widest at the outer edge, pinched at the knot), rounder corners
        r = max(0.0, (u - 0.80) / 0.20)
        return 1.10 * (0.028 + 0.050 * u ** 1.5) * (1 - r ** 2.4) ** (1 / 2.4)
    sp = dict(name='bowtie_dots', xk=0.022, L=0.189, nu=19, nv=11, hh=hh, yoff=lambda u: 0.0,
              H=lambda u: 0.016 + 0.036 * math.sin(math.pi * (0.15 + 0.75 * u)),
              tip=lambda u: (1 - max(0.0, (u - 0.82) / 0.18) ** 2) ** 0.5, A=0.0070, npl=2, curl=0.014, sheen=0.60, rpow=2, valley=True, dot_r=0.0100,
              knot_a=14, knot_hx=0.037, knot_hy=0.041, knot_h=0.068)
    _bow(sp, base, hi, cream, dots=((0.30, 0.0), (0.52, 0.50), (0.52, -0.50), (0.72, 0.0), (0.88, 0.44), (0.88, -0.44)))
    return dict(anchor='neck', slot='neck', tags=['cool', 'cute'], price=0, title='Polka-dot bow tie', batch=6,
                desc='Burgundy butterfly bow tie with raised cream polka dots (6 per loop, 3 mm domes lying on the folds): two plump pillowed loops (2 shallow pleats each), widest at the soft rounded outer corners, '
                     'about 10% larger than the satin one, and a wrapped barrel knot. Bow ONLY, no band part. Centred at y 0.47, clear of the mouth keep-out.')

# ============================ HATS =============================================
def _hem(yh):
    t = (yh - B.lift) / B.bodyH
    return float(B.halfWidth(t)) + 0.050, float(B.halfDepth(t)) + 0.050

def _radial(sx, sz, phi):
    n = np.array([math.cos(phi) / sx, 0.0, math.sin(phi) / sz]); return n / np.linalg.norm(n)

def _rows_k(table, f):
    return float(np.interp(f, [a for a, b in table], [b for a, b in table]))

# ---------- FEDORA
def fedora_grey(main=hx('#50535C'), band=hx('#1A1B20'), **k):
    reset(); segs = 36
    YH = 1.060; YT = 1.566; HGT = YT - YH
    sx, sz = _hem(YH)
    ktab = [(0.0, 1.0), (0.05, 1.0), (0.30, 0.965), (0.55, 0.915), (0.78, 0.86), (0.92, 0.79), (0.975, 0.70), (1.0, 0.55)]
    def pt(phi, f, kk=None):
        kk = _rows_k(ktab, min(f, 1.0)) if kk is None else kk
        pinch = 0.24 * (f ** 1.4) * (math.exp(-((phi - math.pi / 2 - 0.55) / 0.20) ** 2) + math.exp(-((phi - math.pi / 2 + 0.55) / 0.20) ** 2))
        x = sx * kk * (1 - pinch) * math.cos(phi); z = sz * kk * (1 - pinch) * math.sin(phi); y = YH + HGT * f
        w = _sm(0.72, 1.0, f)
        y -= 0.075 * w * math.exp(-(x / (0.20 * sx)) ** 2) * (0.8 + 0.2 * max(-1.0, min(1.0, z / sz)))       # the deep centre crease running front to back
        y += 0.030 * w * max(-1.0, min(1.0, z / sz))                                                       # front stands higher, the crown slopes down to the back
        return np.array([x, y, z])
    frows = [0.0, 0.06, 0.20, 0.42, 0.65, 0.85, 0.95]
    topk = [(1.0, 0.55), (1.0, 0.28), (1.0, 0.0)]
    nrow = len(frows) + len(topk)
    def fn(i, j):
        phi = 2 * math.pi * i / segs
        if j < len(frows): return pt(phi, frows[j])
        f, kk = topk[j - len(frows)]
        return pt(phi, f, kk)
    def col(p, n):
        return _shade(main, n, 0.18, 0.30, 0.8)
    grid_surface('crown', fn, segs, nrow, col, closed_u=True, hint=lambda p: p - np.array([0, YH + 0.1, 0]))
    # black grosgrain band: a raised ribbon (y 1.074..1.134 at the hem), fine ribs, rolled edges
    f0 = 0.030; f1 = f0 + 0.036 / HGT
    bfs = [f0, f0 + 0.004, 0.5 * (f0 + f1), f1 - 0.004, f1]; boff = [0.0010, 0.0075, 0.0090, 0.0075, 0.0010]
    def bfn(i, j):
        phi = 2 * math.pi * i / segs
        p = pt(phi, bfs[j]); return p + _radial(sx, sz, phi) * (boff[j] + 0.0)
    grid_surface('band', bfn, segs, len(bfs), lambda p, n: mix(deep(band, 0.0), hx('#454854'), 0.30 + 0.35 * max(0.0, n[1] * 0.5 + 0.5)), closed_u=True, hint=lambda p: p - np.array([0, YH + 0.1, 0]))
    # brim: medium, snapped down at the front, kicked up at the back, a little wave at the sides
    y0 = lambda phi: 1.070
    def lf(phi):
        s_ = math.sin(phi); cu = 0.040 * max(0.0, -s_) - 0.034 * max(0.0, s_) + 0.012 * abs(math.cos(phi)); out = 0.190
        return [eloop(y0(phi), phi, 0.030, 0.020), eloop(y0(phi), phi, out * 0.5, 0.006 + cu * 0.4), eloop(y0(phi), phi, out, -0.010 + cu), eloop(y0(phi), phi, out + 0.005, -0.022 + cu),
                eloop(y0(phi), phi, out * 0.5, -0.016 + cu * 0.4), eloop(y0(phi), phi, 0.030, -0.012)]
    torus('brim', segs, lf, lambda p, n: _shade(main, n, 0.16, 0.16), sharp=58)
    pts = []
    for i in range(segs + 1):
        phi = 2 * math.pi * i / segs; s_ = math.sin(phi); cu = 0.040 * max(0.0, -s_) - 0.034 * max(0.0, s_) + 0.012 * abs(math.cos(phi))
        pts.append(eloop(y0(phi), phi, 0.1935, -0.0155 + cu))
    tube_curve('edge', pts, 0.0058, 3, band, cap=False)
    # the small flat bow on the right side of the band
    ph0 = 0.95; fm = 0.5 * (f0 + f1)
    e = pt(ph0, fm) + _radial(sx, sz, ph0) * 0.0092
    nb = _radial(sx, sz, ph0); tg = np.array([-math.sin(ph0) * sx, 0.0, math.cos(ph0) * sz]); tg /= np.linalg.norm(tg); up = np.cross(nb, tg)
    if up[1] < 0: up = -up
    def xf_for(zoff):
        return lambda px, py, pz: tuple(e + tg * px + up * py + nb * (zoff + pz))
    SB = 1.5
    bowc = lambda p, n: mix(hx('#2B2D36'), hx('#6A6E80'), 0.55 * max(0.0, n[1] * 0.5 + n[0] * 0.2 + 0.5))
    for sgn in (-1, 1):
        loop = lib.poly_pts_rounded([(sgn * 0.003 * SB, 0.0), (sgn * 0.040 * SB, 0.019 * SB), (sgn * 0.043 * SB, 0.0), (sgn * 0.040 * SB, -0.019 * SB)], 0.007 * SB, arc=3)
        loop = loop if sgn > 0 else loop[::-1]
        slab_part('bowloop%+d' % sgn, loop, 0.0095, bowc, xf_for(0.0), cuts=0, sharp=40)
    for sgn in (-1, 1):
        tail = lib.poly_pts_rounded([(sgn * 0.002 * SB, -0.004 * SB), (sgn * 0.011 * SB, -0.004 * SB), (sgn * 0.024 * SB, -0.040 * SB), (sgn * 0.011 * SB, -0.038 * SB)], 0.003 * SB, arc=2)
        tail = tail if sgn > 0 else tail[::-1]
        slab_part('bowtail%+d' % sgn, tail, 0.0070, bowc, xf_for(-0.001), cuts=0, sharp=40)
    knot = lib.poly_pts_rounded([(-0.010 * SB, -0.013 * SB), (0.010 * SB, -0.013 * SB), (0.010 * SB, 0.013 * SB), (-0.010 * SB, 0.013 * SB)], 0.005 * SB, arc=3)
    slab_part('bowknot', knot, 0.0135, lambda p, n: mix(deep(band, 0.0), hx('#555866'), 0.4 * max(0.0, n[2] * 0.0 + 0.5)), xf_for(0.0), cuts=0, sharp=45)
    # small red feather tucked into the band at the bow, 7 cm long, angled back (toward the back of the hat) and a little up
    ang = math.radians(16); FL = 0.070
    back = -tg * math.cos(ang) + up * math.sin(ang)
    side = np.cross(nb, back); side /= np.linalg.norm(side)
    prof = [(t, 0.0135 * math.sin(math.pi * min(1.0, t / FL) ** 0.8) ** 0.9 + 0.0006) for t in np.linspace(0.0, FL, 8)]
    fpoly = [(t, w) for t, w in prof] + [(t, -w) for t, w in prof[::-1]]
    fpoly = lib.poly_pts_rounded(fpoly, 0.0015, arc=1)
    def fxf(px, py, pz):
        bend = 0.010 * (px / FL) ** 2
        return tuple(e + nb * (0.0125 + pz + bend) + back * (px - 0.012) + side * py)
    slab_part('feather', fpoly, 0.0035, lambda p, n: mix(hx('#A81F2B'), hx('#E04650'), 0.5 + 0.5 * max(-0.3, n[1] * 0.6 + n[2] * 0.4)), fxf, cuts=0, sharp=40)
    allp = np.array([q for p in PARTS for q in p['P']])
    fr = [q for q in allp if q[2] > 0.3]
    print("CULL fedora lowest front y", round(min(q[1] for q in fr), 3), "tris", tri_count())
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=0, title='Grey fedora', batch=6,
                desc='Charcoal-grey felt fedora: a taller tapered crown with a deep centre crease and two front pinches (an M from the front, sloping down to the back), a 3 cm black grosgrain band with a small flat bow on the '
                     'wearer left (+x) and a small red feather tucked in at the bow angled back, and a wide brim snapped down at the front and curled up at the back with a bound edge. Same hem / brim seating as the porkpie (hem y 1.060, brim y 1.070).')

# ---------- TOP HAT
def tophat_silk(main=hx('#16161C'), band=hx('#1B2A5E'), **k):
    reset(); segs = 26
    YH = 1.060; YT = 1.720; HGT = YT - YH
    sx, sz = _hem(YH)
    ktab = [(0.0, 1.0), (0.05, 1.0), (0.30, 0.972), (0.52, 0.968), (0.78, 0.992), (0.94, 1.030), (0.985, 1.045), (1.0, 1.02)]
    def pt(phi, f, kk=None, dy=0.0):
        kk = _rows_k(ktab, min(f, 1.0)) if kk is None else kk
        return np.array([sx * kk * math.cos(phi), YH + HGT * f + dy, sz * kk * math.sin(phi)])
    frows = [0.0, 0.05, 0.22, 0.48, 0.74, 0.90, 0.97, 0.99]
    topk = [(1.0, 0.85, -0.0040), (1.0, 0.45, -0.0050), (1.0, 0.0, -0.0050)]
    nrow = len(frows) + len(topk)
    def fn(i, j):
        phi = 2 * math.pi * i / segs
        if j < len(frows): return pt(phi, frows[j])
        f, kk, dy = topk[j - len(frows)]
        return pt(phi, f, kk * _rows_k(ktab, 1.0) if kk > 0 else 0.0, dy)
    ph_s = 1.05
    def col(p, n):
        phi = math.atan2(p[2] / sz, p[0] / sx)
        d = math.atan2(math.sin(phi - ph_s), math.cos(phi - ph_s))
        stripe = math.exp(-(d / 0.11) ** 2) * (1.0 if p[1] < YT - 0.005 else 0.0)
        c = mix(deep(main, 0.10), hx('#363C52'), 0.12 + 0.40 * max(0.0, n[1] * 0.7 + n[2] * 0.3))
        c = mix(c, hx('#8E98B4'), 0.55 * stripe)
        if p[1] > YT - 0.012: c = mix(c, hx('#5B6380'), 0.5 * max(0.0, n[1]))
        return c
    grid_surface('crown', fn, segs, nrow, col, closed_u=True, hint=lambda p: p - np.array([0, YH + 0.1, 0]))
    # midnight-blue satin band: tall (7 cm), raised, with a lighter sheen near its top edge and under the highlight stripe
    f0, f1 = 0.030, 0.185
    bfs = [f0, f0 + 0.010, 0.11, f1 - 0.010, f1]; boff = [0.0010, 0.0075, 0.0095, 0.0075, 0.0010]
    def bfn(i, j):
        phi = 2 * math.pi * i / segs
        return pt(phi, bfs[j]) + _radial(sx, sz, phi) * boff[j]
    def bcol(p, n):
        phi = math.atan2(p[2] / sz, p[0] / sx); d = math.atan2(math.sin(phi - ph_s), math.cos(phi - ph_s))
        t = (p[1] - (YH + HGT * f0)) / (HGT * (f1 - f0))
        c = mix(deep(band, 0.18), hx('#4A62B0'), 0.18 + 0.35 * max(0.0, n[1] * 0.5 + n[2] * 0.3 + 0.4 * (1 - abs(2 * t - 1)) * 0.0))
        return mix(c, hx('#9CB0E8'), 0.45 * math.exp(-(d / 0.14) ** 2) * (0.4 + 0.6 * t))
    grid_surface('band', bfn, segs, len(bfs), bcol, closed_u=True, hint=lambda p: p - np.array([0, YH + 0.1, 0]))
    # curled brim: short in front and back, rolled up at the sides
    y0 = lambda phi: 1.070
    def lf(phi):
        out = 0.108 + 0.014 * abs(math.cos(phi)); c = 0.046 * abs(math.cos(phi)) ** 1.5
        return [eloop(y0(phi), phi, 0.030, 0.020), eloop(y0(phi), phi, out * 0.5, 0.008 + c * 0.4), eloop(y0(phi), phi, out, -0.002 + c), eloop(y0(phi), phi, out + 0.006, -0.014 + c),
                eloop(y0(phi), phi, out * 0.5, -0.012 + c * 0.4), eloop(y0(phi), phi, 0.030, -0.010)]
    bcl = lambda p, n: mix(deep(main, 0.10), hx('#454B62'), 0.15 + 0.55 * max(0.0, n[1]))
    torus('brim', segs, lf, bcl, sharp=58)
    pts = []
    for i in range(segs + 1):
        phi = 2 * math.pi * i / segs; out = 0.108 + 0.014 * abs(math.cos(phi)); c = 0.046 * abs(math.cos(phi)) ** 1.5
        pts.append(eloop(y0(phi), phi, out + 0.0035, -0.007 + c))
    tube_curve('roll', pts, 0.0065, 3, lambda p, n: mix(deep(main, 0.05), hx('#4C536C'), 0.5 * max(0.0, n[1] * 0.6 + 0.4)), cap=False)
    print("CULL tophat tris", tri_count(), "crown top y", YT, "visible above head top", round(YT - TOP, 3))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=0, title='Silk top hat', batch=6,
                desc='Tall formal silk top hat: a slightly flared crown 66 cm above the hem (top y 1.72) with a rounded top edge and a soft highlight stripe, a tall midnight-blue satin band, '
                     'and a short brim curled up at the sides with a rolled edge. Footprint like the bowler (hem y 1.060, brim y 1.070, brim reach 0.108..0.122).')

# ============================ GOLD DRESS WATCH =================================
WATCH_TS = 0.76          # tangential pre-squash of the round case / dial (measured: skin radius about 0.135 at the station, case top 0.126 -> drawn radius about 0.167)
GD = hx('#E3B04B'); GD_HI = hx('#FFE29A'); GD_LO = hx('#A8741C'); LEATHER = hx('#6E4326'); LEATHER_HI = hx('#9A6338'); STITCH = hx('#E9D4A8'); DIAL = hx('#F3EAD3')
def watch_dress(**k):
    reset(); sq = 0.90; TH = math.radians(52); segs = 48
    TS = WATCH_TS                                                    # pre-squash along the strap: the carry keeps each vertex's angle but swaps its radius for the arm's (about 0.135 + wall), which stretches arcs ~1.3x
    # brown leather strap: inner radius 0.098 (the fit puts it 4 mm off the arm), wall 1.6 cm, width 4 cm (local y 0.040..0.080), cream stitch rows near both edges
    prof = [(0.098, 0.0415), (0.1085, 0.0400), (0.1140, 0.0460), (0.1145, 0.0600), (0.1140, 0.0740), (0.1085, 0.0800), (0.098, 0.0785)]
    stitch_rows = (2, 4)
    def lf(phi): return [np.array([r * math.cos(phi), y, r * math.sin(phi) * sq]) for r, y in prof]
    P = []
    for i in range(segs):
        P += [tuple(q) for q in lf(2 * math.pi * i / segs)]
    K = len(prof)
    cols = []
    for i in range(segs):
        for j in range(K):
            if j in stitch_rows: cols.append(mix(LEATHER, STITCH, 0.80 if i % 2 == 0 else 0.62))
            else: cols.append(mix(deep(LEATHER, 0.22), LEATHER_HI, 0.30 + 0.25 * (1 - abs(j - 3) / 3.0)))
    ckey = {tuple(round(float(x), 5) for x in p): c for p, c in zip(P, cols)}
    torus('strap', segs, lf, lambda p, n: ckey.get(tuple(round(float(x), 5) for x in p), LEATHER), sharp=60)
    # frame at the case: n outward, t along the strap, up along the arm
    AX = np.array([0.0, 0.060, 0.0])                                  # the arm axis point at the strap's mid width
    nrm = np.array([math.cos(TH), 0.0, math.sin(TH) / sq]); nrm /= np.linalg.norm(nrm)
    tng = np.array([-math.sin(TH), 0.0, math.cos(TH) * sq]); tng /= np.linalg.norm(tng)
    upv = np.cross(tng, nrm)
    R = np.stack([tng, nrm, upv], 1)
    def lc(h): return AX + nrm * h                                    # the point h out from the arm axis along the case normal
    cv = lambda p, n: mix(GD_LO, mix(GD, GD_HI, 0.5 + 0.5 * n[1]), 0.55 + 0.35 * max(0.0, n[1]))
    # case: slim round body, bezel lip, recessed dial seat
    cprof = [(0.0, 0.1000), (0.0435, 0.1000), (0.0465, 0.1065), (0.0465, 0.1190), (0.0430, 0.1250), (0.0375, 0.1262), (0.0355, 0.1235), (0.0, 0.1235)]
    lathe_y('case', cprof, 20, cv, centre=tuple(AX), scale=(TS, 1.0), rotm=R.tolist(), sharp=60)
    dprof = [(0.0, 0.1240), (0.0350, 0.1240), (0.0350, 0.1250), (0.0320, 0.1258), (0.0, 0.1262)]
    lathe_y('dial', dprof, 20, lambda p, n: mix(deep(DIAL, 0.08), DIAL, 0.6 + 0.4 * max(0.0, n[1])), centre=tuple(AX), scale=(TS, 1.0), rotm=R.tolist(), sharp=60)
    zt = 0.1262
    def dxf(px, py, pz): return tuple(lc(0.0) + tng * (px * TS) + upv * py + nrm * (zt + pz))
    for h in range(12):
        a = 2 * math.pi * h / 12; major = (h % 3 == 0)
        L = 0.0075 if major else 0.0050; W = 0.0032 if major else 0.0022; r0 = 0.0305 - L / 2
        cx, cy = r0 * math.sin(a), r0 * math.cos(a)
        ux, uy = math.sin(a), math.cos(a); vx, vy = uy, -ux
        poly = [(cx + ux * L / 2 + vx * W / 2, cy + uy * L / 2 + vy * W / 2), (cx + ux * L / 2 - vx * W / 2, cy + uy * L / 2 - vy * W / 2),
                (cx - ux * L / 2 - vx * W / 2, cy - uy * L / 2 - vy * W / 2), (cx - ux * L / 2 + vx * W / 2, cy - uy * L / 2 + vy * W / 2)]
        slab_part('mark%d' % h, poly, 0.0015, lambda p, n: mix(GD, GD_HI, 0.5), dxf, cuts=0, sharp=40)
    def hand(name, ang, ln, wd, z0):
        ux, uy = math.sin(ang), math.cos(ang); vx, vy = uy, -ux
        pts = [(vx * wd / 2 - ux * 0.005, vy * wd / 2 - uy * 0.005), (ux * ln, uy * ln), (-vx * wd / 2 - ux * 0.005, -vy * wd / 2 - uy * 0.005)]
        pts = [(px, py) for px, py in pts]
        slab_part(name, lib.poly_pts_rounded(pts, 0.0012, arc=1), 0.0016, lambda p, n: mix(GD_LO, GD_HI, 0.55), lambda px, py, pz: dxf(px, py, pz + z0), cuts=0, sharp=40)
    hand('hourhand', math.radians(-58), 0.017, 0.0058, 0.0012)
    hand('minhand', math.radians(62), 0.027, 0.0042, 0.0030)
    bead('pin', lc(0.0) + nrm * (zt + 0.0050), (0.0050, 0.0040, 0.0050), GD_HI, rot=R, segs=6)
    # winding crown on the strap side of the case (toward the hand, -y of the arm axis... drawn on the +t end like a real watch: 3 o'clock)
    bead('crown', lc(0.0) + tng * (0.0490 * TS) + nrm * 0.1130, (0.0065 * TS, 0.0080, 0.0065), GD, rot=R, segs=6)
    # lugs where the strap runs into the case
    for s in (-1, 1):
        bead('lug%+d' % s, lc(0.0) + tng * (s * 0.0470 * TS) + nrm * 0.1100, (0.0105 * TS, 0.0120, 0.0085), GD, rot=R, segs=6)
    # small gold buckle on the far side of the wrist: a rounded frame, a centre bar and a tongue
    def W(px, py, pz, ang0): ang = ang0 + px / 0.118; rad = 0.100 + pz; return np.array([rad * math.cos(ang), 0.060 + py, rad * math.sin(ang) * sq])
    A0 = TH + math.radians(128)
    fr = [(-0.012, -0.0235), (0.012, -0.0235), (0.012, 0.0235), (-0.012, 0.0235), (-0.012, -0.0235)]
    frs = []
    for (a_, b_) in zip(fr[:-1], fr[1:]):
        for tt in (0.0, 0.5): frs.append((a_[0] + (b_[0] - a_[0]) * tt, a_[1] + (b_[1] - a_[1]) * tt))
    frs.append(fr[0])
    tube_curve('buckle', [W(px, py, 0.0185, A0) for px, py in frs], 0.0030, 4, cv, cap=False)
    tube_curve('tongue', [W(-0.012, 0.0, 0.0185, A0), W(0.004, 0.0, 0.0185, A0)], 0.0022, 4, cv, cap=True)
    allp = np.array([q for p in PARTS for q in p['P']])
    print("CULL watch_dress tris", tri_count(), "radial max", round(float(np.max(np.hypot(allp[:, 0], allp[:, 2] / sq))), 3))
    return dict(anchor='wrist', slot='hands', tags=['cool', 'sweet'], price=0, title='Gold dress watch', batch=6,
                desc='Slim round gold dress watch: a thin gold case with a bezel lip, a cream dial with 12 gold hour marks and two gold hands, a winding crown and two lugs, on a brown leather strap '
                     '(inner radius 0.098, wall 1.6 cm, width 4 cm) with cream stitch rows along both edges and a small gold buckle on the far side of the wrist. Case at 52 degrees round like the sport watch. '
                     'Authored for the +x arm in the arm-local frame; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)

REG = [
    ('bowtie_satin', bowtie_satin, dict(), NECK_ANCHOR),
    ('bowtie_dots', bowtie_dots, dict(), NECK_ANCHOR),
    ('fedora_grey', fedora_grey, dict(), (0.0, TOP, 0.0)),
    ('tophat_silk', tophat_silk, dict(), (0.0, TOP, 0.0)),
    ('watch_dress', watch_dress, dict(), tuple(float(v) for v in B_)),
]
