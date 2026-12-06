"""Capital Pack (2026-12-06): Washington-DC-flag knit beanie and a gold curb-link bracelet. Same kit as items10 (kit5 / wl helpers, vertex colours, bevelled)."""
from kit5 import *
import items_other as IO
from items_other import B_
from items2_head import torus
import items2_other as I2O
from items_head import shell, TOP
from items10 import _shade, _pom
from items_head import egg_hint

DC_RED = hx('#D2263A'); DC_WHITE = hx('#F8F9FB'); DC_SHADE = hx('#8F9BB3'); DC_RED_SHADE = hx('#7C1424')

# ---------- STARS AND BARS BEANIE
def beanie_stars_bars(**k):
    """Tall chunky-rib knit beanie (same crown and seat as beanie_chunky): a thick white fold-over cuff with two red knitted bars round it, three red knitted stars on the crown front,
    a small red pom. Built straight on grid_surface so the stars can be laid on the exact mesh triangles (no floating plates)."""
    reset(); segs = 36; NRIB = 12
    y0 = lambda phi: 1.012 + 0.045 * math.sin(phi)          # same seat as beanie_chunky: front hem 1.057, back 0.967
    # rib value exactly as the mesh samples it: the cosine at the segment vertices, linear between them (so a star can follow the mesh)
    RV = [math.cos(NRIB * 2 * math.pi * i / segs) for i in range(segs)]
    def ribv(phi):
        t = (phi % (2 * math.pi)) * segs / (2 * math.pi); i = int(t) % segs; f = t - int(t)
        return RV[i] * (1 - f) + RV[(i + 1) % segs] * f
    # rows: (dy above the hem, offset from the egg, rib amplitude, colour tag)
    ARows = [(0.012, 0.022, 0.0, 'w'), (-0.004, 0.056, 0.003, 'w'), (0.010, 0.074, 0.020, 'w'),
             (0.014, 0.075, 0.022, 'r'), (0.028, 0.077, 0.022, 'r'), (0.033, 0.077, 0.022, 'w'), (0.045, 0.078, 0.022, 'w'),
             (0.050, 0.078, 0.022, 'r'), (0.064, 0.078, 0.022, 'r'), (0.069, 0.078, 0.022, 'w'),
             (0.084, 0.080, 0.020, 'w'), (0.094, 0.064, 0.014, 'w'), (0.120, 0.060, 0.016, 'w'), (0.170, 0.058, 0.016, 'w'), (0.220, 0.057, 0.014, 'w')]
    KRows = [(0.40, 0.056, 0.012, 0.075 * 0.40 ** 1.4), (0.72, 0.052, 0.009, 0.075 * 0.72 ** 1.4), (0.92, 0.044, 0.004, 0.075 * 0.92 ** 1.4)]
    nA = len(ARows); nV = nA + len(KRows) + 1
    dyA = ARows[-1][0]
    def pt(i, j):
        phi = 2 * math.pi * i / segs
        if j == nV - 1: return np.array([0, TOP + 0.092, 0.0])
        if j < nA: dy, off, amp, tag = ARows[j]; y = y0(phi) + dy; ex = 0.0
        else: f, off, amp, ex = KRows[j - nA]; ya = y0(phi) + dyA; y = ya + (TOP - 0.004 - ya) * f
        e = B.egg_point(y, phi); return e + egg_n(e) * (off + amp * RV[i % segs] * (1 if True else 0)) + np.array([0, ex, 0])
    GR = [[pt(i, j) for i in range(segs)] for j in range(nV)]
    def gcol(i, j):
        phi = 2 * math.pi * i / segs
        rib = 0.5 + 0.5 * RV[i % segs]
        if j == nV - 1: return DC_WHITE
        tag = ARows[j][3] if j < nA else 'w'
        base, sh = (DC_RED, DC_RED_SHADE) if tag == 'r' else (DC_WHITE, DC_SHADE)
        up = 0.0 if j < nA and ARows[j][0] < 0.09 else 0.12 * min(1.0, (j - 10) / 6.0)         # a little lighter up the crown
        cuff = j <= 10
        c = mix(base, sh, (1.25 if cuff else 0.85) * (1 - rib) + (0.10 if j in (0, 1) else 0.0) - up * 0.4)
        return c
    grid_surface('beanie', lambda i, j: GR[j][i], segs, nV, None, hint=egg_hint, gcol=gcol)
    # the three stars: laid on the exact mesh triangles of rows 11..14, 1.2 mm proud, sunk 4 mm into the knit, coloured and ribbed like the bars
    j0 = 11
    dys = [ARows[j][0] for j in range(j0, nA)]
    def surf(phi, dy):
        t = (phi % (2 * math.pi)) * segs / (2 * math.pi); i = int(t) % segs; u = t - int(t)
        jj = max(0, min(len(dys) - 2, int(np.searchsorted(dys, dy)) - 1)); v = (dy - dys[jj]) / (dys[jj + 1] - dys[jj]); j = j0 + jj
        a, b, c, d = GR[j][i], GR[j][(i + 1) % segs], GR[j + 1][(i + 1) % segs], GR[j + 1][i]
        if u >= v: P = a + (u - v) * (b - a) + v * (c - a); n = np.cross(b - a, c - a)
        else: P = a + u * (c - a) + (v - u) * (d - a); n = np.cross(c - a, d - a)
        n = n / np.linalg.norm(n)
        if np.dot(n, egg_n(P)) < 0: n = -n
        return P, n
    R_ = 0.27; dyc = 0.168; THK = 0.0066
    sp = [((0.056 if q % 2 == 0 else 0.0235) * math.cos(math.pi / 2 + math.pi * q / 5), (0.056 if q % 2 == 0 else 0.0235) * math.sin(math.pi / 2 + math.pi * q / 5)) for q in range(10)]
    for si, sx in enumerate((-0.128, 0.0, 0.128)):
        def scol(p, n):
            ph = math.atan2(p[2], p[0]); rib = 0.5 + 0.5 * ribv(ph)
            return mix(DC_RED, DC_RED_SHADE, 0.55 * (1 - rib))
        def xf(px, py, pz, sx=sx):
            P, n = surf(math.pi / 2 - (px + sx) / R_, dyc + py)
            q = P + n * (pz - THK + 0.0030); return (q[0], q[1], q[2])
        slab_part('star%d' % si, sp, THK, scol, xf, cuts=2, sharp=35)
    _pom('pom', (0.0, TOP + 0.178, -0.012), 0.078, lambda p, n: mix(DC_RED_SHADE, DC_RED, 0.45 + 0.55 * max(0.0, n[1] * 0.6 + 0.4)), segs=10, fluff=0.07)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('pom',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'cute'], price=0, title='Stars and bars beanie', batch=6, fit_shift=round(sh, 4),
                desc='Tall chunky-rib knit beanie in the colours of the Washington DC flag, same crown and seat as the chunky rib beanie: a thick white fold-over cuff (8.5 cm, front hem y 1.057) with two red bars knitted round it following the ribs, three big red five-point stars knitted into the crown front just above the cuff (about 3 mm proud, laid on the mesh), clean white body and a small red pom.')

