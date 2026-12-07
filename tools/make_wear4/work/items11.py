"""Batch 6 face pieces (2026-12-06, packs3-shades-r1): the three new Shades Pack pairs.
browline_shades (bold dark brow bar over thin gold rims, smoky green-grey lenses), oval_slim (small narrow 90s ovals, thin silver wire),
rimless_sunset (rimless bevelled lenses tinted orange to pink, gold bridge and arms). Same helpers as the batch-B face pieces in items10."""
from kit5 import *
import items5 as I5
from items5 import lens_part, circle_poly
from items10 import _check_mouth, _glint

# ---------- 1. BROWLINE SHADES
BL_DARK = hx('#17171C'); BL_DARK_HI = hx('#3A3C48'); BL_GOLD = hx('#E2B04A'); BL_GOLD_HI = hx('#FFE08A'); BL_GOLD_LO = hx('#A97A22')
def browline_shades(**k):
    reset(); stand = 0.058
    fr = eye_frames(stand, y_off=-0.008)
    cy = fr[0][1][1]
    # bold upper bar (6 cm tall at the outer top) tapering to a thin lower gold rim
    pts = [(-0.098, -0.086), (0.116, -0.082), (0.130, 0.060), (-0.104, 0.078)]
    def outl(s): return mirror_poly(smooth_poly(pts, 0.026, arc=3), s)
    def wfn(px, py):
        t = min(1.0, max(0.0, (py - (-0.010)) / 0.060))            # 0 on the lower rim, 1 on the brow bar
        return 0.011 + 0.029 * t * t * (3 - 2 * t)
    def fcol(p, n):
        t = min(1.0, max(0.0, (p[1] - (cy + 0.018)) / 0.020))
        gold = mix(BL_GOLD_LO, mix(BL_GOLD, BL_GOLD_HI, 0.5), 0.55 + 0.4 * max(0.0, n[1]))
        dark = mix(deep(BL_DARK, 0.0), BL_DARK_HI, 0.30 * max(0.0, n[1]) + 0.25 * max(0.0, n[2]))
        return mix(gold, dark, t)
    def lcol(p, n):
        t = min(1.0, max(0.0, (p[1] - (cy - 0.060)) / 0.12))
        return mix(hx('#3F5A50'), hx('#6C8077'), 0.55 * (1 - t) + 0.2 * max(0.0, n[1]))
    for s in (-1, 1):
        _, c, x, y, n = [f for f in fr if f[0] == s][0]
        pl = outl(s)
        ring_loop('frame%+d' % s, c, x, y, n, pl, wfn, 0.0115, fcol, n=28, e=2.2, sides=6)
        inner = [(px * 0.92 + s * 0.004, py * 0.94 - 0.002) for px, py in pl]
        lens_part('lens%+d' % s, c, x, y, n, inner, lcol, thick=0.012, z0=-0.008)
        _glint('shine%+d' % s, c, x, y, n, s, [(0.020, 0.016), (0.064, 0.022), (0.046, -0.004), (0.014, -0.010)], col=hx('#C9E2D6'), z=0.006, mixw=0.45)
        rv = c + x * (s * 0.122) + y * 0.050 + n * 0.004
        bead('rivet%+d' % s, rv, (0.0085, 0.0085, 0.0085), BL_GOLD, segs=6)
    I5.bridge_arc('bridge', stand + 0.002, 0.844, 0.116, 0.0105, fcol, arch=0.020, flat=0.9)
    I5.bridge_arc('brow', stand + 0.006, 0.877, 0.124, 0.0165, fcol, arch=0.010, flat=0.9)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.858, fcol, hv=0.019, ht=0.010, off=0.019, dx=0.126)
    _check_mouth('browline')
    return dict(anchor='face', slot='face', tags=['cool', 'sporty'], price=60, title='Browline shades', batch=6,
                desc='Classic browline sunglasses: a bold dark upper brow bar over thin gold lower rims, smoky grey-green lenses with a pale glint, small gold hinge rivets and dark temples that run back along the sides of the head. Lens bottoms clear of the mouth.')

