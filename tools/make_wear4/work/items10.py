"""Clothing pack 2, PILOT (2026-12-02): three pieces that prove the pipeline and the fit on every head / body feature before the other twelve are made.
  halo_gold      (head, open)   a soft glowing gold ring floating above the head top; never touches the head, the ears, the spines or the leaf; Moss's antennas pass up through its middle
  star_bangle    (hands, wrist) a chunky gold bangle with three little star charms (arm-local frame, mirrored for the other arm, like the wristbands)
  sailor_collar  (neck, front)  a flat navy sailor collar with two white stripes and a small red bow, lying on the chest and shoulders in FRONT only (no back flap: the Teddy pom and the wings stay clear)
Built like the batch-4 pieces: kit5 / wl helpers, vertex colours only, bevelled (rounded profiles), all pieces under 1.5k triangles."""
from kit5 import *
import items_other as IO
from items_other import axes, B_, GLOVE_FRAME
from items2_head import torus, eloop, hdir
import items2_other as I2O

GOLD2 = hx('#E8AE2E'); GOLD_HI = hx('#FFD25E'); GOLD_LO = hx('#B97A18')
NAVY2 = hx('#1E2C5E'); WHITE2 = hx('#F8F4EA'); RED2 = hx('#D8403F')

# ============================ SPARKLY HALO ====================================
HALO_Y, HALO_RX, HALO_RZ, HALO_TILT = 1.55, 0.53, 0.42, 0.12      # centre height, half widths (x, z), the front sits TILT x z lower (reads as a ring from the room camera)
HALO_TUBE = (0.034, 0.024)                                          # tube half size (radial, vertical)

def halo(**k):
    reset(); segs = 40; sides = 8
    def ring_pt(psi, h, v):
        """a point of the tube: ring angle psi, h out along the ring's radial direction, v up."""
        cx, cz = math.cos(psi), math.sin(psi)
        r = np.array([HALO_RX * cx, 0, HALO_RZ * cz]); nrm = np.array([cx / HALO_RX, 0, cz / HALO_RZ]); nrm /= np.linalg.norm(nrm)
        p = r + nrm * h
        return np.array([p[0], HALO_Y - p[2] * HALO_TILT + v, p[2]])
    def loop(psi):
        out = []
        for i in range(sides):
            a = 2 * math.pi * i / sides
            out.append(ring_pt(psi, HALO_TUBE[0] * math.cos(a), HALO_TUBE[1] * math.sin(a)))
        return out
    def col(p, n):
        # warm deep gold at the underside / outer rim, pale glowing gold on top and the inside
        t = 0.5 + 0.5 * n[1]
        return mix(GOLD_LO, GOLD_HI, 0.15 + 0.85 * t)
    torus('ring', segs, loop, col, sharp=60)
    # three little twinkles drifting outside the ring (flat four-point stars, facing the front)
    def twinkle(name, psi, R, dh, dv, thick=0.012):
        cx, cz = math.cos(psi), math.sin(psi)
        c = ring_pt(psi, HALO_TUBE[0] + dh, dv)
        poly = star_poly(R, R * 0.30, n=4, rad=0.006)
        slab_part(name, poly, thick, lambda p, n: mix(GOLD2, GOLD_HI, 0.55 + 0.45 * max(0, n[2])), lambda px, py, pz: (c[0] + px, c[1] + py, c[2] + pz - thick / 2), cuts=0, sharp=35)
    twinkle('twinkle1', math.radians(18), 0.050, 0.060, 0.075)
    twinkle('twinkle2', math.radians(158), 0.036, 0.055, 0.060)
    twinkle('twinkle3', math.radians(212), 0.028, 0.050, 0.050)
    return dict(anchor='head_top', slot='head', tags=['sparkly', 'sweet'], price=65, title='Sparkly halo', emit=0.30, batch=5,
                desc='A soft glowing gold ring (tube 3.4 x 2.4 cm half size) floating about 17 cm above the head top: ellipse 0.53 x 0.42, centre y 1.55, front 6.9 degrees lower. Open: never covers the head cap (crownEnclosing false), so Teddy / Panda ears stay out; Moss\'s antennas rise through the middle; with three little four-point twinkles. Glows through the emissive ao.')

