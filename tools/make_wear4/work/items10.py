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


# ============================ BATCH B (2026-12-02): glasses and heart pieces ================
from items2_other import heart_poly
from items2_head import thick_sheet, hdir
from items5 import lens_part, bridge_arc as _bridge_arc, circle_poly, tortoise
import kit5

def _check_mouth(tag, lo=0.745):
    """Self-cull: every vertex clears the mouth ellipse and (face pieces) the bottom edge stays above y 0.745."""
    worst = 9.0; ymin = 9.0
    for p in PARTS:
        for q in p['P']:
            worst = min(worst, kit5.keepout_value(q)) if q[2] > 0.3 else worst
            if q[2] > 0.3: ymin = min(ymin, q[1])
    print("CULL", tag, "mouth keepout min", round(worst, 3), "lowest front y", round(ymin, 3))

def _glint(name, c, x, y, n, s, pts, col=hx('#FFFFFF'), z=0.0, mixw=0.8):
    hl = lib.poly_pts_rounded(pts, 0.005, arc=1)
    hl = hl if s > 0 else [(-px, py) for px, py in hl][::-1]
    slab_part(name, hl, 0.004, lambda p, nn: mix(col, (1, 1, 1), mixw), lambda px, py, pz: tuple(c + x * px + y * py + n * (pz + z)), cuts=0, sharp=40)

# ---------- 1. RETRO ROUND SHADES
def retro_round(**k):
    reset(); stand = 0.050; R = 0.098
    fr = eye_frames(stand, y_off=-0.002)
    fcol = tortoise()
    for s, c, x, y, n in fr:
        ring_loop('frame%+d' % s, c, x, y, n, circle_poly(R, 26), lambda px, py: 0.036, 0.020, fcol, n=26, e=2.3, sides=8)
        lens_part('lens%+d' % s, c, x, y, n, circle_poly(R - 0.010, 22), lambda p, nn: mix(hx('#14161C'), hx('#3A4258'), 0.5 * max(0.0, nn[1])), thick=0.014, z0=-0.008)
        _glint('shine%+d' % s, c, x, y, n, s, [(-0.040 * s * 0 - 0.050, 0.050), (-0.010, 0.064), (-0.030, 0.014), (-0.058, 0.006)] if False else [(-0.056, 0.040), (-0.012, 0.062), (-0.024, 0.030), (-0.052, 0.012)], col=hx('#9FB0D8'), z=0.008, mixw=0.35)
        bead('rivet%+d' % s, c + x * (s * (R + 0.006)) + y * 0.036 + n * 0.006, (0.012, 0.012, 0.010), GOLD, segs=6)
    # keyhole bridge: a thick arch between the rims
    bridge_arc('bridge', stand + 0.004, 0.822, 0.098, 0.0125, fcol, arch=0.024, flat=1.0) if False else I5.bridge_arc('bridge', stand + 0.004, 0.822, 0.100, 0.015, fcol, arch=0.026, flat=1.0)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.836, fcol, hv=0.024, ht=0.012, off=0.019, dx=0.116)
    _check_mouth('retro_round')
    return dict(anchor='face', slot='face', tags=['cool', 'cute'], price=55, title='Retro round shades', batch=5,
                desc='Big round tortoiseshell sunglasses: thick glossy acetate rims, near-black smoked lenses with a soft glint, small gold rivets at the hinges, a thick keyhole bridge and wide temples that wrap back along the head. Lens bottoms clear of the mouth.')

