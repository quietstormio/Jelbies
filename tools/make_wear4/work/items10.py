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

NEW = ('star_bangle',)
REG = [
    ('star_bangle', star_bangle, dict(), tuple(float(v) for v in B_)),
]
VARIANTS = []