# ---------- 2. SLIM OVAL SHADES
OV_SILVER = hx('#B4BDCB'); OV_SILVER_HI = hx('#E6ECF5'); OV_SILVER_LO = hx('#737D8F')
def oval_slim(**k):
    reset(); stand = 0.058
    fr = eye_frames(stand, y_off=-0.008)
    fcol = lambda p, n: mix(OV_SILVER_LO, mix(OV_SILVER, OV_SILVER_HI, 0.5), 0.45 + 0.5 * max(0.0, n[1]) * 0.8 + 0.2 * max(0.0, n[2]))
    SX, SY = 0.108, 0.082
    for s, c, x, y, n in fr:
        ring_loop('frame%+d' % s, c, x, y, n, mirror_poly(circle_poly(SX, 28, 1.0, SY / SX), s), lambda px, py: 0.0205, 0.0115, fcol, n=28, e=2.0, sides=6)
        lens_part('lens%+d' % s, c, x, y, n, circle_poly(SX - 0.006, 24, 1.0, (SY - 0.006) / (SX - 0.006)), lambda p, nn: mix(hx('#0B0C10'), hx('#2C3140'), 0.6 * max(0.0, nn[1])), thick=0.012, z0=-0.008)
        _glint('shine%+d' % s, c, x, y, n, s, [(-0.058, 0.024), (-0.016, 0.040), (-0.030, 0.016), (-0.054, 0.004)], col=hx('#B8C6E8'), z=0.006, mixw=0.45)
        bead('hinge%+d' % s, c + x * (s * (SX + 0.004)) + y * 0.014 + n * 0.002, (0.0085, 0.0085, 0.0085), OV_SILVER, segs=6)
    I5.bridge_arc('bridge', stand + 0.003, 0.822, 0.138, 0.0100, fcol, arch=0.016, flat=0.9)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.836, fcol, hv=0.0145, ht=0.0085, off=0.018, dx=0.102)
    _check_mouth('oval_slim')
    return dict(anchor='face', slot='face', tags=['cool', 'cute'], price=50, title='Slim oval shades', batch=6,
                desc='Small narrow 90s oval sunglasses: a thin silver wire frame, near-black lenses with a pale glint, a slim silver bridge and thin temple arms that run back along the head. Lens bottoms clear of the mouth.')

# ---------- 3. SUNSET RIMLESS SHADES
SR_GOLD = hx('#E5B24E'); SR_GOLD_HI = hx('#FFE295'); SR_GOLD_LO = hx('#A97A22')
def rimless_sunset(**k):
    reset(); stand = 0.058
    fr = eye_frames(stand, y_off=-0.003)
    cy = fr[0][1][1]
    gcol = lambda p, n: mix(SR_GOLD_LO, mix(SR_GOLD, SR_GOLD_HI, 0.5), 0.5 + 0.45 * max(0.0, n[1]))
    pts = [(-0.100, -0.086), (0.118, -0.088), (0.126, 0.080), (-0.102, 0.086)]
    def grad(p, lift):
        t = min(1.0, max(0.0, (p[1] - (cy - 0.070)) / 0.140))       # 0 at the lens bottom, 1 at the top
        a = mix(hx('#FF4F9E'), hx('#FF7A5A'), min(1.0, t * 1.6))
        a = mix(a, hx('#FFB547'), max(0.0, t - 0.55) / 0.45)
        return mix(a, hx('#FFFFFF'), lift)
    for s in (-1, 1):
        _, c, x, y, n = [f for f in fr if f[0] == s][0]
        pl = mirror_poly(smooth_poly(pts, 0.036, arc=3), s)
        # a rimless lens with a visible edge: a full-size back slab and a smaller, lighter front slab (the bevel step)
        lens_part('lens%+d' % s, c, x, y, n, pl, lambda p, nn: grad(p, 0.0), thick=0.014, z0=-0.010)
        cxm = sum(q[0] for q in pl) / len(pl); cym = sum(q[1] for q in pl) / len(pl)
        inner = [(cxm + (q[0] - cxm) * 0.90, cym + (q[1] - cym) * 0.88) for q in pl]
        lens_part('bevel%+d' % s, c, x, y, n, inner, lambda p, nn: grad(p, 0.10), thick=0.006, z0=0.0035)
        _glint('shine%+d' % s, c, x, y, n, s, [(-0.060, 0.030), (-0.020, 0.046), (-0.034, 0.020), (-0.056, 0.008)], col=hx('#FFF3D8'), z=0.0105, mixw=0.55)
        # gold mounting blocks where the bridge and the arm clamp the lens edge
        bead('mountA%+d' % s, c + x * (s * -0.098) + y * 0.040 + n * -0.003, (0.0095, 0.0095, 0.0095), SR_GOLD, segs=6)
        bead('mountB%+d' % s, c + x * (s * 0.120) + y * 0.044 + n * -0.003, (0.0095, 0.0095, 0.0095), SR_GOLD, segs=6)
    I5.bridge_arc('bridge', stand - 0.004, 0.851, 0.1155, 0.0095, gcol, arch=0.016, flat=0.9)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.863, gcol, hv=0.0135, ht=0.0085, off=0.018, dx=0.114)
    _check_mouth('rimless_sunset')
    return dict(anchor='face', slot='face', tags=['cool', 'sweet'], price=60, title='Sunset rimless shades', batch=6,
                desc='Rimless sunglasses: thick bevelled one-piece lenses tinted orange at the top to pink at the bottom with a soft glint, a slim gold bridge, gold mounting blocks and slim gold temple arms that run back along the head. Lens bottoms clear of the mouth.')

NEW = ('browline_shades', 'oval_slim', 'rimless_sunset')
REG = [
    ('browline_shades', browline_shades, dict(), I5.FA),
    ('oval_slim', oval_slim, dict(), I5.FA),
    ('rimless_sunset', rimless_sunset, dict(), I5.FA),
]