# ---------- 2. SPORT SHIELD SHADES
SH_FRAME = hx('#222735'); SH_BLUE = hx('#2F6BFF'); SH_VIOLET = hx('#9A4DFF'); SH_CYAN = hx('#6FE0FF'); SH_PINK = hx('#D96CFF')
def shield_shades(**k):
    reset(); off = 0.050
    dphi = math.radians(56); nu, nv = 22, 5
    def edge(u):
        a = abs(u)
        lo = 0.732 + 0.040 * math.exp(-(a / 0.16) ** 2) + 0.060 * max(0.0, a - 0.55) ** 1.4 * 1.4
        hi = 0.915 - 0.040 * a ** 3
        return lo, hi
    def sfn(i, j):
        u = -1.0 + 2.0 * i / (nu - 1); v = j / (nv - 1)
        lo, hi = edge(u); y = lo + (hi - lo) * v
        phi = math.pi / 2 - u * dphi
        e = B.egg_point(y, phi); en = egg_n(e)
        # a shallow wrap: ends curve in toward the temples
        o = off - 0.010 * (1 - abs(u)) ** 1.0 * 0 + 0.012 * (abs(u) ** 2)
        return e + en * (o + 0.014 * (1 - (2 * v - 1) ** 2) * (1 - 0.5 * abs(u))), en
    def lcol(p, n):
        u = p[0] / 0.30; t = min(1.0, max(0.0, (p[1] - 0.77) / 0.16))
        base = mix(SH_BLUE, SH_VIOLET, min(1.0, max(0.0, 0.5 + 0.55 * u * 0.6 + 0.5 * (t - 0.5))))
        base = mix(base, SH_PINK, 0.35 * max(0.0, math.sin(5.5 * p[0] + 3 * p[1]) ) * (0.4 + 0.6 * t))
        return mix(base, SH_CYAN, 0.55 * max(0.0, t - 0.55) / 0.45 * (1 if n[2] > 0.2 else 0.3))
    thick_sheet('visor', sfn, nu, nv, 0.020, lcol, hx('#1A1D2B'), sharp=70)
    # frame: a slim sport brow bar riding the top edge and a thin rim under the lens, both hugging the visor
    top = []; bot = []
    for i in range(nu):
        p, en = sfn(i, nv - 1); top.append(p + en * 0.006 + np.array([0, 0.004, 0]))
        p, en = sfn(i, 0); bot.append(p + en * 0.004 - np.array([0, 0.003, 0]))
    tube_curve('brow', top, 0.0105, 6, lambda p, n: mix(SH_FRAME, hx('#4A5270'), 0.5 + 0.5 * n[1]), cap=True, flat=1.0)
    tube_curve('rim', bot, 0.0075, 6, lambda p, n: mix(SH_FRAME, hx('#4A5270'), 0.4 + 0.4 * n[1]), cap=True, flat=1.0)
    # nose pad bridge
    tube_curve('nose', [np.array(sfn(nu // 2, 0)[0]) + np.array([0, 0.004, -0.004]) + np.array([dx, 0, 0]) for dx in (-0.034, -0.012, 0.012, 0.034)], 0.0085, 6, SH_FRAME, cap=True)
    # temple arms: from each end of the visor back along the head toward the ear, a thick sport arm with a blue accent
    for s in (-1, 1):
        i_end = nu - 1 if s < 0 else 0
        pe, en = sfn(i_end, 3)
        ph0 = math.atan2(pe[2], pe[0] * 1.0)
        y0 = pe[1]; pts = []
        end = math.radians(35) if s > 0 else math.radians(145)
        a0 = math.atan2(pe[2] / float(B.halfDepth((y0 - B.lift) / B.bodyH)), pe[0] / float(B.halfWidth((y0 - B.lift) / B.bodyH)))
        for kk in range(6):
            u = kk / 5.0; ph = a0 + (end - a0) * u; yy = y0 - 0.030 * u ** 1.5
            e = B.egg_point(yy, ph); pts.append(e + egg_n(e) * (0.020 * (1 - 0.35 * u) + 0.018 * (1 - u) ** 2))
        I5.sweep('temple%+d' % s, pts, lambda p: UP, 0.021, 0.011, lambda p, nn: mix(SH_FRAME, SH_BLUE, 0.35 + 0.25 * nn[1]), e=3.0, sides=6, cap=True, radfn=lambda t_: 1.0 - 0.38 * t_)
    _check_mouth('shield')
    return dict(anchor='face', slot='face', tags=['sporty', 'cool'], price=70, title='Shield shades', batch=5,
                desc='Sport shield sunglasses: one curved wraparound visor lens that follows the head from temple to temple, a blue-to-violet iridescent mirror tint with a cyan flash on top, a slim dark brow bar and under-rim, a nose notch and thick temple arms with a blue accent. Bottom edge y>=0.77 except the nose notch.')

# ---------- 3. CAT-EYE (pastel)
def cat_pastel(**k):
    reset(); stand = 0.050
    fr = eye_frames(stand, y_off=0.004)
    FR = hx('#F8A8C4'); FR_HI = hx('#FFD3E2'); FR_LO = hx('#D878A0')
    fcol = lambda p, n: mix(deep(FR, 0.14), mix(FR, FR_HI, 0.8), 0.40 + 0.55 * max(0.0, n[1]) + 0.2 * max(0.0, n[2]))
    def outl(s):
        pts = [(-0.090, 0.040), (-0.086, -0.048), (0.012, -0.074), (0.104, -0.030), (0.176, 0.124), (0.118, 0.112), (0.030, 0.062)]
        return mirror_poly(smooth_poly(pts, 0.022, arc=3), s)
    def wfn(px, py): return 0.028 + 0.016 * smooth01(0.02, 0.12, py) + 0.012 * smooth01(0.08, 0.16, px)
    for s, c, x, y, n in fr:
        pl = outl(s)
        ring_loop('frame%+d' % s, c, x, y, n, pl, wfn, 0.0165, fcol, n=26, e=2.2, sides=8)
        lens_part('lens%+d' % s, c, x, y, n, pl, lambda p, nn: mix(hx('#3A2B52'), hx('#8F6BBF'), 0.55 * max(0.0, nn[1]) + 0.25 * max(0.0, math.sin(8 * p[0] + 4 * p[1]))), thick=0.012, z0=-0.007)
        _glint('shine%+d' % s, c, x, y, n, s, [(0.048, 0.044), (0.098, 0.072), (0.080, 0.024), (0.040, 0.012)], col=hx('#E9D2F5'), z=0.0075, mixw=0.5)
        bead('pearl%+d' % s, c + x * (s * 0.168) + y * 0.118 + n * 0.020, (0.0145, 0.0145, 0.0125), hx('#FFF6FA'), segs=7)
    I5.bridge_arc('bridge', stand + 0.004, 0.858, 0.112, 0.0145, fcol, arch=0.020, flat=1.0)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.880, fcol, hv=0.021, ht=0.011, off=0.019, dx=0.164)
    _check_mouth('cat_pastel')
    return dict(anchor='face', slot='face', tags=['cool', 'cute'], price=65, title='Pastel cat-eye shades', batch=5,
                desc='Glossy bubblegum-pink cat-eye sunglasses with sharply upswept outer corners, smoky violet lenses with a lilac glint, pearl studs at the tips, a thick bridge and temples that wrap back along the head. Bottom edge y>=0.75.')

# ---------- 4. PIXEL SHADES
def pixel_shades(**k):
    reset(); stand = 0.050; U = 0.026
    fr = eye_frames(stand, y_off=0.000)
    BLK = hx('#17161D'); BLK_HI = hx('#2B2C3A')
    pts = [(-0.048, -0.070), (0.078, -0.070), (0.078, -0.044), (0.104, -0.044), (0.104, -0.018), (0.130, -0.018), (0.130, 0.060), (-0.100, 0.060), (-0.100, -0.018), (-0.074, -0.018), (-0.074, -0.044), (-0.048, -0.044)]
    for s, c, x, y, n in fr:
        pl = mirror_poly(pts, s)
        slab_part('block%+d' % s, pl, 0.038, lambda p, nn: mix(BLK, BLK_HI, 0.5 * max(0.0, nn[1]) + 0.35 * max(0.0, nn[2])), lambda px, py, pz: tuple(c + x * px + y * py + n * (pz - 0.022)), cuts=0, sharp=30)
        # white pixel glints (raised blocks) on each lens
        for (gx, gy, w) in ((-0.062, 0.034, 1), (-0.036, 0.034, 1), (-0.062, 0.008, 1)):
            gx = gx if s > 0 else -gx - U
            slab_part('glint%+d_%d' % (s, int(gx * 1000)), [(gx, gy), (gx + U * 0.92, gy), (gx + U * 0.92, gy + U * 0.92), (gx, gy + U * 0.92)] if s > 0 else [(gx, gy), (gx + U * 0.92, gy), (gx + U * 0.92, gy + U * 0.92), (gx, gy + U * 0.92)], 0.007, hx('#F4F8FF'), lambda px, py, pz: tuple(c + x * px + y * py + n * (pz + 0.0155)), cuts=0, sharp=20)
    # one chunky square bridge block
    c0 = B.front_surface(0.0, B.eyeY + 0.040); n0 = full_n(c0)
    xx, yy, nn0 = axes(n0)
    bp = [c0 + n0 * (stand + 0.002) + xx * dx for dx in (-0.100, -0.050, 0.0, 0.050, 0.100)]
    bp = [B.front_surface(float(p[0]), B.eyeY + 0.040) for p in bp]
    bp = [p + full_n(p) * (stand + 0.001) for p in bp]
    tube_curve('bridge', bp, 0.019, 4, BLK, cap=True, flat=0.9)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.870, lambda p, n: mix(BLK, BLK_HI, 0.4 + 0.3 * max(0.0, n[1])), hv=0.022, ht=0.012, off=0.019, dx=0.130)
    _check_mouth('pixel')
    return dict(anchor='face', slot='face', tags=['cool', 'sporty'], price=50, title='Pixel shades', batch=5,
                desc='Chunky black pixel-step sunglasses in the thumbs-up meme style: each lens is a thick stair-stepped block (two stepped bottom corners), square bridge block, little raised white pixel glints, and flat wide temples wrapping back along the head. Bottom y>=0.75.')

# ---------- 6. HEART SHADES (glossy)
def heart_gloss(**k):
    reset(); stand = 0.052
    fr = eye_frames(stand, y_off=0.003)
    FR = hx('#FF86AE'); FR_HI = hx('#FFC4D8')
    fcol = lambda p, n: mix(deep(FR, 0.16), mix(FR, FR_HI, 0.85), 0.35 + 0.6 * max(0.0, n[1]) + 0.2 * max(0.0, n[2]))
    for s, c, x, y, n in fr:
        outl = heart_poly(0.128, 22)
        ring_loop('frame%+d' % s, c, x, y, n, outl, lambda px, py: 0.034, 0.019, fcol, n=30, e=2.2, sides=8)
        inner = [(px * 0.86, py * 0.86 - 0.003) for px, py in heart_poly(0.118, 20)]
        lens_part('lens%+d' % s, c, x, y, n, inner, lambda p, nn: mix(hx('#C4112F'), hx('#FF5C78'), 0.55 * max(0.0, nn[1]) + 0.15), thick=0.014, z0=-0.008)
        _glint('shine%+d' % s, c, x, y, n, s, [(-0.070, 0.040), (-0.030, 0.062), (-0.040, 0.030), (-0.066, 0.016)], col=hx('#FFD9E0'), z=0.0085, mixw=0.55)
    I5.bridge_arc('bridge', stand + 0.003, 0.866, 0.100, 0.0150, fcol, arch=0.022, flat=1.0)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.862, fcol, hv=0.022, ht=0.011, off=0.019, dx=0.122)
    _check_mouth('heart_gloss')
    return dict(anchor='face', slot='face', tags=['cute', 'sweet'], price=55, title='Glossy heart shades', batch=5,
                desc='Bubblegum-pink glossy sunglasses with big heart-shaped ruby-red lenses, a thick bold heart frame with a soft glint, a rounded bridge and temples wrapping back along the head. Lens bottoms y>=0.745 (the heart tip is the lowest point).')

# ---------- 7. HEART BOPPERS
HB_RED = hx('#E21F45'); HB_HI = hx('#FF6A84'); HB_BAND = hx('#FF8FB0'); HB_SPRING = hx('#F3B9CC')
def heart_boppers(**k):
    reset()
    pts = headband_curve(zoff=-0.030, y_start=0.985, off=0.034)
    path = pts[:11] + pts[11:][::-1]
    tube_curve('band', path, 0.0125, 6, lambda p, n: mix(deep(HB_BAND, 0.14), mix(HB_BAND, hx('#FFD4E2'), 0.8), 0.4 + 0.5 * n[1]), cap=True, flat=1.0)
    for s in (-1, 1):
        j = min(range(len(path)), key=lambda q: abs(path[q][0] - s * 0.150) + (0 if path[q][1] > 1.22 else 5))
        p0 = np.array(path[j]); d = np.array([s * 0.20, 1.0, 0.10]); d /= np.linalg.norm(d)
        e1 = np.cross(d, np.array([0, 0, 1.0])); e1 /= np.linalg.norm(e1); e2 = np.cross(d, e1)
        L = 0.21; N = 26; sp = []
        for kk in range(N + 1):
            t = kk / N; a = 2 * math.pi * 3.0 * t
            rr = 0.026 * min(1.0, t * 6)
            sp.append(p0 + d * (0.010 + L * t) + e1 * rr * math.cos(a) + e2 * rr * math.sin(a))
        tube_curve('spring%+d' % s, sp, 0.0095, 5, lambda p, n: mix(deep(HB_SPRING, 0.20), mix(HB_SPRING, (1, 1, 1), 0.4), 0.5 + 0.5 * n[1]), cap=True)
        tipc = p0 + d * (0.010 + L)
        # puffy glossy heart: domed on both faces, facing the front, leaning out a little
        R = 0.098; th = 0.056; roll = math.radians(-14 * s)
        cen = tipc + np.array([0, 0.074, 0.010])
        poly = heart_poly(R, 30)
        def xf(px, py, pz, cen=cen, roll=roll):
            r2 = (px / R) ** 2 + (py / R) ** 2
            dome = 0.040 * max(0.0, 1.0 - r2 * 0.55) * (1 if pz > th / 2 else -1)
            qx = px * math.cos(roll) - py * math.sin(roll); qy = px * math.sin(roll) + py * math.cos(roll)
            return (cen[0] + qx, cen[1] + qy, cen[2] + (pz - th / 2) + dome)
        part = slab_part('heart%+d' % s, poly, th, lambda p, n: mix(deep(HB_RED, 0.12), mix(HB_RED, HB_HI, 0.9), 0.25 + 0.7 * max(0.0, n[2] * 0.7 + n[1] * 0.4)), xf, cuts=0, sharp=70)
        part['AO'] = [1.15] * len(part['P'])
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=50, title='Heart boppers', batch=5,
                desc='Soft pink headband riding over the crown with two springy coiled stalks (3 turns) rising from the top of the head, each topped with a puffy glossy red heart (domed both faces, leaning outward). Clear of the eyes, brows and mouth.')

