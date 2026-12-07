"""Showtime Pack (2026-12-06), head + face pieces. Built like items10: kit5 / wl helpers, vertex colours only, bevelled.
  tiara_star      (head)  polished gold band gripping the head and running back along both sides, one big five-point star at the front with two smaller stars each side, gems set in the stars
  shades_starstud (face)  bold glossy black flat-top shades, a small raised gold star stud at each outer corner, dark lenses with a gold glint, temple arms back along the head
(The gold stage sneakers live in tools/shoes/model_shoes.py as `sneakerGold`.)"""
from kit5 import *
import items5 as I5
from items5 import circle_poly
from items10 import _check_mouth, _glint, _shade
from items_head import TOP
from items2_head import basis_to

TG = hx('#E3A422'); TG_HI = hx('#FFE27A'); TG_LO = hx('#A8670F')

def _gcol(p, n):
    return mix(TG_LO, mix(TG, TG_HI, 0.5 + 0.5 * n[1]), 0.50 + 0.45 * max(0.0, n[1] * 0.6 + n[2] * 0.4))

# ============================ STAR TIARA ======================================
def _star_on_head(name, phi0, yc, R, col, off=0.020, thick=0.016, tilt=0.0, ar=1.0, gem_col=None, gem_r=0.0, inner=True, cuts=0):
    """A five-point star standing on the head surface (wrapped round it), centred at azimuth phi0 / height yc."""
    ra = 0.5 * (float(B.halfWidth((yc - B.lift) / B.bodyH)) + float(B.halfDepth((yc - B.lift) / B.bodyH)))
    sp = []
    for i in range(10):
        a_ = math.pi / 2 + tilt + math.pi * i / 5; rr = R if i % 2 == 0 else R * 0.46; sp.append((rr * math.cos(a_), rr * math.sin(a_)))
    poly = lib.poly_pts_rounded(sp, R * 0.09, arc=2)
    def mk(scale, z0, th, cc, nm, cuts=0):
        pl = [(x * scale, y * scale) for x, y in poly]
        def xf(px, py, pz):
            ph = phi0 - px / ra
            y = yc + py * 0.92
            e = B.egg_point(y, ph); n = egg_n(e)
            q = e + n * (off + z0 + pz)
            return (q[0], q[1], q[2])
        part = slab_part(nm, pl, th, cc, xf, cuts=cuts, sharp=38)
        part['AO'] = [1.30] * len(part['P'])
    mk(1.0, 0.0, thick, _gcol, name, cuts=cuts)
    if inner:
        mk(0.62, thick - 0.002, 0.009, lambda p, n: mix(TG, TG_HI, 0.55 + 0.45 * max(0.0, n[1] * 0.5 + 0.5)), name + 'i')
    if gem_col is not None:
        e = B.egg_point(yc, phi0); n = egg_n(e)
        c = e + n * (off + thick + (0.0095 if inner else 0.0) + gem_r * 0.35)
        gem(name + 'g', c, gem_r, gem_col, rot=basis_to(n).tolist(), sides=6)

def tiara_star(**k):
    reset(); segs = 40
    PHI0 = 2.05                                        # how far the band runs back from the front, each way (rad); open behind (Pip's spikes stay free)
    yb = lambda ph: 1.040 + 0.066 * max(0.0, math.sin(ph)) ** 1.2 - 0.012 * max(0.0, -math.sin(ph))
    OFF = 0.018
    pts = []
    for i in range(segs + 1):
        ph = math.pi / 2 + 2 * math.pi * i / segs                    # one closed circlet all the way round (first point = last point)
        e = B.egg_point(yb(ph), ph); pts.append(e + egg_n(e) * OFF)
    sweep('band', pts, lambda p: (0.0, 1.0, 0.0), 0.0190, 0.0105, _gcol, e=3.2, sides=6, cap=False, radfn=lambda t: 0.50 + 0.50 * (0.5 + 0.5 * math.cos(2 * math.pi * t)) ** 0.8)
    ROSE = hx('#FF4F8C'); ICE = hx('#BFEFFF')
    # (phi offset from the front, radius, tilt, gem)
    stars = [(0.0, 0.130, 0.0, ROSE, 0.021), (0.54, 0.092, 0.18, ICE, 0.015), (-0.54, 0.092, -0.18, ICE, 0.015), (0.98, 0.067, 0.30, ICE, 0.0115), (-0.98, 0.067, -0.30, ICE, 0.0115)]
    for j, (d, R, tl, gc, gr) in enumerate(stars):
        ph = math.pi / 2 + d
        yc = yb(ph) + R * 0.50
        _star_on_head('star%d' % j, ph, yc, R, _gcol, off=OFF - 0.004, thick=0.021 if R > 0.1 else (0.018 if R > 0.08 else 0.015), tilt=0.0, gem_col=gc, gem_r=gr, cuts=1 if R > 0.1 else 0, inner=(R > 0.1))
    sh = autofit(0.003, 0.002, (0, 1, 0))
    return dict(anchor='head_top', slot='head', tags=['sparkly', 'cool'], price=0, title='Star tiara', batch=6, fit_shift=round(sh, 4),
                desc='Polished gold tiara: a flat band that grips the upper forehead and runs back along both sides of the head (one closed circlet, slimmer round the back), rising at the front to one large five-point star with two smaller stars each side, small rose and ice-blue gems set in the stars. Stars wrap the curve of the head and lean back with it; nothing floats. Band y about 1.09 at the front down to 1.02 at the sides, above the brows; star tips reach about y 1.30.')

