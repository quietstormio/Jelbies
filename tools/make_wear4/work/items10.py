"""Clothing pack 2, PILOT (2026-12-02): a piece that proves the pipeline and the fit on every head / body feature before the other twelve are made.
  star_bangle    (hands, wrist) a chunky gold bangle with three little star charms (arm-local frame, mirrored for the other arm, like the wristbands)
Built like the batch-4 pieces: kit5 / wl helpers, vertex colours only, bevelled (rounded profiles), all pieces under 1.5k triangles."""
from kit5 import *
import items_other as IO
from items_other import axes, B_, GLOVE_FRAME
from items2_head import torus, eloop, hdir
import items2_other as I2O

GOLD2 = hx('#E8AE2E'); GOLD_HI = hx('#FFD25E'); GOLD_LO = hx('#B97A18')
NAVY2 = hx('#1E2C5E'); WHITE2 = hx('#F8F4EA'); RED2 = hx('#D8403F')

# ============================ STAR BANGLE =====================================
BANGLE_GOLD = hx('#F2B52A'); BANGLE_HI = hx('#FFE070'); BANGLE_LO = hx('#C98A1C')
def star_bangle(**k):
    reset(); segs = 32; sq = 0.90
    # slim bangle: inner radius 0.098 (the carry's bandInner), wall 1.5 cm, width 5.5 cm (local y 0.0325..0.0875), rounded corners
    prof = [(0.098, 0.036), (0.103, 0.0325), (0.108, 0.0325), (0.113, 0.037), (0.113, 0.051), (0.113, 0.069), (0.113, 0.084), (0.108, 0.0875), (0.103, 0.0875), (0.098, 0.084)]
    def lf(phi): return [np.array([r * math.cos(phi), y, r * math.sin(phi) * sq]) for r, y in prof]
    def col(p, n):
        t = 0.5 + 0.5 * n[1]
        return mix(BANGLE_LO, BANGLE_GOLD, 0.5 + 0.5 * t)
    torus('band', segs, lf, col, sharp=60)
    # four BIG star charms (alternately tipped 32 degrees to face either end of the arm, so a band seen along the arm still shows stars), brighter gold and a little self-light like the halo
    for nm, th, R, tilt in (('star0', math.radians(4), 0.056, 0.55), ('star1', math.radians(58), 0.050, -0.55), ('star2', math.radians(112), 0.046, 0.55), ('star3', math.radians(-52), 0.046, -0.55)):
        poly = star_poly(R, R * 0.48, n=5, rad=0.007)
        cs, sn = math.cos(th), math.sin(th)
        t_ = np.array([-sn, 0, cs]); n0 = np.array([cs, 0, sn]); u0 = np.array([0, 1.0, 0]); thick = 0.022
        n_ = n0 * math.cos(tilt) + u0 * math.sin(tilt); u_ = -n0 * math.sin(tilt) + u0 * math.cos(tilt)
        def xf(px, py, pz, t_=t_, n_=n_, u_=u_, n0=n0):
            q = np.array([0, 0.060, 0]) + n0 * 0.118 + t_ * px + u_ * py + n_ * pz
            return (q[0], q[1], q[2] * sq)
        part = slab_part(nm, poly, thick, lambda p, n: mix(BANGLE_GOLD, BANGLE_HI, 0.55 + 0.45 * max(0.0, n[0] * 0.5 + 0.5)), xf, cuts=0, sharp=35)
        part['AO'] = [1.40] * len(part['P'])
    return dict(anchor='wrist', slot='hands', tags=['sparkly', 'cool'], price=45, title='Star bangle', batch=5,
                desc='Slim gold bangle (inner radius 0.098, wall 1.5 cm, width 5.5 cm, local y 0.0325..0.0875) with four big raised star charms (5.6 / 5.0 / 4.6 / 4.6 cm radius) at 4, 58, 112 and -52 degrees round from the outward side, alternately tipped 31 degrees toward either end, brighter gold with a little self-light (ao 1.4). Authored for the +x arm in arm-local frame at the drawn size; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)


# ============================ BAKER-BOY CAP ===================================
import items5 as I5
from items_head import shell, TOP
CAP_BLUE = hx('#464C5C'); CAP_BLUE_HI = hx('#7A8399'); CAP_CREAM = hx('#F4EAD3')
def cap_baker(main=CAP_BLUE, **k):
    reset(); segs = 56
    y0 = lambda phi: 1.0 + 0.070 * math.sin(phi)
    def seam(base, depth=0.013):
        # eight panels meeting at the button: a soft groove at every seam, the crown puffing between them
        def f(phi):
            d = (phi * 8 / (2 * math.pi) + 0.5) % 1.0 - 0.5
            return base - depth * math.exp(-(d / 0.07) ** 2)
        return f
    def over(base, extra):
        return lambda phi: seam(base)(phi) + extra * max(0.0, math.sin(phi)) ** 2
    rows = [('a', 0.010, 0.006), ('a', -0.003, 0.020), ('a', 0.014, 0.032), ('a', 0.048, over(0.046, 0.006))]
    for f, o, ex in ((0.0, 0.064, 0.014), (0.22, 0.082, 0.018), (0.48, 0.082, 0.016), (0.72, 0.068, 0.010), (0.90, 0.050, 0.004)):
        rows.append(('k', f, over(o, ex)))
    rows.append(('pole', 0, 0.034))
    def col(p, n):
        phi = math.atan2(p[2], p[0]); dy = p[1] - y0(phi)
        if dy < 0.034: return deep(main, 0.20)
        panel = int(math.floor(phi * 8 / (2 * math.pi) + 0.5)) % 8
        c = mix(main, CAP_BLUE_HI, 0.30 if panel % 2 else 0.0)
        return mix(deep(c, 0.12), tint(c, 0.16), 0.30 + 0.55 * max(0.0, n[1]))
    shell('crown', segs, y0, rows, col)
    # cream button on the top where the panels meet
    ico_part('button', (0, TOP + 0.052, 0), (0.044, 0.034, 0.044), CAP_CREAM, sub=2)
    # short stiff brim: a flat pillow tucked under the crown's front
    yb = 1.088; droop = 0.10; A = 0.285; D = 0.150; d0 = 0.070
    prof = [(0.0, 0.015), (0.45, 0.016), (0.85, 0.015), (1.0, 0.009), (1.0, -0.009), (0.85, -0.015), (0.45, -0.016), (0.0, -0.015)]
    ac = float(B.halfWidth((yb - B.lift) / B.bodyH)); cc = float(B.halfDepth((yb - B.lift) / B.bodyH))
    def vp(i, j):
        s_, h = prof[j]; t = 2 * math.pi * i / 20
        x = A * s_ * math.cos(t); dd = d0 + D * s_ * math.sin(t)
        zf = cc * math.sqrt(max(0, 1 - min(1, (x / ac)) ** 2)) + 0.030
        return np.array([x, yb + h - math.sin(droop) * dd - 0.30 * x * x, zf + math.cos(droop) * dd])
    grid_surface('visor', vp, 20, len(prof), lambda p, n: deep(main, 0.22) if n[1] > -0.6 else deep(main, 0.38), hint=lambda p: (p - np.array([0, yb - 0.02, 0.5])))
    # slightly tilted on the head, like the team cap's cheeky angle
    R = np.array(rot_y(math.radians(-9)))
    post_transform(R, pivot=(0, TOP, 0))
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('visor',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=55, title='Baker-boy cap', batch=5, fit_shift=round(sh, 4),
                desc='Soft slouchy baker-boy (newsboy) cap in charcoal: a snug band, a puffy eight-panel crown that overhangs the front, a cream button on top and a short stiff brim. Worn with a slight tilt; brim front edge y~1.07.')

# ============================ GOLD AVIATORS ===================================
AV_GOLD = hx('#E9B53C'); AV_GOLD_HI = hx('#FFE287'); AV_GOLD_LO = hx('#B07C1E')
AV_TOP = hx('#B8601C'); AV_MID = hx('#E59A45'); AV_BOT = hx('#FBEBC2')
def av_outline(s, n=22):
    """Teardrop lens outline for the +x eye (nose at -x): wide, flat-ish top, rounded bottom drawn in toward the nose."""
    pts = []
    for i in range(n):
        t = 2 * math.pi * i / n; c, sn = math.cos(t), math.sin(t)
        x = 0.128 * math.copysign(abs(c) ** 0.82, c) + 0.020
        y = (0.080 if sn > 0 else 0.094) * math.copysign(abs(sn) ** 0.88, sn)
        x -= 0.062 * max(0.0, -sn) ** 1.3
        pts.append((x, y + 0.004))
    return mirror_poly(pts, s)
def aviators_gold(**k):
    reset(); stand = 0.048
    fr = eye_frames(stand, y_off=-0.012)
    fcol = lambda p, n: mix(AV_GOLD_LO, mix(AV_GOLD, AV_GOLD_HI, 0.5 + 0.5 * n[1]), 0.55 + 0.35 * max(0.0, n[1]))
    for s, c, x, y, n in fr:
        pl = av_outline(s)
        ring_loop('frame%+d' % s, c, x, y, n, pl, lambda px, py: 0.0185, 0.0115, fcol, n=24, e=2.2, sides=6)
        cx = c[1]
        def lens_col(p, nn, cx=cx):
            t = min(1.0, max(0.0, (p[1] - (cx - 0.092)) / 0.186))
            return mix(AV_BOT, mix(AV_MID, AV_TOP, max(0.0, (t - 0.45) / 0.55)), min(1.0, t * 1.6) ** 1.2)
        def xf(px, py, pz, c=c, x=x, y=y, n=n, s=s):
            u = ((px - s * 0.020) / 0.125) ** 2 + (py / 0.100) ** 2
            bulge = 0.016 * max(0.0, 1.0 - u)
            return tuple(c + x * px + y * py + n * (pz - 0.007 + bulge))
        slab_part('lens%+d' % s, pl, 0.008, lens_col, xf, cuts=1, sharp=70)
        hl = lib.poly_pts_rounded([(-0.006, 0.060), (0.046, 0.066), (0.020, 0.018), (-0.030, 0.014)], 0.006, arc=1)
        hl = [(px + 0.034, py) for px, py in hl] if s > 0 else [(-px - 0.034, py) for px, py in hl][::-1]
        slab_part('shine%+d' % s, hl, 0.004, lambda p, nn: mix(AV_BOT, (1, 1, 1), 0.7), lambda px, py, pz: tuple(c + x * px + y * py + n * (pz + 0.0085)), cuts=0, sharp=40)
    I5.bridge_arc('bridge', stand + 0.002, 0.838, 0.118, 0.0095, fcol, arch=0.012, flat=0.9)
    I5.bridge_arc('brow', stand + 0.003, 0.890, 0.150, 0.0085, fcol, arch=0.014, flat=0.9)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.868, fcol, hv=0.013, ht=0.0095, off=0.017, dx=0.150)
    return dict(anchor='face', slot='face', tags=['cool', 'sporty'], price=60, title='Gold aviators', batch=5,
                desc='Thin gold teardrop aviators with a double bridge (a nose bar and a brow bar) and domed, gradient-tinted amber-to-clear lenses with a pale glint; temples wrap back toward the ear. Lens bottoms y>=0.74, clear of the mouth.')