# ---------- 8. HEART CHARM BRACELET (arm-local, +x arm, left arm only via WearLook.oneArm)
BR_PINK = hx('#F78FB6'); BR_HI = hx('#FFC6DB'); BR_LO = hx('#D4608D')
def heart_bracelet(hang=-1.0, th_deg=50.0, **k):
    reset(); sq = 0.90; NL = 14; rc = 0.108
    def P3(r, phi, y): return np.array([r * math.cos(phi), y, r * math.sin(phi) * sq])
    # chunky chain: 14 interlocking oval links, alternately flat to the arm and standing on edge, rose and deep rose
    for i in range(NL):
        phi = 2 * math.pi * i / NL
        cs, sn = math.cos(phi), math.sin(phi)
        t_ = np.array([-sn, 0, cs]); n_ = np.array([cs, 0, sn * 1.0]); yc = 0.060
        flat = (i % 2 == 0)
        a_s = 0.034 if flat else 0.030; a_y = 0.0205
        pts = []
        for kk in range(9):
            u = 2 * math.pi * kk / 8
            if flat: q = n_ * (rc + 0.002) + t_ * (a_s * math.cos(u)) + np.array([0, yc + a_y * math.sin(u), 0])
            else:    q = n_ * (rc - 0.004 + 0.016 * math.cos(u)) + t_ * 0.0 + np.array([0, yc + a_y * math.sin(u), 0]) + t_ * (0.0)
            pts.append(np.array([q[0], q[1], q[2] * sq]))
        cc = BR_PINK if flat else BR_LO
        tube_curve('link%d' % i, pts, 0.0092, 5, lambda p, n, cc=cc: mix(deep(cc, 0.12), mix(cc, BR_HI, 0.85), 0.35 + 0.5 * max(0.0, n[0] * 0.4 + n[1] * 0.3 + n[2] * 0.3 + 0.3)), cap=False)
    th = math.radians(th_deg)
    cs, sn = math.cos(th), math.sin(th)
    t_ = np.array([-sn, 0, cs]); n0 = np.array([cs, 0, sn])
    def at(r, y):
        q = n0 * r + np.array([0, y, 0]); return np.array([q[0], q[1], q[2] * sq])
    ye = 0.0325 if hang < 0 else 0.0875; d = -1.0 if hang < 0 else 1.0
    ico_part('ring1', tuple(at(0.124, ye + d * 0.016)), (0.0085, 0.0150, 0.0070), GOLD, sub=1)
    R = 0.058; thk = 0.034
    cen = at(0.150, ye + d * (0.034 + 0.058))
    yv = np.array([0, d * -1.0 if False else 1.0, 0])
    def xf(px, py, pz):
        r2 = (px / R) ** 2 + (py / R) ** 2
        dome = 0.026 * max(0.0, 1.0 - r2 * 0.55) * (1 if pz > thk / 2 else -1)
        q = cen + t_ * px + yv * py + n0 * (pz - thk / 2 + dome)
        return (q[0], q[1], q[2] * sq)
    part = slab_part('heart', heart_poly(R, 26), thk, lambda p, n: mix(deep(hx('#E21F45'), 0.12), mix(hx('#E21F45'), hx('#FF6A84'), 0.9), 0.30 + 0.65 * max(0.0, n[0] * 0.7 + 0.3)), xf, cuts=0, sharp=70)
    part['AO'] = [1.2] * len(part['P'])
    return dict(anchor='wrist', slot='hands', tags=['sweet', 'sparkly'], price=45, title='Heart charm bracelet', batch=5,
                desc='Chunky pink chain bracelet: fourteen interlocking oval links (alternately flat to the arm and on edge, rose and deep rose) round the wrist (ring radius 0.108, width 5.5 cm), with a gold jump ring dangling a puffy red heart (6 cm) off the hand-side edge. Authored for the +x arm in arm-local frame; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)


# ============================ BATCH C (2026-12-02): hats ===========================================
def _pom(name, centre, R, colfn, segs=14, fluff=0.05):
    prof = [(0.0, -R)] + [(R * math.cos(a) * (1 + fluff * math.sin(7 * a)), R * math.sin(a)) for a in np.linspace(-math.pi / 2 + 0.30, math.pi / 2 - 0.30, 6)] + [(0.0, R)]
    lathe_y(name, prof, segs, colfn, centre=tuple(centre), sharp=85)

def _shade(c, n, lo=0.16, hi=0.16, k=0.5):
    return mix(deep(c, lo), tint(c, hi), 0.30 + k * max(0.0, n[1] * 0.7 + n[2] * 0.3))

# ---------- C1. NAVY BUCKET HAT
def bucket_navy(main=hx('#2C3C60'), **k):
    reset(); segs = 28
    y0 = lambda phi: 1.070 + 0.030 * math.sin(phi)
    rows = [('a', 0.012, 0.012), ('a', 0.000, 0.034), ('a', 0.026, 0.050), ('a', 0.085, 0.056)]
    for f, o in ((0.0, 0.060), (0.2, 0.062), (0.45, 0.061), (0.7, 0.058), (0.9, 0.052)): rows.append(('k', f, o, 0.025 * f ** 1.3))
    rows.append(('pole', 0, 0.060))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        c = hx('#364A78') if 0.020 < dy < 0.070 else main
        return _shade(c, n, 0.12, 0.16)
    shell('crown', segs, y0, rows, col)
    # wide down-sloping soft brim with a rolled edge and three rows of white top-stitching
    loop = [(0.030, 0.014), (0.090, -0.008), (0.150, -0.046), (0.166, -0.070), (0.156, -0.082), (0.090, -0.032), (0.030, -0.006)]
    def lf(phi):
        d = 0.010 * max(0.0, math.sin(phi))
        return [eloop(y0(phi), phi, h, v - d * (h / 0.166)) for h, v in loop]
    torus('brim', segs, lf, lambda p, n: _shade(main, n, 0.14, 0.14), sharp=58)
    for nm, hh in (('st1', 0.080), ('st2', 0.115), ('st3', 0.150)):
        v_ = {0.080: -0.0105, 0.115: -0.033, 0.150: -0.058}[hh]
        pts = [eloop(y0(2 * math.pi * i / segs), 2 * math.pi * i / segs, hh, v_ + 0.006 - 0.010 * max(0.0, math.sin(2 * math.pi * i / segs)) * (hh / 0.166)) for i in range(segs + 1)]
        tube_curve(nm, pts, 0.0048, 3, hx('#E8E2D0'), cap=False)
    for ph in (0.0, math.pi):
        e = B.egg_point(y0(ph) + 0.100, ph); n = egg_n(e)
        ico_part('eyelet%d' % int(ph), tuple(e + n * 0.060), (0.013, 0.013, 0.010), hx('#B9C2D0'), sub=1, rot=basis_to(n).tolist())
    sh = autofit(0.004, 0.002, (0, 1, 0))
    return dict(anchor='head_top', slot='head', tags=['cool', 'cute'], price=55, title='Navy bucket hat', batch=5, fit_shift=round(sh, 4),
                desc='Navy bucket hat: a soft crown with a slightly lighter band, a wide down-sloping brim with a rolled edge and three rows of white top-stitching, and two metal side eyelets. Lowest brim edge ~1.0, above the brows.')

# ---------- C2. DC SNAPBACK (worn backwards: the front panel faces the back of the head)
def snapback_dc(**k):
    reset(); segs = 24
    NAVY_ = hx('#222B47'); NAVY_HI = hx('#34406A'); RED_ = hx('#C8283C'); WHITE_ = hx('#F6F2E8'); STRAP = hx('#C9CED8')
    y0 = lambda phi: 1.000 + 0.055 * math.sin(phi)
    def seam(base):
        def f(phi):
            d = (phi * 180 / math.pi) % 60.0
            return base - (0.007 if (d < 1.2 or d > 58.8) else 0.0)
        return f
    rows = [('a', 0.012, 0.010), ('a', -0.002, 0.030), ('a', 0.016, 0.042), ('a', 0.060, 0.046)]
    for f, o in ((0.0, 0.049), (0.25, 0.052), (0.5, 0.052), (0.72, 0.049), (0.9, 0.043)): rows.append(('k', f, seam(o)))
    rows.append(('pole', 0, 0.036))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        d = (ph * 180 / math.pi) % 60.0
        c = mix(NAVY_, NAVY_HI, 0.5) if (d < 1.6 or d > 58.4) else NAVY_
        return _shade(c, n, 0.10, 0.20)
    shell('crown', segs, y0, rows, col)
    ico_part('button', (0, TOP + 0.040, 0), (0.034, 0.026, 0.034), RED_, sub=2)
    # flat curved brim (stiff), navy top, red underside
    yb = 1.088; droop = 0.075; A = 0.285; D = 0.215; d0 = 0.080
    prof = [(0.0, 0.012), (0.5, 0.013), (0.88, 0.012), (1.0, 0.007), (1.0, -0.007), (0.88, -0.012), (0.5, -0.013), (0.0, -0.012)]
    ac = float(B.halfWidth((yb - B.lift) / B.bodyH)); cc = float(B.halfDepth((yb - B.lift) / B.bodyH))
    def vp(i, j):
        s_, h = prof[j]; t = 2 * math.pi * i / 20
        x = A * s_ * math.cos(t); dd = d0 + D * s_ * math.sin(t)
        zf = cc * math.sqrt(max(0, 1 - min(1, (x / ac)) ** 2)) + 0.030
        return np.array([x, yb + h - math.sin(droop) * dd - 0.55 * x * x, zf + math.cos(droop) * dd])
    grid_surface('visor', vp, 20, len(prof), lambda p, n: _shade(NAVY_, n, 0.08, 0.14) if n[1] > -0.5 else deep(RED_, 0.10), hint=lambda p: (p - np.array([0, yb - 0.02, 0.5])))
    # front panel "DC": chunky raised block letters swept along the panel surface (white on a red outline), wrapped round the head
    yc = 1.178; R_ = 0.34
    def surf(px, py, off):
        ph = math.pi / 2 - px / R_
        e = B.egg_point(yc + py, ph); return e + egg_n(e) * off
    def letter(name, path2d, ht, hv, off, colr):
        pts = [surf(px, py, off) for px, py in path2d]
        I5.sweep(name, pts, lambda p: egg_n(p), hv, ht, colr, e=3.0, sides=6, cap=True)
    h2 = 0.057; Dx = -0.112; a_ = 0.060
    d_path = [(Dx, -h2), (Dx, 0.0), (Dx, h2)] + [(Dx + a_ * math.sin(t), h2 * math.cos(t)) for t in np.linspace(0.30, math.pi - 0.30, 6)] + [(Dx, -h2)]
    Cx = 0.052
    c_path = [(Cx + 0.060 * math.cos(a), 0.058 * math.sin(a)) for a in np.linspace(math.radians(48), math.radians(312), 9)]
    lw = lambda p, n: mix(deep(WHITE_, 0.06), WHITE_, 0.5 + 0.5 * max(0.0, n[1] * 0.5 + n[2] * 0.5))
    letter('Dr', d_path, 0.025, 0.008, 0.043, RED_)
    letter('Cr', c_path, 0.025, 0.008, 0.043, RED_)
    letter('Dw', d_path, 0.0165, 0.014, 0.046, lw)
    letter('Cw', c_path, 0.0165, 0.014, 0.046, lw)
    # the three red stars of the flag, in a row above the letters
    for si, sx in enumerate((-0.060, 0.0, 0.060)):
        sp = [((0.020 if k % 2 == 0 else 0.0085) * math.cos(math.pi / 2 + math.pi * k / 5), (0.020 if k % 2 == 0 else 0.0085) * math.sin(math.pi / 2 + math.pi * k / 5)) for k in range(10)]
        slab_part('star%d' % si, sp, 0.010, RED_, lambda px, py, pz, sx=sx: tuple(surf(px + sx, py + 0.088, 0.045 + pz)), cuts=0, sharp=35)
    # Washington Monument patch on the side panel: a red rounded patch with a white obelisk
    ph_ = math.radians(20); ys_ = 1.165
    e = B.egg_point(ys_, ph_); nn = egg_n(e); xx, yy, nn2 = axes(nn); cc_ = e + nn * 0.046
    patch = lib.poly_pts_rounded([(-0.058, -0.088), (0.058, -0.088), (0.058, 0.088), (-0.058, 0.088)], 0.022, arc=1)
    slab_part('patch', patch, 0.008, RED_, lambda px, py, pz: tuple(cc_ + xx * px + yy * py + nn2 * pz), cuts=0, sharp=40)
    ob = [(-0.022, -0.072), (0.022, -0.072), (0.016, -0.060), (0.011, 0.045), (0.0, 0.080), (-0.011, 0.045), (-0.016, -0.060)]
    slab_part('obelisk', ob, 0.012, WHITE_, lambda px, py, pz: tuple(cc_ + xx * px + yy * py + nn2 * (pz + 0.008)), cuts=0, sharp=35)
    # snap strap across the BACK panel (ends up at the front of the head, worn backwards): a band with a tab and a snap button
    pts = []
    for ph in np.linspace(-math.pi / 2 - 0.55, -math.pi / 2 + 0.55, 9):
        e = B.egg_point(y0(ph) + 0.085, ph); pts.append(e + egg_n(e) * 0.053)
    tube_curve('strap', pts, 0.015, 5, lambda p, n: _shade(STRAP, n, 0.12, 0.10), cap=True, flat=0.55)
    e = B.egg_point(y0(-math.pi / 2) + 0.085, -math.pi / 2); nb = egg_n(e)
    ico_part('snap', tuple(e + nb * 0.066), (0.016, 0.016, 0.010), RED_, sub=1, rot=basis_to(nb).tolist())
    post_transform(np.array(rot_y(math.pi)), pivot=(0, TOP, 0))
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('visor',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sporty'], price=65, title='DC snapback', batch=5, fit_shift=round(sh, 4),
                desc='Structured navy six-panel snapback worn BACKWARDS: red button, a stiff curved brim (red underside) at the back of the head, and the front panel facing the back with chunky raised white block letters DC on a red outline, three small red flag stars above them, and a Washington Monument patch (white obelisk on red) on the side. A silver snap strap with a red snap across the panel that ends up over the forehead. Generic block letters only, no team logo.')

def _crown(name, yh, ytop, k_top, rr, colfn, domed=False, segs=26):
    """A rigid crown on a lathe: an ellipse that matches the head at the hem (head half-width + 0.05) rising to ytop (flat top with a rounded corner, or a dome)."""
    t = (yh - B.lift) / B.bodyH; sx = float(B.halfWidth(t)) + 0.050; sz = float(B.halfDepth(t)) + 0.050
    prof = [(1.0, yh), (1.0, yh + 0.035)]
    if domed:
        H = ytop - (yh + 0.035)
        for a in np.linspace(0.12, math.pi / 2, 7): prof.append((math.cos(a), yh + 0.035 + H * math.sin(a)))
    else:
        prof.append((1.0 + (k_top - 1.0) * 0.5, yh + (ytop - yh) * 0.5))
        prof.append((k_top, ytop - rr))
        for a in np.linspace(0.0, math.pi / 2, 4)[1:]: prof.append((max(0.0, k_top - rr / sx * (1 - math.cos(a))), ytop - rr + rr * math.sin(a)))
        prof.append((0.0, ytop))
    lathe_y(name, prof, segs, colfn, centre=(0, 0, 0), scale=(sx, sz), sharp=70)
    return sx, sz

def _ell(sx, sz, r, y, n=26):
    return [np.array([(sx * r) * math.cos(2 * math.pi * i / n), y, (sz * r) * math.sin(2 * math.pi * i / n)]) for i in range(n + 1)]

# ---------- C3. CAMEL PORKPIE HAT
def porkpie_camel(main=hx('#C9A06A'), band=hx('#3B2B26'), **k):
    reset(); segs = 28
    YH = 1.060; YT = 1.400
    def col(p, n):
        dy = p[1] - YH
        if 0.010 < dy < 0.085: return _shade(band, n, 0.10, 0.28, 0.9)
        return _shade(main, n, 0.14, 0.18)
    sx, sz = _crown('crown', YH, YT, 0.90, 0.045, col, segs=28)
    # the pinched top: a soft ring crease sunk into the flat top
    tube_curve('dent', _ell(sx, sz, 0.66, YT + 0.004), 0.011, 5, deep(main, 0.28), cap=False)
    y0 = lambda phi: 1.070
    def lf(phi):
        s_ = math.sin(phi); cu = 0.026 * max(0.0, -s_) - 0.020 * max(0.0, s_) + 0.012 * abs(math.cos(phi)); out = 0.150
        return [eloop(y0(phi), phi, 0.030, 0.020), eloop(y0(phi), phi, out * 0.5, 0.006 + cu * 0.4), eloop(y0(phi), phi, out, -0.010 + cu), eloop(y0(phi), phi, out + 0.005, -0.022 + cu),
                eloop(y0(phi), phi, out * 0.5, -0.016 + cu * 0.4), eloop(y0(phi), phi, 0.030, -0.012)]
    torus('brim', segs, lf, lambda p, n: _shade(main, n, 0.14, 0.14), sharp=58)
    pts = []
    for i in range(segs + 1):
        phi = 2 * math.pi * i / segs; s_ = math.sin(phi); cu = 0.026 * max(0.0, -s_) - 0.020 * max(0.0, s_) + 0.012 * abs(math.cos(phi))
        pts.append(eloop(y0(phi), phi, 0.153, -0.010 + cu + 0.002))
    tube_curve('edge', pts, 0.0070, 3, band, cap=False)
    for ph_ in (0.55,):
        e = np.array([sx * math.cos(ph_), 1.095, sz * math.sin(ph_)]); nb = np.array([math.cos(ph_), 0.0, math.sin(ph_)])
        ico_part('pin', tuple(e + nb * 0.010), (0.024, 0.016, 0.010), GOLD, sub=1, rot=basis_to(nb).tolist())
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=70, title='Camel porkpie hat', batch=5,
                desc='Camel felt porkpie hat: a round flat-topped crown with a soft ring crease sunk into the top, a dark ribbon band with a small gold pin, and a short brim snapped down at the front and turned up at the back with a stitched edge. The hem hugs the head; front brim edge y~1.04, above the brows.')