# ============================ STAR BANGLE =====================================
def star_bangle(**k):
    reset(); segs = 32; sq = 0.90
    # profile (rho, y): chunky 8 mm... 17 mm wall, rounded corners, a shallow groove round the middle of the outer face
    prof = [(0.098, 0.026), (0.104, 0.021), (0.114, 0.021), (0.121, 0.028), (0.123, 0.040), (0.123, 0.052), (0.1215, 0.057), (0.123, 0.062), (0.123, 0.074), (0.121, 0.092), (0.114, 0.099), (0.104, 0.099), (0.098, 0.094), (0.098, 0.026)][:-1]
    def lf(phi): return [np.array([r * math.cos(phi), y, r * math.sin(phi) * sq]) for r, y in prof]
    def col(p, n):
        a = math.atan2(p[2] / sq, p[0]); y = p[1]
        t = 0.5 + 0.5 * n[1]
        c = mix(GOLD_LO, GOLD2, 0.55 + 0.45 * t)
        return mix(c, GOLD_HI, 0.35 * max(0, math.cos(a - 0.5)) * max(0, 1 - abs(y - 0.07) / 0.04))
    torus('band', segs, lf, col, sharp=60)
    # three star charms standing on the outer face (outward = +x, the front, and 70 degrees round the back), flat stars with a rounded edge
    for nm, th, R in (('star0', math.radians(8), 0.044), ('star1', math.radians(62), 0.040), ('star2', math.radians(116), 0.036)):
        poly = star_poly(R, R * 0.46, n=5, rad=0.006)
        cs, sn = math.cos(th), math.sin(th)
        t_ = np.array([-sn, 0, cs]); n_ = np.array([cs, 0, sn]); thick = 0.022
        def xf(px, py, pz, t_=t_, n_=n_, thick=thick):
            q = np.array([0, 0.0735, 0]) + t_ * px + np.array([0, 1, 0]) * py + n_ * (0.118 + pz)
            return (q[0], q[1], q[2] * sq)
        slab_part(nm, poly, thick, lambda p, n: mix(GOLD2, GOLD_HI, 0.45 + 0.55 * max(0.0, n[0] * 0.5 + 0.5)), xf, cuts=0, sharp=35)
    return dict(anchor='wrist', slot='hands', tags=['sparkly', 'cool'], price=45, title='Star bangle', batch=5,
                desc='Chunky gold bangle (inner radius 0.098, wall 2.5 cm, width 7.8 cm, local y 0.021..0.099) with a groove round the middle and three raised star charms on the outer face (8, 62 and 116 degrees round from the outward side: outward and across the front). Authored for the +x arm in arm-local frame at the drawn size; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)

# ============================ SAILOR COLLAR ===================================
def sailor_collar(**k):
    reset()
    nx, nv = 15, 5
    X1 = 0.41
    def y_low(x): return 0.265 + 0.215 * (x / X1) ** 2.2             # the outer lower edge: lowest at the middle, rising to the shoulder
    def y_up(x):
        # the inner edge: a V that opens from the apex (0, 0.345) to the neck line at |x| = 0.16, then follows the neck line out over the shoulder
        if x < 0.16: return 0.345 + (0.505 - 0.345) * (x / 0.16)
        return 0.505 + 0.030 * (x - 0.16) / (X1 - 0.16)
    def pt(s, off=0.026):
        def f(i, j):
            x = s * X1 * i / (nx - 1); ax = abs(x)
            y = y_low(ax) + (y_up(ax) - y_low(ax)) * j / (nv - 1)
            p, n = body_pt(x, y, off); return p
        return f
    for s in (-1, 1):
        grid_surface('cloth%+d' % s, pt(s), nx, nv, lambda p, n: mix(deep(NAVY2, 0.10), tint(NAVY2, 0.10), 0.5 + 0.5 * n[1] * 0.6), closed_u=False, hint=lambda p: full_n(p))
        # two white stripes running along the outer edge (a wide one and a fine one inside it), standing 4 mm proud of the cloth
        for k_, (f0, f1, off) in enumerate(((0.16, 0.30, 0.031), (0.52, 0.60, 0.031))):
            def sf(i, j, s=s, f0=f0, f1=f1, off=off):
                x = s * X1 * 0.97 * i / (nx - 1); ax = abs(x)
                y = y_low(ax) + (y_up(ax) - y_low(ax)) * (f0 + (f1 - f0) * j / 2.0)
                p, n = body_pt(x, y, off); return p
            grid_surface('stripe%+d_%d' % (s, k_), sf, nx, 3, WHITE2, closed_u=False, hint=lambda p: full_n(p))
    # the small red bow at the apex of the V: two rounded wings, a knot and two stubby ends, flat on the chest
    c = B.front_surface(0, 0.335); x, y, n = axes(full_n(c)); ctr = c + n * 0.034
    outline = lib.poly_pts_rounded([(0.012, 0.0), (0.082, 0.050), (0.082, -0.050)], 0.018, arc=4)
    for s in (-1, 1):
        def xf(px, py, pz, s=s):
            bulge = 0.022 * math.sin(math.pi * min(1, max(0, px / 0.082))) * (1 - abs(py) / 0.06) ** 0.5 if abs(py) < 0.06 else 0
            return tuple(ctr + x * (s * px) + y * py + n * (pz + bulge - 0.004))
        slab_part('bow%+d' % s, outline, 0.012, lambda p, nn: mix(RED2, tint(RED2, 0.25), 0.5 + 0.5 * max(0, nn[2]) * 0.8), xf, cuts=1, sharp=40)
    ico_part('knot', tuple(ctr + n * 0.010), (0.024, 0.026, 0.022), deep(RED2, 0.2), sub=2, rot=np.stack([x, y, n], 1).tolist())
    return dict(anchor='neck', slot='neck', tags=['cool', 'cute'], price=50, title='Sailor collar', batch=5,
                desc='Flat navy sailor collar with two white stripes along the outer edge and a small red bow, lying on the chest and over the shoulders in FRONT only (|x| <= 0.43, y 0.265..0.535, 2.6 cm off the skin): no back flap, so the Teddy pom, Pip\'s tail and the wings stay clear. The V opens from the bow at (0, 0.345); the neck line stays below the mouth keep-out.')

NEW = ('halo_gold', 'star_bangle', 'sailor_collar')
REG = [
    ('halo_gold', halo, dict(), H),
    ('star_bangle', star_bangle, dict(), tuple(float(v) for v in B_)),
    ('sailor_collar', sailor_collar, dict(), IO.NECK_ANCHOR),
]
VARIANTS = []