# ============================ SPORT WATCH =====================================
WATCH_MINT = hx('#6FD6B1'); WATCH_MINT_LO = hx('#3FA98A'); WATCH_CASE = hx('#2B2F3A'); WATCH_BEZEL = hx('#6A7590'); WATCH_SCREEN = hx('#10141C'); WATCH_GLOW = hx('#8CF2CF'); WATCH_CORAL = hx('#FF7A66')
def watch_sport(**k):
    reset(); segs = 32; sq = 0.90; TH = math.radians(52)
    # slim mint strap: inner radius 0.098, wall 1.6 cm, width 4.4 cm (local y 0.038..0.082)
    prof = [(0.098, 0.040), (0.103, 0.0375), (0.109, 0.0375), (0.114, 0.041), (0.114, 0.051), (0.114, 0.069), (0.114, 0.079), (0.109, 0.0825), (0.103, 0.0825), (0.098, 0.080)]
    def lf(phi): return [np.array([r * math.cos(phi), y, r * math.sin(phi) * sq]) for r, y in prof]
    def col(p, n):
        t = 0.5 + 0.5 * n[1]
        return mix(WATCH_MINT_LO, WATCH_MINT, 0.55 + 0.45 * t)
    torus('strap', segs, lf, col, sharp=60)
    def W(px, py, pz, ang0=TH):
        ang = ang0 + px / 0.118; rad = 0.100 + pz
        return (rad * math.cos(ang), 0.060 + py, rad * math.sin(ang) * sq)
    # a compact dark round-square case on top of the wrist, with a lighter bezel ring and a dark face
    case = lib.poly_pts_rounded([(-0.037, -0.037), (0.037, -0.037), (0.037, 0.037), (-0.037, 0.037)], 0.024, arc=4)
    slab_part('case', case, 0.030, lambda p, n: mix(deep(WATCH_CASE, 0.1), tint(WATCH_CASE, 0.12), 0.4 + 0.5 * max(0.0, n[1] * 0.3 + 0.7)), lambda px, py, pz: W(px, py, pz), cuts=1, sharp=45)
    bez = lib.poly_pts_rounded([(-0.0335, -0.0335), (0.0335, -0.0335), (0.0335, 0.0335), (-0.0335, 0.0335)], 0.0215, arc=4)
    slab_part('bezel', bez, 0.004, lambda p, n: mix(deep(WATCH_BEZEL, 0.1), tint(WATCH_BEZEL, 0.15), 0.5), lambda px, py, pz: W(px, py, pz + 0.028), cuts=0, sharp=40)
    scr = lib.poly_pts_rounded([(-0.027, -0.027), (0.027, -0.027), (0.027, 0.027), (-0.027, 0.027)], 0.018, arc=4)
    slab_part('screen', scr, 0.004, WATCH_SCREEN, lambda px, py, pz: W(px, py, pz + 0.030), cuts=0, sharp=40)
    # one glowing activity ring on the face
    ring = lib.poly_pts_rounded([(-0.016, -0.016), (0.016, -0.016), (0.016, 0.016), (-0.016, 0.016)], 0.0155, arc=4)
    slab_part('glow', ring, 0.003, WATCH_GLOW, lambda px, py, pz: W(px, py, pz + 0.0335), cuts=0, sharp=40)
    hole = lib.poly_pts_rounded([(-0.0105, -0.0105), (0.0105, -0.0105), (0.0105, 0.0105), (-0.0105, 0.0105)], 0.0100, arc=4)
    slab_part('hole', hole, 0.003, WATCH_SCREEN, lambda px, py, pz: W(px, py, pz + 0.0345), cuts=0, sharp=40)
    x_, y_, z_ = W(0.040, 0.014, 0.014)
    bead('btn', np.array([x_, y_, z_]), (0.008, 0.009, 0.008), WATCH_CORAL, segs=6)
    return dict(anchor='wrist', slot='hands', tags=['sporty', 'cool'], price=45, title='Sport watch', batch=5,
                desc='Compact sport smartwatch: a slim mint strap fully round the arm (inner radius 0.098, wall 1.6 cm, width 4.4 cm) with a small dark round-square case on top of the wrist at 52 degrees round, a steel bezel ring, a dark face with one glowing mint activity ring and a coral crown button. Authored for the +x arm in the arm-local frame; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)

# ============================ STUDIO HEADPHONES ===============================
from items2_head import basis_to
from items4 import _lit
from items_head import headband_curve
HP_SILVER = hx('#D4D9E3'); HP_SILVER_HI = hx('#F2F5FA'); HP_STEEL = hx('#A9B1C0'); HP_PINK = hx('#F3BCD2'); HP_CUSH = hx('#E7A9C3'); HP_MESH_DK = hx('#D68FB0')
def headphones_studio(**k):
    reset()
    # thin smooth steel headband high over the crown, and a soft knit mesh canopy slung just under it (lower and wider)
    for nm, off, rad, flat, col in (('band', 0.066, 0.0115, 1.0, lambda p, n: mix(HP_STEEL, HP_SILVER_HI, 0.5 + 0.5 * n[1])),
                                    ('mesh', 0.040, 0.034, 0.34, lambda p, n: mix(HP_PINK, HP_MESH_DK, 0.30 + 0.30 * math.sin(120 * p[2] + 60 * p[0])))):
        pts = headband_curve(zoff=0.0, y_start=1.0, off=off)
        path = pts[:11] + pts[11:][::-1]
        tube_curve(nm, path, rad, 6 if nm == 'band' else 8, col, cap=True, flat=flat)
    for s in (-1, 1):
        e = B.egg_point(0.90, 0.0 if s > 0 else math.pi); n = np.array([float(s), 0, 0]); c = e + n * 0.040
        def xf(px, py, pz, c=c, n=n): return tuple(c + np.array([0, 0, 1.0]) * px + np.array([0, 1.0, 0]) * py + n * (pz - 0.0012 * 0 - 6.0 * px * px * 0.04))
        # soft pillow cushion where the cup meets the head, then the large rounded-rectangle cup (taller than wide), then a flatter brushed face plate
        cush = lib.poly_pts_rounded([(-0.092, -0.118), (0.092, -0.118), (0.092, 0.118), (-0.092, 0.118)], 0.060, arc=3)
        slab_part('cush%+d' % s, cush, 0.036, lambda p, nn: mix(deep(HP_CUSH, 0.12), tint(HP_CUSH, 0.2), 0.5 + 0.4 * nn[0] * s), lambda px, py, pz: xf(px, py, pz - 0.030), cuts=0, sharp=70)
        cup = lib.poly_pts_rounded([(-0.080, -0.108), (0.080, -0.108), (0.080, 0.108), (-0.080, 0.108)], 0.058, arc=3)
        slab_part('cup%+d' % s, cup, 0.046, lambda p, nn: mix(deep(HP_SILVER, 0.14), tint(HP_SILVER, 0.18), 0.5 + 0.5 * nn[0] * s * 0.6 + 0.25 * nn[1]), lambda px, py, pz: xf(px, py, pz + 0.004), cuts=0, sharp=70)
        plate = lib.poly_pts_rounded([(-0.060, -0.088), (0.060, -0.088), (0.060, 0.088), (-0.060, 0.088)], 0.046, arc=3)
        slab_part('plate%+d' % s, plate, 0.010, lambda p, nn: mix(HP_SILVER, HP_SILVER_HI, 0.55), lambda px, py, pz: xf(px, py, pz + 0.048), cuts=0, sharp=60)
        # telescoping stems where the band joins the cup top: a thick sleeve and a slimmer slider
        top = c + np.array([0, 0.108, 0.0]) + n * 0.024
        tube_curve('sleeve%+d' % s, [top + np.array([0, -0.010, 0]), top + np.array([0, 0.040, 0])], 0.0185, 10, lambda p, nn: mix(HP_STEEL, HP_SILVER, 0.6), cap=True)
        tube_curve('slide%+d' % s, [top + np.array([0, 0.034, 0]), top + np.array([0, 0.080, 0])], 0.0125, 8, lambda p, nn: mix(HP_SILVER_HI, HP_SILVER, 0.4), cap=True)
    # a small digital-crown knob on top of the right cup (the +x side), ridged by a ring
    s = 1; e = B.egg_point(0.90, 0.0); c = e + np.array([1.0, 0, 0]) * 0.040
    kc = c + np.array([1.0, 0, 0]) * 0.062 + np.array([0, 0.060, -0.030])
    lathe_y('crown', [(0.0, 0.0), (0.020, 0.0), (0.020, 0.016), (0.016, 0.022), (0.0, 0.022)], 14, lambda p, nn: mix(HP_STEEL, HP_SILVER_HI, 0.5 + 0.5 * nn[1]), centre=tuple(kc), rotm=basis_to([1, 0, 0]).tolist(), sharp=60)
    return dict(anchor='head_top', slot='head', tags=['cool', 'sporty'], price=80, title='Studio headphones', batch=5,
                desc='Premium over-ear headphones: a thin silver steel band over the crown with a soft pink knit mesh canopy slung just under it (lower, wider), large silver rounded-rectangle cups (taller than wide) at y 0.90 on the head sides with pink pillow cushions, telescoping stems at the cup tops and a small crown knob on the right cup. Clear of the eyes, brows and mouth.')

NEW = ('star_bangle', 'cap_baker', 'aviators_gold', 'watch_sport', 'headphones_studio')
REG = [
    ('star_bangle', star_bangle, dict(), tuple(float(v) for v in B_)),
    ('cap_baker', cap_baker, dict(), (0.0, TOP, 0.0)),
    ('aviators_gold', aviators_gold, dict(), I5.FA),
    ('watch_sport', watch_sport, dict(), tuple(float(v) for v in B_)),
    ('headphones_studio', headphones_studio, dict(), (0.0, TOP, 0.0)),
]
VARIANTS = []