# ---------- C4. CHUNKY RIB BEANIE
TEAL_ = hx('#2E6B6A'); OAT_ = hx('#EADFC8')
def beanie_chunky(main=TEAL_, cuff=OAT_, **k):
    reset(); segs = 42
    y0 = lambda phi: 1.012 + 0.045 * math.sin(phi)
    ribs = lambda base, amp, n: (lambda phi: base + amp * math.cos(n * phi))
    rows = [('a', 0.010, 0.012), ('a', -0.004, 0.044), ('a', 0.012, 0.072), ('a', 0.055, ribs(0.080, 0.016, 14)), ('a', 0.100, ribs(0.074, 0.016, 14)), ('a', 0.118, ribs(0.060, 0.016, 14))]
    for f, o in ((0.0, 0.058), (0.2, 0.060), (0.4, 0.058), (0.6, 0.054), (0.8, 0.048), (0.94, 0.040)): rows.append(('k', f, ribs(o, 0.016, 14), 0.075 * f ** 1.4))
    rows.append(('pole', 0, 0.092))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        rib = 0.5 + 0.5 * math.cos(14 * ph)
        c = cuff if dy < 0.115 else main
        return mix(_shade(c, n, 0.16, 0.14), deep(c, 0.34), 0.55 * (1 - rib))
    shell('beanie', segs, y0, rows, col)
    _pom('pom', (0.0, TOP + 0.165, -0.015), 0.140, lambda p, n: mix(deep(cuff, 0.10), cuff, 0.5 + 0.5 * n[1]), segs=18, fluff=0.07)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('pom',))
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=55, title='Chunky rib beanie', batch=5, fit_shift=round(sh, 4),
                desc='Deep-teal chunky-rib knit beanie: thick vertical ribs, a deep folded oatmeal cuff (front edge ~1.03 above the brows) and a big fluffy oatmeal pom on the crown.')

# ---------- C5. STRAW BOATER
def boater_straw(main=hx('#D9BE82'), r1=hx('#25375E'), r2=hx('#B83A45'), **k):
    reset(); segs = 28
    YH = 1.050; YT = 1.375
    def col(p, n):
        dy = p[1] - YH
        if 0.030 < dy < 0.100: return _shade(r1, n, 0.10, 0.22, 0.8)
        weave = 0.5 + 0.5 * math.sin(70 * p[1] + 26 * math.atan2(p[2], p[0]))
        return mix(_shade(main, n, 0.14, 0.14), deep(main, 0.18), 0.22 * weave)
    sx, sz = _crown('crown', YH, YT, 0.93, 0.040, col, segs=28)
    y0 = lambda phi: 1.060
    def lf(phi):
        out = 0.150
        return [eloop(y0(phi), phi, 0.040, 0.016), eloop(y0(phi), phi, out * 0.5, 0.012), eloop(y0(phi), phi, out, 0.004), eloop(y0(phi), phi, out + 0.006, -0.008),
                eloop(y0(phi), phi, out * 0.5, -0.010), eloop(y0(phi), phi, 0.040, -0.008)]
    torus('brim', segs, lf, lambda p, n: mix(_shade(main, n, 0.14, 0.14), deep(main, 0.16), 0.0 if n[1] > 0 else 0.4), sharp=60)
    for nm, dyv in (('rib1', 0.031), ('rib2', 0.099)):
        tube_curve(nm, _ell(sx * 1.0 + 0.004, sz + 0.004, 1.0, YH + dyv, 28), 0.0070, 4, r2, cap=False)
    pts = [eloop(y0(2 * math.pi * i / segs), 2 * math.pi * i / segs, 0.156, -0.002) for i in range(segs + 1)]
    tube_curve('edge', pts, 0.0070, 3, deep(main, 0.30), cap=False)
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=60, title='Straw boater', batch=5,
                desc='Straw boater: a flat-topped woven crown, a flat stiff brim with a rolled edge and a navy ribbon band edged with two red stripes. Front brim edge y~1.04, above the brows.')

