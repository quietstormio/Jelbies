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

# ============================ SAILOR COLLAR ===================================
CLOTH_W = hx('#F6F2E8')
def sailor_collar(**k):
    """Broad square sailor collar: a cream-white panel over each shoulder (front to the side of the shoulder), navy stripes along its flat outer edge, a navy trim along the V, a small red bow at the V.
    The neck line is below the mouth (y <= 0.51), the outer edge is nearly flat at y 0.255 (a square collar), rising only at the very corner."""
    reset()
    nu, nv = 16, 6
    PHI0, PHI1 = 90.0, 44.0                                   # from the centre line (front) round toward the side of the shoulder (degrees, 90 = straight ahead)
    def edges(t):
        """inner (neck / V) and outer edge heights at progress t (0 = centre line, 1 = the shoulder corner)."""
        phi = math.radians(PHI0 + (PHI1 - PHI0) * t)
        x = abs(B.egg_point(0.45, phi)[0])
        if x < 0.17: y_in = 0.300 + (0.505 - 0.300) * (x / 0.17)
        else: y_in = 0.505 + 0.040 * (x - 0.17) / 0.30
        y_out = 0.255 + 0.150 * max(0.0, (t - 0.72) / 0.28) ** 2
        return y_in, y_out
    def pt(s, f0=0.0, f1=1.0, off=0.026):
        def f(i, j):
            t = i / (nu - 1); y_in, y_out = edges(t)
            fr = f0 + (f1 - f0) * j / (nv - 1)
            y = y_out + (y_in - y_out) * fr
            phi = math.radians(PHI0 + (PHI1 - PHI0) * t)
            p, n = surface_at(y, math.pi - phi if s < 0 else phi, off=off, arms=False)
            return p
        return f
    for s in (-1, 1):
        cp = grid_surface('cloth%+d' % s, pt(s), nu, nv, lambda p, n: mix(deep(CLOTH_W, 0.03), tint(CLOTH_W, 0.06), 0.5 + 0.5 * n[1] * 0.5), closed_u=False, hint=lambda p: egg_n(p))
        cp['AO'] = [1.30] * len(cp['P'])          # (a little self-light: white cloth lit only by the room ambient read as dull beige)
        # navy stripes along the outer edge (a broad one and a fine one) and a navy trim along the V / neck edge, each standing 4 mm proud of the cloth
        for k_, (f0, f1) in enumerate(((0.05, 0.24), (0.33, 0.43), (0.90, 0.985))):
            sp = grid_surface('stripe%+d_%d' % (s, k_), pt(s, f0, f1, 0.031), nu, 3, NAVY2, closed_u=False, hint=lambda p: egg_n(p))
            sp['AO'] = [1.10] * len(sp['P'])
    c = B.front_surface(0, 0.315); x, y, n = axes(full_n(c)); ctr = c + n * 0.034
    outline = lib.poly_pts_rounded([(0.012, 0.0), (0.085, 0.052), (0.085, -0.052)], 0.018, arc=4)
    for s in (-1, 1):
        def xf(px, py, pz, s=s):
            bulge = 0.022 * math.sin(math.pi * min(1, max(0, px / 0.085))) * (1 - abs(py) / 0.062) ** 0.5 if abs(py) < 0.062 else 0
            return tuple(ctr + x * (s * px) + y * py + n * (pz + bulge - 0.004))
        slab_part('bow%+d' % s, outline, 0.012, lambda p, nn: mix(RED2, tint(RED2, 0.25), 0.5 + 0.5 * max(0, nn[2]) * 0.8), xf, cuts=1, sharp=40)
    ico_part('knot', tuple(ctr + n * 0.010), (0.025, 0.027, 0.023), deep(RED2, 0.2), sub=2, rot=np.stack([x, y, n], 1).tolist())
    return dict(anchor='neck', slot='neck', tags=['cool', 'cute'], price=50, title='Sailor collar', batch=5,
                desc='Broad square sailor collar: cream panels with navy stripes on the flat outer edge (y 0.255) and a navy trim along the V, lying 2.6 cm off the skin from the centre line round the front to the side of each shoulder (azimuth 90 to 44 degrees, no back flap), neck line y <= 0.545, below the mouth keep-out. Small red bow at the V apex (0, 0.315).')

NEW = ('halo_gold', 'star_bangle', 'sailor_collar')
REG = [
    ('halo_gold', halo, dict(), H),
    ('star_bangle', star_bangle, dict(), tuple(float(v) for v in B_)),
    ('sailor_collar', sailor_collar, dict(), IO.NECK_ANCHOR),
]
VARIANTS = []