# ---------- GOLD LINK BRACELET
LG = hx('#E7A927'); LG_HI = hx('#FFE27A'); LG_LO = hx('#A8701A'); LG_GAP = hx('#7A4E10')
def bracelet_link(**k):
    reset(); sq = 0.90; rc = 0.1145; yc = 0.060; TH = math.radians(52); NL = 12
    def P3(rad, ang, y): return (rad * math.cos(ang), y, rad * math.sin(ang) * sq)
    # a thin dark-gold band under the chain (inner radius 0.098, as the watch strap): the gaps read as dark gold, never as arm
    prof = [(0.098, 0.041), (0.1015, 0.0385), (0.1045, 0.041), (0.1045, 0.079), (0.1015, 0.0815), (0.098, 0.079)]
    def lf(phi): return [np.array([r * math.cos(phi), y, r * math.sin(phi) * sq]) for r, y in prof]
    torus('band', 18, lf, lambda p, n: mix(LG_GAP, LG_LO, 0.35 + 0.3 * max(0.0, n[1])), sharp=60)
    # eleven chunky curb links, alternately tipped +/- 22 degrees so they lie like a twisted curb chain, wrapped round the wrist; the twelfth place holds the ID plate
    a_s, a_h, tr = 0.0285, 0.0165, 0.0095
    for i in range(1, NL):
        phi = TH + 2 * math.pi * i / NL; tilt = math.radians(20) * (1 if i % 2 else -1)
        pts = []
        for kk in range(12):
            u = 2 * math.pi * kk / 11
            cu, su = math.cos(u), math.sin(u)
            s = a_s * math.copysign(abs(cu) ** 0.7, cu); h = a_h * math.copysign(abs(su) ** 0.7, su)
            pts.append(np.array(P3(rc + h * math.sin(tilt), phi + s / rc, yc + h * math.cos(tilt))))
        shade = 0.5 if i % 2 else 0.0
        tube_curve('link%d' % i, pts, tr, 5, lambda p, n, shade=shade: mix(deep(LG, 0.32 - 0.1 * shade), mix(LG, LG_HI, 0.55 * max(0.0, n[1] * 0.5 + 0.25 * n[2]) + 0.2 * shade), 0.30 + 0.62 * max(0.0, n[1] * 0.55 + n[0] * 0.25 + n[2] * 0.30 + 0.25)), cap=False)
    # the small flat ID plate on top of the wrist (rounded, with a raised polished face), clipped over the two neighbouring links
    def W(px, py, pz): return P3(rc + pz, TH + px / rc, yc + py)
    plate = lib.poly_pts_rounded([(-0.029, -0.0165), (0.029, -0.0165), (0.029, 0.0165), (-0.029, 0.0165)], 0.009, arc=2)
    slab_part('plate', plate, 0.011, lambda p, n: mix(deep(LG, 0.25), mix(LG, LG_HI, 0.5), 0.35 + 0.55 * max(0.0, n[1] * 0.4 + n[0] * 0.3 + n[2] * 0.3 + 0.2)), lambda px, py, pz: W(px, py, pz + 0.002), cuts=0, sharp=45)
    face = lib.poly_pts_rounded([(-0.021, -0.0095), (0.021, -0.0095), (0.021, 0.0095), (-0.021, 0.0095)], 0.005, arc=2)
    slab_part('face', face, 0.0035, LG_HI, lambda px, py, pz: W(px, py, pz + 0.0125), cuts=0, sharp=40)
    mn = min(math.hypot(q[0], q[2] / sq) for p_ in PARTS for q in p_['P'])
    print("CULL bracelet min radial (arm-corrected)", round(mn, 4), "(arm inner 0.098)")
    return dict(anchor='wrist', slot='hands', tags=['sparkly', 'cool'], price=0, title='Gold link bracelet', batch=6,
                desc='Chunky gold curb-link bracelet: eleven thick oval links (alternately tipped 20 degrees, ring radius 0.1145, tube radius 0.95 cm, nothing higher than 3.3 cm over the skin) round the wrist over a thin dark-gold band (inner radius 0.098, same as the watch strap, width 4.4 cm, local y 0.038..0.082), and a small flat ID plate on top at 52 degrees round. Authored for the +x arm in arm-local frame at the drawn size; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)

NEW = ('beanie_stars_bars', 'bracelet_link')
REG = [
    ('beanie_stars_bars', beanie_stars_bars, dict(), (0.0, TOP, 0.0)),
    ('bracelet_link', bracelet_link, dict(), tuple(float(v) for v in B_)),
]