# ---------- C6. BOWLER HAT
def bowler_hat(main=hx('#2A2A35'), band=hx('#8A1F36'), **k):
    reset(); segs = 28
    YH = 1.060; YT = 1.600
    def col(p, n):
        dy = p[1] - YH
        if 0.010 < dy < 0.095:
            return mix(deep(band, 0.18), hx('#E26A86'), 0.15 + 0.7 * max(0.0, n[1] * 0.5 + n[2] * 0.5 + n[0] * 0.2))      # satin sheen
        return mix(deep(main, 0.10), hx('#5A5A70'), 0.15 + 0.6 * max(0.0, n[1] * 0.7 + n[2] * 0.3))
    sx, sz = _crown('crown', YH, YT, 0.9, 0.04, col, domed=True, segs=28)
    y0 = lambda phi: 1.070
    def lf(phi):
        out = 0.105 + 0.012 * abs(math.cos(phi)); c = 0.034 * abs(math.cos(phi)) ** 1.3
        return [eloop(y0(phi), phi, 0.030, 0.020), eloop(y0(phi), phi, out * 0.5, 0.008 + c * 0.4), eloop(y0(phi), phi, out, -0.004 + c), eloop(y0(phi), phi, out + 0.005, -0.016 + c),
                eloop(y0(phi), phi, out * 0.5, -0.012 + c * 0.4), eloop(y0(phi), phi, 0.030, -0.010)]
    torus('brim', segs, lf, lambda p, n: mix(deep(main, 0.10), hx('#5A5A70'), 0.15 + 0.5 * max(0.0, n[1])), sharp=58)
    e = np.array([sx * math.cos(1.9), YH + 0.052, sz * math.sin(1.9)]); nb = np.array([math.cos(1.9), 0.0, math.sin(1.9)])
    ico_part('buckle', tuple(e + nb * 0.010), (0.026, 0.020, 0.010), GOLD, sub=1, rot=basis_to(nb).tolist())
    post_transform(np.array(rot_z(math.radians(-6))), pivot=(0, TOP, 0))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sweet'], price=70, title='Bowler hat', batch=5,
                desc='Charcoal felt bowler: a tall round domed crown with a burgundy satin band and small gold buckle, and a short brim curled up at the sides. A slight tilt; the hem hugs the head all round. Front brim edge y~1.04, above the brows.')

# ---------- C7. GOLD LAUREL WREATH
def laurel_gold(**k):
    reset(); segs = 24
    LG = hx('#D9A93A'); LG_HI = hx('#FFE08A'); LG_LO = hx('#A8741C')
    ycen = lambda phi: 1.085 + 0.035 * math.sin(phi)
    pts = []
    for i in range(segs + 1):
        phi = 2 * math.pi * i / segs; p = B.egg_point(ycen(phi), phi); pts.append(p + egg_n(p) * 0.030)
    tube_curve('vine', pts, 0.0105, 5, lambda p, n: _shade(LG, n, 0.2, 0.2), cap=False)
    # leaf pairs along the vine, sweeping backwards from the front
    npair = 17
    Lf = 0.088; W = 0.030
    leaf = [(0.0, 0.0), (0.28 * Lf, -0.60 * W), (0.62 * Lf, -0.55 * W), (Lf, 0.0), (0.62 * Lf, 0.55 * W), (0.28 * Lf, 0.60 * W)]
    for pi_ in range(npair):
        for side in (1, -1):
            ph = math.pi / 2 + 2 * math.pi * pi_ / npair * 0.5 * side + (0.0)
            if pi_ == 0 and side < 0: continue
            phi = math.pi / 2 + side * (pi_ / (npair - 1)) * (math.pi * 0.96)
            base = B.egg_point(ycen(phi), phi); n = egg_n(base)
            tan = np.array([-math.sin(phi) * float(B.halfWidth((ycen(phi) - B.lift) / B.bodyH)), 0.0, math.cos(phi) * float(B.halfDepth((ycen(phi) - B.lift) / B.bodyH))]); tan /= np.linalg.norm(tan)
            tdir = tan * side                       # toward the back of the head
            up = np.array([0.0, 1.0, 0.0])
            for lv, ang in ((0, 0.55), (1, -0.55)):
                dirv = tdir * math.cos(ang) + up * math.sin(ang)
                nrm = n - dirv * np.dot(n, dirv); nrm /= np.linalg.norm(nrm)
                sd = np.cross(dirv, nrm)
                if lv == 1 and side > 0 and pi_ % 2: continue
                st = base + n * 0.034
                def xf(px, py, pz, st=st, dirv=dirv, nrm=nrm, sd=sd, n=n):
                    q = st + dirv * px + sd * py + nrm * (pz + 0.010 * math.sin(math.pi * px / Lf)) - n * 0.0
                    return (q[0], q[1], q[2])
                slab_part('leaf%d_%d_%d' % (pi_, side, lv), leaf, 0.008, lambda p, nn, lv=lv: mix(deep(LG, 0.12) if lv else deep(LG_LO, 0.0), tint(LG_HI, 0.0), 0.35 + 0.5 * max(0.0, nn[1] * 0.6 + nn[2] * 0.4)), xf, cuts=0, sharp=40)
    sh = autofit(0.004, 0.002, (0, 1, 0))
    return dict(anchor='head_top', slot='head', tags=['sparkly', 'cool'], price=60, title='Gold laurel wreath', batch=5, fit_shift=round(sh, 4),
                desc='Open-top gold laurel wreath: a thin gold vine hugging the head at brow height (front ~1.12) with pairs of pointed leaves sweeping back from the front round each side and angled up and out. Clear of the eyes and brows; the crown stays open.')

# ---------- C8. EAR-FLAP BEANIE
def beanie_earflap(main=hx('#E8DCC4'), flap=hx('#B5573A'), **k):
    reset(); segs = 28
    y0 = lambda phi: 1.012 + 0.045 * math.sin(phi)
    ribs = lambda base, amp, n: (lambda phi: base + amp * math.cos(n * phi))
    rows = [('a', 0.010, 0.010), ('a', -0.004, 0.034), ('a', 0.012, 0.050), ('a', 0.050, ribs(0.054, 0.004, 14)), ('a', 0.090, ribs(0.052, 0.004, 14))]
    for f, o in ((0.0, 0.050), (0.25, 0.052), (0.5, 0.050), (0.75, 0.045), (0.92, 0.040)): rows.append(('k', f, ribs(o, 0.006, 14), 0.095 * f ** 1.3))
    rows.append(('pole', 0, 0.110))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        if 0.020 < dy < 0.056:                       # a fair-isle stripe band
            z = int(math.floor(ph * 24 / (2 * math.pi) + 100)) % 2
            return _shade(flap if z else hx('#3B4F6B'), n, 0.14, 0.18)
        return _shade(main, n, 0.14, 0.14)
    shell('beanie', segs, y0, rows, col)
    _pom('pom', (0.0, TOP + 0.150, -0.010), 0.088, lambda p, n: mix(deep(flap, 0.10), tint(flap, 0.1), 0.5 + 0.5 * n[1]), segs=12, fluff=0.06)
    # ear flaps: a thick knit patch hugging each side of the head, from the hem down to ear height, rounded at the bottom
    for s in (1, -1):
        ph0 = 0.0 if s > 0 else math.pi
        def fn(i, j, s=s, ph0=ph0):
            u = i / 6.0 - 0.5; v = j / 6.0 * 0.98
            top = y0(ph0) - 0.005; bot = 0.80
            y = top + (bot - top) * v
            wd = 0.56 * (1.0 - v ** 3.0) ** 0.5
            ph = ph0 + s * u * wd * (1 if True else 1)
            p = B.egg_point(y, ph); n = egg_n(p)
            return p + n * 0.044, n
        thick_sheet('flap%+d' % s, fn, 7, 7, 0.034, lambda p, nn: _shade(flap, nn, 0.16, 0.14), deep(flap, 0.18), sharp=65)
        e = B.egg_point(0.80, ph0); nf = egg_n(e)
        pts = [e + nf * 0.050 + np.array([0, -0.045 * t, 0.0]) for t in np.linspace(0, 1, 5)]
        tube_curve('tie%+d' % s, pts, 0.012, 5, lambda p, nn: _shade(flap, nn, 0.2, 0.14), cap=True)
        _pom('tp%+d' % s, tuple(pts[-1] + np.array([0, -0.030, 0])), 0.032, lambda p, nn: mix(deep(main, 0.08), main, 0.5 + 0.5 * nn[1]), segs=10, fluff=0.06)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('pom',))
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=65, title='Ear-flap beanie', batch=5, fit_shift=round(sh, 4),
                desc='Cosy oatmeal knit beanie with a fair-isle stripe band, a small terracotta pom, and thick terracotta ear flaps hugging each side of the head down to ear height, each with a short tie and a tiny pom. Brow edge ~1.04, above the brows.')


# ============================ BATCH D (2026-12-02): state caps ===========================================
def _cap_core(crown_col, btn_col, top_col, under_col, segs=26, yaw_brim=0.0):
    """A structured six-panel cap worn forwards (like the DC snapback, unrotated). Returns y0."""
    y0 = lambda phi: 1.000 + 0.055 * math.sin(phi)
    def seam(base):
        def f(phi):
            d = (phi * 180 / math.pi) % 60.0
            return base - (0.007 if (d < 1.2 or d > 58.8) else 0.0)
        return f
    rows = [('a', 0.012, 0.010), ('a', -0.002, 0.030), ('a', 0.016, 0.042), ('a', 0.060, 0.046)]
    for f, o in ((0.0, 0.049), (0.25, 0.052), (0.5, 0.052), (0.72, 0.049), (0.9, 0.043)): rows.append(('k', f, seam(o)))
    rows.append(('pole', 0, 0.036))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); d = (ph * 180 / math.pi) % 60.0
        return crown_col(p, n, ph, (d < 1.6 or d > 58.4))
    shell('crown', segs, y0, rows, col)
    ico_part('button', (0, TOP + 0.040, 0), (0.034, 0.026, 0.034), btn_col, sub=2)
    yb = 1.088; droop = 0.075; A = 0.285; D = 0.215; d0 = 0.080
    prof = [(0.0, 0.012), (0.5, 0.013), (0.88, 0.012), (1.0, 0.007), (1.0, -0.007), (0.88, -0.012), (0.5, -0.013), (0.0, -0.012)]
    ac = float(B.halfWidth((yb - B.lift) / B.bodyH)); cc = float(B.halfDepth((yb - B.lift) / B.bodyH))
    def vp(i, j):
        s_, h = prof[j]; t = 2 * math.pi * i / 20
        x = A * s_ * math.cos(t); dd = d0 + D * s_ * math.sin(t)
        zf = cc * math.sqrt(max(0, 1 - min(1, (x / ac)) ** 2)) + 0.030
        return np.array([x, yb + h - math.sin(droop) * dd - 0.55 * x * x, zf + math.cos(droop) * dd])
    grid_surface('visor', vp, 20, len(prof), lambda p, n: top_col(p, n) if n[1] > -0.5 else under_col, hint=lambda p: (p - np.array([0, yb - 0.02, 0.5])))
    return y0