# ============================ STAR-STUD SHADES ================================
SH_BLK = hx('#0E0F14'); SH_BLK_HI = hx('#3A3E4D')
def ss_outline(s):
    """Flat-top lens outline for the +x eye (nose at -x): a straight top edge, squarish corners, a rounder bottom."""
    pts = [(-0.090, 0.070), (0.126, 0.070), (0.136, 0.058), (0.133, -0.010), (0.100, -0.058), (0.040, -0.070), (-0.040, -0.066), (-0.084, -0.040), (-0.094, 0.020)]
    pts = [(x * 1.22, y * 1.22) for x, y in pts]
    return mirror_poly(smooth_poly(pts, 0.019, arc=3), s)

def _temple(name, frames, s, y, col, dx=0.163, end_deg=12.0, hv=0.024, ht=0.0085):
    """Temple arm: starts inside the outer rim edge, runs back level with the brow bar hugging the head (the gap to the skin shrinks to a few mm) and ENDS ON the skin."""
    _, c, x, yy, n = [f for f in frames if f[0] == s][0]
    t = (y - B.lift) / B.bodyH
    a, d = float(B.halfWidth(t)), float(B.halfDepth(t))
    c2 = c + x * (s * dx)
    ph0 = math.atan2(c2[2] / d, c2[0] / a)
    ph0 = min(ph0, math.radians(78)) if s > 0 else max(ph0, math.radians(102))
    end = math.radians(end_deg) if s > 0 else math.radians(180 - end_deg)
    pts = [c2 + x * (-s * 0.020)]
    K = 10
    for k in range(K):
        u = k / (K - 1)
        ph = ph0 + (end - ph0) * u
        p = B.egg_point(y, ph)
        pts.append(p + egg_n(p) * (0.0125 * (1.0 - u) ** 3.2 + 0.0030))
    sweep(name, pts, lambda p: (0.0, 1.0, 0.0), hv, ht, col, e=3.0, sides=6, cap=True, radfn=lambda t_: 1.0 - 0.50 * t_)

def shades_starstud(**k):
    reset(); stand = 0.050
    fr = eye_frames(stand, y_off=0.004)
    fcol = lambda p, n: mix(SH_BLK, SH_BLK_HI, 0.30 * max(0.0, n[1]) + 0.55 * max(0.0, n[2] * 0.6 + n[1] * 0.4) ** 3)
    for s, c, x, y, n in fr:
        pl = ss_outline(s)
        ring_loop('frame%+d' % s, c, x, y, n, pl, lambda px, py: 0.036, 0.024, fcol, n=22, e=2.2, sides=6)
        lens_pl = [(px * 0.88, py * 0.88) for px, py in pl]
        def lcol(p, nn, c=c):
            t = min(1.0, max(0.0, (p[1] - (c[1] - 0.07)) / 0.14))
            return mix(hx('#05060A'), hx('#2B2F44'), 0.15 + 0.5 * t)
        I5.lens_part('lens%+d' % s, c, x, y, n, lens_pl, lcol, thick=0.013, z0=-0.008)
        _glint('shine%+d' % s, c, x, y, n, s, [(0.026, 0.050), (0.050, 0.054), (0.018, -0.006), (0.000, -0.008)], col=hx('#E8B84A'), z=0.0035, mixw=0.10)
        _glint('shinb%+d' % s, c, x, y, n, s, [(0.066, 0.046), (0.078, 0.048), (0.052, 0.004), (0.042, 0.004)], col=hx('#E8B84A'), z=0.0035, mixw=0.10)
        # a small raised gold star stud at the outer top corner of the frame front
        cx = s * 0.150; cy = 0.066
        poly = lib.poly_pts_rounded([((0.048 if i % 2 == 0 else 0.0216) * math.cos(math.pi / 2 + math.pi * i / 5), (0.048 if i % 2 == 0 else 0.0216) * math.sin(math.pi / 2 + math.pi * i / 5)) for i in range(10)], 0.006, arc=1)
        slab_part('stud%+d' % s, poly, 0.012, lambda p, nn: mix(TG_LO, mix(TG, TG_HI, 0.5), 0.55 + 0.45 * max(0.0, nn[1] * 0.4 + 0.6)),
                  lambda px, py, pz, c=c, x=x, y=y, n=n: tuple(c + x * (cx + px) + y * (cy + py) + n * (pz + 0.0215)), cuts=0, sharp=38)
    I5.bridge_arc('brow', stand + 0.006, 0.894, 0.318, 0.0200, fcol, arch=0.0, flat=0.9)
    for s in (-1, 1):
        _temple('temple%+d' % s, fr, s, 0.894, fcol)
    _check_mouth('starstud')
    return dict(anchor='face', slot='face', tags=['cool', 'sparkly'], price=0, title='Star-stud shades', batch=6,
                desc='Bold glossy black sunglasses with flat-top lenses, thick rounded frames, one thick straight brow bar across the top of both lenses and the bridge, a big raised gold star stud at each outer top corner, lenses about 22% larger than first drafted, near-black lenses with two thin gold glints and wide temple arms that run back along the sides of the head. Lens bottoms clear of the mouth.')

REG = [
    ('tiara_star', tiara_star, dict(), (0.0, TOP, 0.0)),
    ('shades_starstud', shades_starstud, dict(), I5.FA),
]