def _panel_surf(phc_deg, yc=1.178, R=0.34):
    phc = math.radians(phc_deg)
    def surf(px, py, off):
        e = B.egg_point(yc + py, phc - px / R); return e + egg_n(e) * off
    return surf

def _sweep_path(name, path2d, surf, ht, hv, off, colr):
    pts = [surf(px, py, off) for px, py in path2d]
    I5.sweep(name, pts, lambda p: egg_n(p), hv, ht, colr, e=3.0, sides=6, cap=True)

def _side_frame(phi_deg, ys):
    """Frame on the side of the cap crown: (centre on the surface, x along the surface toward the FRONT of the head, y up, outward normal)."""
    e = B.egg_point(ys, math.radians(phi_deg)); nn = egg_n(e); xx, yy, n2 = axes(nn)
    if float(np.dot(xx, np.array([0, 0, 1.0]))) < 0: xx = -xx
    return e + nn * 0.046, xx, yy, n2

# ---------- D1. MARYLAND CAP: a clean charcoal cap with raised gold MD and the flag only as subtle accents
def md_cap(**k):
    reset()
    CHAR = hx('#2B2B31'); CHAR_HI = hx('#3B3B44'); GOLDM = hx('#E6B422'); REDM = hx('#C8102E'); WHT = hx('#F6F2E8'); BLK = hx('#16161A')
    def crown(p, n, ph, seam_):
        return _shade(mix(CHAR, CHAR_HI, 0.6) if seam_ else CHAR, n, 0.10, 0.20)
    _cap_core(crown, GOLDM, lambda p, n: _shade(CHAR, n, 0.08, 0.14), deep(GOLDM, 0.10), segs=26)
    # raised gold block letters MD on the front panel, over a flag-red outline
    surf = _panel_surf(90.0)
    h2 = 0.056; w = 0.046
    m_path = [(-0.150, -h2), (-0.150, h2), (-0.105, -0.002), (-0.060, h2), (-0.060, -h2)]
    Dx = 0.020
    d_path = [(Dx, -h2), (Dx, 0.0), (Dx, h2)] + [(Dx + 0.062 * math.sin(t), h2 * math.cos(t)) for t in np.linspace(0.30, math.pi - 0.30, 6)] + [(Dx, -h2)]
    gl = lambda p, n: mix(deep(GOLDM, 0.12), tint(GOLDM, 0.25), 0.4 + 0.5 * max(0.0, n[1] * 0.5 + n[2] * 0.5))
    for nm, path in (('M', m_path), ('D', d_path)):
        _sweep_path(nm + 'r', path, surf, 0.026, 0.008, 0.043, REDM)
        _sweep_path(nm + 'g', path, surf, 0.017, 0.014, 0.046, gl)
    # accent 1: a small quartered Maryland-flag patch on the side (Calvert black and gold, Crossland red and white)
    c, xx, yy, n2 = _side_frame(22.0, 1.155)
    def put(poly, thick, off, colr, name):
        slab_part(name, poly, thick, colr, lambda px, py, pz: tuple(c + xx * px + yy * py + n2 * (pz + off)), cuts=0, sharp=40)
    def sq(x0, y0_, x1, y1): return [(x0, y0_), (x1, y0_), (x1, y1), (x0, y1)]
    q = 0.056; g = 0.003
    qs = {'tl': (-q - g, g, -g, q + g), 'tr': (g, g, q + g, q + g), 'bl': (-q - g, -q - g, -g, -g), 'br': (g, -q - g, q + g, -g)}
    put(sq(-q - 0.008, -q - 0.008, q + 0.008, q + 0.008), 0.006, 0.0, WHT, 'frame')
    put(sq(*qs['tl']), 0.008, 0.004, BLK, 'q1'); put(sq(*qs['tr']), 0.008, 0.004, WHT, 'q2')
    put(sq(*qs['bl']), 0.008, 0.004, REDM, 'q3'); put(sq(*qs['br']), 0.008, 0.004, GOLDM, 'q4')
    for bi, bx in enumerate((-0.049, -0.027, -0.005)):            # gold paly bars on the black quarter
        put(sq(bx, 0.010, bx + 0.012, 0.050), 0.005, 0.012, GOLDM, 'bar%d' % bi)
    cx, cy = 0.0 + 0.030, 0.030                                    # red cross on the white quarter
    put(sq(cx - 0.024, cy - 0.006, cx + 0.024, cy + 0.006), 0.005, 0.012, REDM, 'xa'); put(sq(cx - 0.006, cy - 0.024, cx + 0.006, cy + 0.024), 0.005, 0.012, REDM, 'xb')
    cx, cy = -0.030, -0.030                                        # white cross on the red quarter
    put(sq(cx - 0.024, cy - 0.006, cx + 0.024, cy + 0.006), 0.005, 0.012, WHT, 'xc'); put(sq(cx - 0.006, cy - 0.024, cx + 0.006, cy + 0.024), 0.005, 0.012, WHT, 'xd')
    for bi, bx in enumerate((0.012, 0.026, 0.040)):                # black bars on the gold quarter
        put(sq(bx, -0.050, bx + 0.008, -0.010), 0.005, 0.012, BLK, 'kb%d' % bi)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('visor',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sporty'], price=65, title='Maryland cap', batch=5, fit_shift=round(sh, 4),
                desc='Structured charcoal six-panel cap worn forwards: a gold button, raised gold block letters MD on a red outline on the front panel, a gold-edged red under-brim, and the Maryland flag used only as a small quartered patch on the side (black and gold paly, red and white bottony crosses). Plain letters and the public-domain flag pattern only, no team logo.')

# ---------- D2. VIRGINIA CAP: royal blue with raised VA and a red cardinal patch
def va_cap(**k):
    reset()
    ROY = hx('#1D3F94'); ROY_HI = hx('#2F5BB8'); NAVY2 = hx('#12295F'); WHT = hx('#F6F2E8'); CARD = hx('#D2202C'); CARD_LO = hx('#9E1520'); BEAK = hx('#F29A2E')
    def crown(p, n, ph, seam_):
        return _shade(mix(ROY, ROY_HI, 0.6) if seam_ else ROY, n, 0.10, 0.20)
    _cap_core(crown, WHT, lambda p, n: _shade(NAVY2, n, 0.08, 0.14), deep(WHT, 0.08), segs=26)
    surf = _panel_surf(90.0)
    h2 = 0.056
    v_path = [(-0.115, h2), (-0.058, -h2), (-0.001, h2)]
    Ax = 0.062
    a_path = [(Ax - 0.058, -h2), (Ax, h2), (Ax + 0.058, -h2)]
    a_bar = [(Ax - 0.030, -0.018), (Ax + 0.030, -0.018)]
    wl = lambda p, n: mix(deep(WHT, 0.08), WHT, 0.5 + 0.5 * max(0.0, n[1] * 0.5 + n[2] * 0.5))
    for nm, path in (('V', v_path), ('A', a_path), ('Ab', a_bar)):
        _sweep_path(nm + 'o', path, surf, 0.027, 0.008, 0.043, NAVY2)
        _sweep_path(nm + 'w', path, surf, 0.018, 0.014, 0.046, wl)
    # red cardinal on a cream patch on the side (the bird faces the front of the head)
    c, xx, yy, n2 = _side_frame(22.0, 1.158)
    def put(poly, thick, off, colr, name):
        slab_part(name, poly, thick, colr, lambda px, py, pz: tuple(c + xx * px + yy * py + n2 * (pz + off)), cuts=0, sharp=40)
    patch = lib.poly_pts_rounded([(-0.075, -0.062), (0.075, -0.062), (0.075, 0.062), (-0.075, 0.062)], 0.020, arc=1)
    put(patch, 0.007, 0.0, WHT, 'patch')
    def ell(cx, cy, rx, ry, n=10): return [(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n)) for i in range(n)]
    put(ell(-0.004, -0.010, 0.040, 0.030), 0.008, 0.007, CARD, 'body')
    put(ell(0.034, 0.024, 0.024, 0.024, 8), 0.008, 0.007, CARD, 'head')
    put([(0.016, 0.040), (0.040, 0.046), (0.000, 0.080)], 0.008, 0.007, CARD, 'crest')
    put([(-0.030, -0.004), (-0.030, -0.026), (-0.076, -0.050), (-0.070, -0.034)], 0.008, 0.007, CARD_LO, 'tail')
    put([(0.054, 0.034), (0.054, 0.018), (0.076, 0.026)], 0.009, 0.007, BEAK, 'beak')
    put(ell(0.040, 0.030, 0.0065, 0.0065, 6), 0.010, 0.007, hx('#1A1A1A'), 'eye')
    put([(-0.012, -0.036), (0.004, -0.036), (0.004, -0.048), (-0.012, -0.048)], 0.006, 0.007, hx('#6B4A2B'), 'leg')
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('visor',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sporty'], price=65, title='Virginia cap', batch=5, fit_shift=round(sh, 4),
                desc='Structured royal-blue six-panel cap worn forwards: a white button, raised white block letters VA on a navy outline on the front panel, and a red cardinal (the state bird) on a cream side patch. Plain letters and a bird only, no seal or team logo.')


# ============================ BATCH E: MARYLAND FLAG CAPE (the DMV pack) ====================================
from items2_other import BACK_ANCHOR

def cell_sheet(name, fn, nu, nv, thick, cellcol, in_col, rim_col, sharp=60):
    """Like thick_sheet, but every OUTER cell has its own four vertices and one flat colour (cellcol(centre)), so a pattern woven into the cloth stays crisp: no blur between cells.
    Built directly as a vertex / triangle list (a lone quad has no winding to recalculate): outer cells wound like thick_sheet's, the lining and the rim reversed, then oriented outward as a whole."""
    G = [[fn(i, j) for i in range(nu)] for j in range(nv)]
    P = []; C = []; F = []
    def V(p, col): P.append(tuple(map(float, p))); C.append(col); return len(P) - 1
    inner = [[None] * nu for _ in range(nv)]; outer = {}
    for j in range(nv):
        for i in range(nu):
            p, n = G[j][i]; n = np.array(n, float); n /= np.linalg.norm(n)
            inner[j][i] = V(np.array(p) - n * thick, in_col)
            if i in (0, nu - 1) or j in (0, nv - 1): outer[(j, i)] = V(p, rim_col)
    def quad(a, b, c, d): F.extend([(a, b, c), (a, c, d)])
    for j in range(nv - 1):
        for i in range(nu - 1):
            cs = [np.array(G[j][i][0]), np.array(G[j][i + 1][0]), np.array(G[j + 1][i + 1][0]), np.array(G[j + 1][i][0])]
            ctr = sum(cs) / 4.0; col = cellcol(ctr)
            quad(*[V(c, col) for c in cs])
            quad(inner[j + 1][i], inner[j + 1][i + 1], inner[j][i + 1], inner[j][i])
    for i in range(nu - 1):
        quad(outer[(0, i)], outer[(0, i + 1)], inner[0][i + 1], inner[0][i])
        quad(inner[nv - 1][i], inner[nv - 1][i + 1], outer[(nv - 1, i + 1)], outer[(nv - 1, i)])
    for j in range(nv - 1):
        quad(inner[j][0], inner[j + 1][0], outer[(j + 1, 0)], outer[(j, 0)])
        quad(outer[(j, nu - 1)], outer[(j + 1, nu - 1)], inner[j + 1][nu - 1], inner[j][nu - 1])
    return add_part(name, P, F, C, hint=lambda p: np.array([p[0], 0.0, p[2]]))

def cape_md(pip=False, **k):
    """The hero cape's exact surface (same envelope, so its wing / spike / tail rules apply by alias) with the Maryland flag woven in: Calvert (gold and black paly with a
    counterchanged bend) and Crossland (red and white bottony cross) quarters; a gold rolled collar and round gold clasps. pip=True: two half-capes with a slot over Pip's tail root."""
    reset()
    nv = 11; y_top = 0.68; y_bot = 0.16
    BLK = hx('#17171C'); GLD = hx('#EDB91F'); RED = hx('#C8102E'); WHT = hx('#F4EFE4'); LINE = hx('#2A2A32')
    panels = [(200.0, 238.0, 11), (302.0, 340.0, 11)] if pip else [(200.0, 340.0, 25)]
    def flag(ph_deg, y):
        fu = 1.0 - (ph_deg - 200.0) / 140.0          # viewed from behind the hoist (left) side is the larger azimuth
        v = (y_top - y) / (y_top - y_bot)
        fu = min(1.0, max(0.0, fu)); v = min(1.0, max(0.0, v))
        left = fu < 0.5; top = v < 0.5
        a = (fu if left else fu - 0.5) * 2.0; b = (v if top else v - 0.5) * 2.0          # position inside the quarter, 0..1
        calvert = (left and top) or (not left and not top)
        if calvert:
            stripe = int(math.floor(a * 6.0)) % 2
            bend = abs(a - (1.0 - b)) < 0.14
            gold = (stripe == 0) != bend
            return GLD if gold else BLK
        cross = abs(a - 0.5) < 0.10 or abs(b - 0.5) < 0.12
        red_field = left != top                       # quarter 2 (top right) white field, quarter 3 (bottom left) red field
        field = RED if red_field else WHT
        return (WHT if red_field else RED) if cross else field
    def cellcol(c):
        ph = (math.degrees(math.atan2(c[2], c[0])) + 360.0) % 360.0
        col = flag(ph, c[1])
        if c[1] < 0.20: col = mix(col, GLD, 0.6)          # a thin gold hem
        return _shade(col, (0, 1, 0), 0.10, 0.12, 0.25)
    def surf(u, v, a0, a1):
        phi = math.radians(a0 + (a1 - a0) * u)
        fold = 0.018 * math.sin(math.pi * (u * (1 if pip else 5.0) + 0.6)) * v ** 1.2
        y = y_top + (y_bot - y_top) * v - 0.030 * v ** 3 * math.cos(math.pi * (u * 4)) - 0.012 * v * abs(math.sin(math.pi * u * 2.5))
        off = 0.040 + 0.215 * v ** 1.5 + fold
        base = B.egg_point(y, phi); h = hdir(base); p = base + h * off
        n = h + np.array([0, 0.15 * v, 0]); return p, n
    for pi_, (a0, a1, nu) in enumerate(panels):
        cell_sheet('panel%d' % pi_, lambda i, j, a0=a0, a1=a1, nu=nu: surf(i / (nu - 1), j / (nv - 1), a0, a1), nu, nv, 0.024, cellcol, BLK, LINE)
    pts = []
    for i in range(12):
        phi = math.radians(200 + 140 * i / 11); base = B.egg_point(y_top + 0.004, phi); pts.append(base + hdir(base) * 0.046)
    tube_curve('collar', pts, 0.034, 6, lambda p, nn: mix(deep(GLD, 0.14), tint(GLD, 0.12), 0.5 + 0.5 * nn[1]), cap=True, flat=0.9)
    for ph in (340, 200):
        base = B.egg_point(y_top + 0.004, math.radians(ph)); c = base + hdir(base) * 0.064
        bead('clasp%d' % ph, c, (0.046, 0.046, 0.038), lambda p, nn: mix(deep(GLD, 0.10), tint(GLD, 0.28), 0.5 + 0.5 * nn[1]), segs=8)
    return dict(anchor='back', slot='body', tags=['cool', 'sparkly'], price=80, title='Maryland flag cape', batch=5,
                desc="A short cape with the Maryland flag woven into its back: gold-and-black paly quarters with a counterchanged bend (Calvert) and red-and-white bottony-cross quarters (Crossland), a black lining, a thin gold hem, a gold rolled collar and round gold clasps. The hero cape's surface and envelope (hem y~0.16), nothing on the front. Pip's variant is split into two halves over his tail root.")


# ============================ BATCH F (2026-12-02): camo bucket hat, ski goggles pushed up, nerd glasses ===========
CAMO_OLIVE = hx('#5E6B3B'); CAMO_TAN = hx('#B79F6C'); CAMO_BROWN = hx('#4B3625'); CAMO_DARK = hx('#2B331F'); CAMO_BAND = hx('#3A4426')
def _camo(p):
    x, y, z = float(p[0]), float(p[1]), float(p[2])
    v1 = math.sin(15.0 * x + 7.0 * y + 3.5 * z) + 0.8 * math.sin(11.0 * z - 9.0 * y + 5.0 * x + 1.0)
    v2 = math.sin(10.0 * x - 14.0 * z + 8.0 * y + 1.7) + 0.7 * math.sin(17.0 * y + 7.0 * x - 5.0 * z)
    v3 = math.sin(18.0 * x + 12.0 * z - 7.0 * y + 0.4) + 0.6 * math.sin(8.0 * x - 15.0 * y + 10.0 * z)
    c = CAMO_OLIVE
    if v1 > 0.45: c = CAMO_TAN
    if v2 > 0.55: c = CAMO_BROWN
    if v3 > 0.80: c = CAMO_DARK
    return c

# ---------- F1. CAMO BUCKET HAT (the Navy bucket hat's shape and fit, woodland camo)
def bucket_camo(**k):
    reset(); segs = 32
    y0 = lambda phi: 1.070 + 0.030 * math.sin(phi)
    rows = [('a', 0.012, 0.012), ('a', 0.000, 0.034), ('a', 0.026, 0.050), ('a', 0.085, 0.056)]
    for f, o in ((0.0, 0.060), (0.2, 0.062), (0.45, 0.061), (0.7, 0.058), (0.9, 0.052)): rows.append(('k', f, o, 0.025 * f ** 1.3))
    rows.append(('pole', 0, 0.060))
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        c = CAMO_BAND if 0.020 < dy < 0.058 else _camo(p)
        return _shade(c, n, 0.12, 0.12, 0.35)
    shell('crown', segs, y0, rows, col)
    loop = [(0.030, 0.014), (0.090, -0.008), (0.150, -0.046), (0.166, -0.070), (0.156, -0.082), (0.090, -0.032), (0.030, -0.006)]
    def lf(phi):
        d = 0.010 * max(0.0, math.sin(phi))
        return [eloop(y0(phi), phi, h, v - d * (h / 0.166)) for h, v in loop]
    torus('brim', segs, lf, lambda p, n: _shade(_camo(p), n, 0.14, 0.12, 0.3), sharp=58)
    for nm, hh in (('st1', 0.125),):
        v_ = {0.125: -0.033}[hh]
        pts = [eloop(y0(2 * math.pi * i / 32), 2 * math.pi * i / 32, hh, v_ + 0.006 - 0.010 * max(0.0, math.sin(2 * math.pi * i / 32)) * (hh / 0.166)) for i in range(33)]
        tube_curve(nm, pts, 0.0042, 3, CAMO_BAND, cap=False)
    for ph in (0.0, math.pi):
        e = B.egg_point(y0(ph) + 0.100, ph); n = egg_n(e)
        ico_part('eyelet%d' % int(ph), tuple(e + n * 0.060), (0.013, 0.013, 0.010), hx('#C9C2A0'), sub=1, rot=basis_to(n).tolist())
    sh = autofit(0.004, 0.002, (0, 1, 0))
    return dict(anchor='head_top', slot='head', tags=['cool', 'sporty'], price=55, title='Camo bucket hat', batch=5, fit_shift=round(sh, 4),
                desc='Woodland-camo bucket hat in the Navy bucket hat shape: bold olive, tan, brown and dark-green blobs on a soft crown with a thin olive band, a wide down-sloping brim with two rows of olive stitching and two side eyelets. Lowest brim edge ~1.0, above the brows.')

# ---------- F2. SKI GOGGLES, PUSHED UP ON THE HEAD
def ski_goggles(**k):
    reset()
    SB = hx('#1F2430'); SB_HI = hx('#3A4256'); FOAM = hx('#2B3040'); ACC = hx('#F25C3B'); STRAP = hx('#252B38')
    # the elastic strap round the head, riding a tilted band over the brow (it holds the goggles up on the forehead)
    ys = lambda phi: 1.082 + 0.030 * math.sin(phi)
    nb = 30
    pts = []
    for i in range(nb + 1):
        phi = 2 * math.pi * i / nb; e = B.egg_point(ys(phi), phi); pts.append(e + egg_n(e) * 0.028)
    tube_curve('strap', pts, 0.030, 4, lambda p, n: _shade(STRAP, n, 0.1, 0.18), cap=False, flat=0.55)
    # accent stripes on the strap sides
    for ph0 in (0.45, math.pi - 0.45):
        sp = [B.egg_point(ys(ph0 + t) + 0.0, ph0 + t) for t in np.linspace(-0.09, 0.09, 4)]
        tube_curve('acc%d' % int(ph0 * 100), [q + egg_n(q) * 0.0345 for q in sp], 0.006, 4, ACC, cap=True)
    # the goggle body: a curved, thick rounded-rectangle shell on the forehead (foam + frame), a mirrored lens in front, a nose bridge cut-out
    centre = math.pi / 2; half = math.radians(44)
    def lo(u): return 1.058 + 0.040 * abs(u) ** 3 + 0.020 * math.exp(-(u / 0.18) ** 2)
    def hi(u): return 1.176 - 0.036 * abs(u) ** 3
    def gfn(i, j, ni, nj, off, shrink=1.0):
        u = -1 + 2 * i / (ni - 1); v = j / (nj - 1)
        phi = centre - u * half * shrink
        y = lo(u * shrink) + (hi(u * shrink) - lo(u * shrink)) * v
        e = B.egg_point(y, phi); en = egg_n(e)
        bulge = 0.012 * (1 - (2 * v - 1) ** 2) * (1 - 0.5 * abs(u))
        return e + en * (off + bulge), en
    thick_sheet('frame', lambda i, j: gfn(i, j, 17, 5, 0.052), 17, 5, 0.030, lambda p, n: _shade(SB, n, 0.10, 0.20, 0.6), FOAM)
    def lcol(p, n):
        u = p[0] / 0.46; t = min(1.0, max(0.0, (p[1] - 1.06) / 0.12))
        a = mix(hx('#FF7A3D'), hx('#5B7CFF'), min(1.0, max(0.0, 0.5 + 0.55 * u + 0.5 * (t - 0.5))))
        a = mix(a, hx('#FFD25E'), 0.35 * max(0.0, 0.5 - t))
        return mix(a, hx('#BFE9FF'), 0.45 * max(0.0, t - 0.6))
    thick_sheet('lens', lambda i, j: gfn(i, j, 15, 5, 0.066, 0.86), 15, 5, 0.014, lcol, hx('#10131B'))
    # frame rim bars (top and bottom) and the small accent clip at the nose
    for nm, f in (('rimtop', 1.0), ('rimbot', 0.0)):
        rp = []
        for i in range(17):
            u = -1 + 2 * i / 16; phi = centre - u * half
            y = (hi(u) + 0.004) if f > 0.5 else (lo(u) - 0.003)
            e = B.egg_point(y, phi); rp.append(e + egg_n(e) * 0.058)
        tube_curve(nm, rp, 0.0085, 4, lambda p, n: _shade(SB_HI, n, 0.1, 0.22), cap=True)
    for s_ in (-1, 1):
        e = B.egg_point(1.118, centre - s_ * half); en = egg_n(e)
        ico_part('tab%+d' % s_, tuple(e + en * 0.050), (0.026, 0.040, 0.020), ACC, sub=1, rot=basis_to(en).tolist())
    sh = autofit(0.004, 0.002, (0, 1, 0))
    return dict(anchor='head_top', slot='head', tags=['sporty', 'cool'], price=65, title='Ski goggles', batch=5, fit_shift=round(sh, 4),
                desc='Ski goggles pushed up on the forehead: a dark elastic strap with orange side stripes round the head, a curved thick goggle body of dark foam and frame above the brows (lowest edge y~1.06, brows below) with an orange-to-blue mirrored lens and orange side tabs.')

# ---------- F3. NERD GLASSES
def nerd_glasses(**k):
    reset(); stand = 0.050
    fr = eye_frames(stand, y_off=0.002)
    FRM = hx('#15151B'); FRM_HI = hx('#2D2F3A'); TAPE = hx('#E8E2D0')
    fcol = lambda p, n: mix(deep(FRM, 0.0), FRM_HI, 0.35 * max(0.0, n[1]) + 0.2 * max(0.0, n[2]))
    pts = [(-0.098, -0.060), (0.128, -0.060), (0.128, 0.076), (-0.098, 0.076)]
    def outl(s): return mirror_poly(smooth_poly(pts, 0.016, arc=2), s)
    for s, c, x, y, n in fr:
        pl = outl(s)
        ring_loop('frame%+d' % s, c, x, y, n, pl, lambda px, py: 0.034, 0.022, fcol, n=24, e=2.0, sides=6)
        _glint('shine%+d' % s, c, x, y, n, s, [(0.040, 0.050), (0.082, 0.060), (0.058, 0.014), (0.022, 0.006)], col=hx('#DDEBFF'), z=0.0, mixw=0.6)
    I5.bridge_arc('bridge', stand + 0.004, 0.843, 0.104, 0.0155, fcol, arch=0.012, flat=1.0)
    for s in (-1, 1):
        I5.temple_bar('temple%+d' % s, fr, s, 0.862, fcol, hv=0.024, ht=0.012, off=0.019, dx=0.132)
    # a strip of tape wrapped round the bridge
    c0 = B.front_surface(0.0, 0.846); n0 = full_n(c0); xx, yy, nn0 = axes(n0)
    base = c0 + n0 * (stand + 0.014)
    for kk, (dx, ang) in enumerate(((-0.004, 0.0), (0.012, 0.0))):
        q = [(-0.026, -0.016), (0.026, -0.016), (0.026, 0.016), (-0.026, 0.016)]
        slab_part('tape%d' % kk, q, 0.006, TAPE, lambda px, py, pz, dx=dx, ang=ang: tuple(base + xx * (px + dx * 0.0) + yy * (py + (0.006 if kk else -0.004)) + nn0 * (pz - 0.004)), cuts=0, sharp=30)
    _check_mouth('nerd')
    return dict(anchor='face', slot='face', tags=['cool', 'cute'], price=45, title='Nerd glasses', batch=5,
                desc='Thick rectangular black-frame glasses with softly rounded corners, a taped bridge, a pale glint on each clear lens (frames only, so the eyes stay readable) and temples that wrap back along the head. Bottom edge y>=0.76.')

NEW = ('star_bangle', 'cap_baker', 'aviators_gold', 'watch_sport', 'headphones_studio', 'retro_round', 'shield_shades', 'cat_pastel', 'pixel_shades', 'heart_gloss', 'heart_boppers', 'heart_bracelet', 'bucket_navy', 'snapback_dc', 'porkpie_camel', 'beanie_chunky', 'boater_straw', 'bowler_hat', 'laurel_gold', 'beanie_earflap', 'md_cap', 'va_cap', 'cape_md', 'bucket_camo', 'ski_goggles', 'nerd_glasses')
REG = [
    ('star_bangle', star_bangle, dict(), tuple(float(v) for v in B_)),
    ('cap_baker', cap_baker, dict(), (0.0, TOP, 0.0)),
    ('aviators_gold', aviators_gold, dict(), I5.FA),
    ('watch_sport', watch_sport, dict(), tuple(float(v) for v in B_)),
    ('headphones_studio', headphones_studio, dict(), (0.0, TOP, 0.0)),
    ('retro_round', retro_round, dict(), I5.FA),
    ('shield_shades', shield_shades, dict(), I5.FA),
    ('cat_pastel', cat_pastel, dict(), I5.FA),
    ('pixel_shades', pixel_shades, dict(), I5.FA),
    ('heart_gloss', heart_gloss, dict(), I5.FA),
    ('heart_boppers', heart_boppers, dict(), (0.0, TOP, 0.0)),
    ('heart_bracelet', heart_bracelet, dict(), tuple(float(v) for v in B_)),
    ('bucket_navy', bucket_navy, dict(), (0.0, TOP, 0.0)),
    ('snapback_dc', snapback_dc, dict(), (0.0, TOP, 0.0)),
    ('porkpie_camel', porkpie_camel, dict(), (0.0, TOP, 0.0)),
    ('beanie_chunky', beanie_chunky, dict(), (0.0, TOP, 0.0)),
    ('boater_straw', boater_straw, dict(), (0.0, TOP, 0.0)),
    ('bowler_hat', bowler_hat, dict(), (0.0, TOP, 0.0)),
    ('laurel_gold', laurel_gold, dict(), (0.0, TOP, 0.0)),
    ('beanie_earflap', beanie_earflap, dict(), (0.0, TOP, 0.0)),
    ('md_cap', md_cap, dict(), (0.0, TOP, 0.0)),
    ('va_cap', va_cap, dict(), (0.0, TOP, 0.0)),
    ('cape_md', cape_md, dict(), BACK_ANCHOR),
    ('bucket_camo', bucket_camo, dict(), (0.0, TOP, 0.0)),
    ('ski_goggles', ski_goggles, dict(), (0.0, TOP, 0.0)),
    ('nerd_glasses', nerd_glasses, dict(), I5.FA),
]
VARIANTS = [('cape_md_pip', cape_md, dict(pip=True), BACK_ANCHOR)]
