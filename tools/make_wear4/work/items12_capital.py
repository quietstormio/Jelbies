"""Capital Pack (2026-12-06): Washington-DC-flag knit beanie and a gold curb-link bracelet. Same kit as items10 (kit5 / wl helpers, vertex colours, bevelled)."""
from kit5 import *
import items_other as IO
from items_other import B_
from items2_head import torus
import items2_other as I2O
from items_head import shell, TOP
from items10 import _shade, _pom
from items_head import egg_hint

DC_RED = hx('#D8243A'); DC_RED_HI = hx('#F5546C'); DC_CROWN = hx('#A8142A'); DC_WHITE = hx('#FBF8F2')
NRIB = 12
PAL_RED = dict(crown=DC_CROWN, cuff=DC_WHITE, stripe=DC_RED, star=DC_RED, star_hi=DC_RED_HI, pom=DC_WHITE)
def _pal(**kw):
    d = dict(PAL_RED); d.update({k: hx(v) for k, v in kw.items()}); return d

def _sm(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a))); return t * t * (3 - 2 * t)

class Rows:
    """A conforming surface on the head egg: rows are ('r', fn(phi)->(y, off)) or ('pole', off); built with grid_surface (as items12_heart's Rows)."""
    def __init__(self, name, segs, rows, colfn):
        self.segs = segs; self.rows = rows; self.n = len(rows); self.G = []
        for i in range(segs):
            phi = 2 * math.pi * i / segs; col = []
            for r in rows:
                if r[0] == 'pole': col.append((np.array([0, TOP + r[1], 0.0]), TOP + r[1]))
                else:
                    y, off = r[1](phi); pp = B.egg_point(y, phi); nn = egg_n(pp); col.append((pp + nn * off, y))
            self.G.append(col)
        grid_surface(name, lambda i, j: self.G[i][j][0], segs, self.n, colfn, hint=egg_hint)

def _cr3(a_, b_, c_): return (b_[0] - a_[0]) * (c_[1] - b_[1]) - (b_[1] - a_[1]) * (c_[0] - b_[0])

def _convex_decomp(poly):
    """ear clipping, then Hertel-Mehlhorn merging into convex pieces (lists of vertex indices)"""
    V = list(range(len(poly))); tris = []
    def inside(p, a_, b_, c_): return _cr3(a_, b_, p) >= 0 and _cr3(b_, c_, p) >= 0 and _cr3(c_, a_, p) >= 0
    guard = 0
    while len(V) > 3 and guard < 5000:
        guard += 1
        for k in range(len(V)):
            i0, i1, i2 = V[k - 1], V[k], V[(k + 1) % len(V)]
            if _cr3(poly[i0], poly[i1], poly[i2]) <= 1e-12: continue
            if any(inside(poly[m], poly[i0], poly[i1], poly[i2]) for m in V if m not in (i0, i1, i2)): continue
            tris.append([i0, i1, i2]); V.pop(k); break
    tris.append(V[:])
    pcs = [t for t in tris]; merged = True
    while merged:
        merged = False
        for x in range(len(pcs)):
            for y in range(x + 1, len(pcs)):
                A_, B_ = pcs[x], pcs[y]; done = False
                for ka in range(len(A_)):
                    u, v = A_[ka], A_[(ka + 1) % len(A_)]
                    for kb in range(len(B_)):
                        if B_[kb] == v and B_[(kb + 1) % len(B_)] == u:
                            new = [A_[(ka + 1 + q) % len(A_)] for q in range(len(A_))]; new = new[:-1] + [A_[ka]]
                            ins = [B_[(kb + 2 + q) % len(B_)] for q in range(len(B_) - 2)]
                            cand = new + ins; P_ = [poly[q] for q in cand]
                            if all(_cr3(P_[m - 1], P_[m], P_[(m + 1) % len(P_)]) >= -1e-9 for m in range(len(P_))):
                                pcs[x] = cand; pcs.pop(y); done = True
                            break
                    if done: break
                if done: merged = True; break
            if merged: break
    return pcs

def _clip(subj, cp):
    out = subj
    for k in range(len(cp)):
        A_ = cp[k]; B_ = cp[(k + 1) % len(cp)]; inp = out; out = []
        if not inp: break
        def side(P): return (B_[0] - A_[0]) * (P[1] - A_[1]) - (B_[1] - A_[1]) * (P[0] - A_[0])
        for m in range(len(inp)):
            P0 = inp[m]; P1 = inp[(m + 1) % len(inp)]; s0 = side(P0); s1 = side(P1)
            if s0 >= 0: out.append(P0)
            if (s0 >= 0) != (s1 >= 0): out.append(P0 + (P1 - P0) * (s0 / (s0 - s1)))
    return out

# ---------- STARS AND BARS BEANIE
def beanie_stars_bars(pal=None, stars=True, title='Stars and bars beanie', desc=None, **k):
    """The Heart beanie's proven seat: a thick rolled fold-over cuff (no flare), deep red ribbed crown, a white round pom. The cuff is white with a thin red stripe near each edge going all the way round
    and three red knitted stars between them on the front, clipped onto the shell's own triangles (1.2 mm proud, shading by colour)."""
    P = dict(PAL_RED) if pal is None else pal
    reset(); segs = 48
    y0 = lambda phi: 1.012 + 0.045 * math.sin(phi)
    def rib(phi, amp): return amp * math.cos(NRIB * (phi - math.pi / 2))
    rows = []; tags = []
    def A(dy, off, amp=0.0, tag='w'):
        rows.append(('r', lambda phi, dy=dy, off=off, amp=amp: (y0(phi) + dy, off + rib(phi, amp)))); tags.append(tag)
    A(0.010, 0.014); A(-0.004, 0.050); A(0.012, 0.084, 0.006); A(0.016, 0.088, 0.008, 'r'); A(0.022, 0.090, 0.009, 'r'); A(0.026, 0.091, 0.010)
    A(0.062, 0.094, 0.010); A(0.114, 0.089, 0.008); A(0.118, 0.088, 0.007, 'r'); A(0.126, 0.087, 0.006, 'r'); A(0.130, 0.086, 0.005); A(0.1425, 0.080); A(0.145, 0.070, 0.012)
    nCuff = len(rows)
    for f, o in ((0.00, 0.062), (0.22, 0.066), (0.48, 0.060), (0.74, 0.050), (0.93, 0.038)):
        amp = 0.019 * (1.0 - 0.50 * f ** 1.5)
        def fn(phi, f=f, o=o, amp=amp):
            ya = y0(phi) + 0.145; yy = ya + (TOP - 0.004 - ya) * f; return (yy, o + rib(phi, amp))
        rows.append(('r', fn)); tags.append('c')
    rows.append(('pole', 0.046)); tags.append('c')
    R = Rows('beanie', segs, rows, lambda p, n: P['crown'])
    pt_ = PARTS[-1]
    def vcol(j, i, n):
        rb = 0.5 + 0.5 * math.cos(NRIB * (2 * math.pi * i / segs - math.pi / 2)); tg = tags[j]
        if tg == 'c': return mix(_shade(P['crown'], n, 0.14, 0.14), deep(P['crown'], 0.40), 0.66 * (1 - rb) ** 1.2)
        c = P['stripe'] if tg == 'r' else P['cuff']
        return mix(_shade(c, n, 0.14, 0.12), deep(c, 0.26), 0.5 * (1 - rb) ** 1.3)
    for j in range(len(rows)):
        for i in range(segs):
            idx = j * segs + i
            if idx < len(pt_['C']): pt_['C'][idx] = vcol(j, i, pt_['N'][idx])
    # three stars, clipped onto the shell triangles of the cuff face
    rad_x = float(B.egg_point(1.13, 0.0)[0]) + 0.090
    yc = 1.127; RS = 0.044; RI = 0.0185
    star = [((RS if q % 2 == 0 else RI) * math.cos(math.pi / 2 + math.pi * q / 5), (RS if q % 2 == 0 else RI) * math.sin(math.pi / 2 + math.pi * q / 5) - 0.0039) for q in range(10)]
    HP = []; HF = []; key = {}
    def to_idx(px, py, cx):
        phi = math.pi / 2 - (px + cx) / rad_x; y = yc + py
        ci = (phi % (2 * math.pi)) / (2 * math.pi) * segs; i0 = int(math.floor(ci)); w = ci - i0
        ys = [R.G[i0 % segs][j][1] * (1 - w) + R.G[(i0 + 1) % segs][j][1] * w for j in range(R.n)]
        j = 0
        while j < R.n - 2 and ys[j + 1] < y: j += 1
        return np.array([ci, j + (y - ys[j]) / (ys[j + 1] - ys[j])])
    for cx in ((-0.113, 0.0, 0.113) if stars else ()):
        H = [to_idx(px, py, cx) for px, py in star]
        if sum(H[q][0] * H[(q + 1) % 10][1] - H[(q + 1) % 10][0] * H[q][1] for q in range(10)) < 0: H = H[::-1]
        halves = [[H[q] for q in pc] for pc in _convex_decomp(H)]
        allh = np.array(sum(halves, [])); i_lo = int(math.floor(allh[:, 0].min())) - 1; i_hi = int(math.ceil(allh[:, 0].max())) + 1
        j_lo = max(0, int(math.floor(allh[:, 1].min())) - 1); j_hi = min(R.n - 3, int(math.ceil(allh[:, 1].max())) + 1)
        def dist_edge(q, H=H):
            best = 9.0
            for m in range(len(H)):
                a_ = H[m]; b_ = H[(m + 1) % len(H)]; ab = b_ - a_; t = max(0.0, min(1.0, np.dot(q - a_, ab) / max(1e-12, np.dot(ab, ab))))
                best = min(best, np.linalg.norm(q - (a_ + ab * t)))
            return best * 0.034
        def vert(q, tri, dist_edge=dist_edge):
            (ia, ja), (ib, jb), (ic, jc) = tri
            Pa, Pb, Pc = [R.G[i % segs][j][0] for i, j in tri]; Na, Nb, Nc = [np.array(pt_['N'][(j * segs + (i % segs))]) for i, j in tri]
            qa, qb, qc = [np.array(t_, float) for t_ in tri]
            M = np.array([[qb[0] - qa[0], qc[0] - qa[0]], [qb[1] - qa[1], qc[1] - qa[1]]]); uv = np.linalg.solve(M, q - qa)
            p = Pa + (Pb - Pa) * uv[0] + (Pc - Pa) * uv[1]; nn = Na + (Nb - Na) * uv[0] + (Nc - Na) * uv[1]; nn = nn / np.linalg.norm(nn)
            lift = 0.0003 + 0.0009 * min(1.0, dist_edge(q) / 0.010)
            P_ = p + nn * lift; kk = tuple(np.round(P_, 6))
            if kk not in key: key[kk] = len(HP); HP.append(P_)
            return key[kk]
        for i in range(i_lo, i_hi + 1):
            for j in range(j_lo, j_hi + 1):
                a_, b_, c_, d_ = (i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)
                for tri in ((a_, b_, c_), (a_, c_, d_)):
                    subj = [np.array(t_, float) for t_ in tri]
                    for hh in halves:
                        poly = _clip(subj, hh)
                        if len(poly) < 3: continue
                        if abs(sum(poly[kq][0] * poly[(kq + 1) % len(poly)][1] - poly[(kq + 1) % len(poly)][0] * poly[kq][1] for kq in range(len(poly)))) < 1e-7: continue
                        ids = [vert(q, tri) for q in poly]
                        for m in range(1, len(ids) - 1):
                            if len({ids[0], ids[m], ids[m + 1]}) == 3: HF.append((ids[0], ids[m], ids[m + 1]))
    def scol(p, n):
        ph = math.atan2(p[2], p[0]); rb = 0.5 + 0.5 * math.cos(NRIB * (ph - math.pi / 2))
        c = mix(deep(P['star'], 0.08), P['star_hi'], 0.30 * max(0.0, n[1] * 0.8 + n[2] * 0.4))
        return mix(_shade(c, n, 0.06, 0.10, 0.5), deep(c, 0.32), 0.45 * (1 - rb) ** 1.1)
    HF2 = []
    for a_, b_, c_ in HF:
        nf = np.cross(HP[b_] - HP[a_], HP[c_] - HP[a_]); cen = (HP[a_] + HP[b_] + HP[c_]) / 3
        HF2.append((a_, b_, c_) if np.dot(nf, egg_n(cen)) >= 0 else (a_, c_, b_))
    if stars: add_part('knit_stars', HP, HF2, scol, hint=egg_hint)
    _pom('pom', (0.0, TOP + 0.130, -0.010), 0.124, lambda p, n: mix(deep(P['pom'], 0.08), P['pom'], 0.55 + 0.45 * n[1]), segs=14, fluff=0.014)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('pom',))
    return dict(anchor='head_top', slot='head', tags=['cool', 'cute'], price=0, title=title, batch=6, fit_shift=round(sh, 4),
                desc=desc or 'Deep-red chunky-rib beanie (12 strong ribs) with a thick white fold-over cuff (front edge ~1.06, above the brows, 12 cm face, same seat as the Heart beanie): a thin red stripe near the top and one near the bottom all the way round, three red five-point stars knitted into the front of the cuff between them (colour in the surface, raised ~1 mm), and a round white pom.')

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

_DESC2 = '%s chunky-rib beanie, same shape and seat as the red Stars and bars beanie but with a plain cuff: thick %s fold-over cuff, a thin %s stripe near the top and one near the bottom all the way round, and a round %s pom.'
PAL_NAVY = _pal(crown='#16264F', cuff='#FBF8F2', stripe='#1C3A7A', star='#1C3A7A', star_hi='#4A6FB8', pom='#FBF8F2')
PAL_ICE = _pal(crown='#A9D4F0', cuff='#FBF8F2', stripe='#2F7FC4', star='#2F7FC4', star_hi='#6BAEE8', pom='#FBF8F2')
PAL_FOREST = _pal(crown='#1F5A34', cuff='#F1E6C8', stripe='#2E8A4C', star='#2E8A4C', star_hi='#5BB878', pom='#F1E6C8')
PAL_GOLD = _pal(crown='#16161A', cuff='#D9A21E', stripe='#16161A', star='#16161A', star_hi='#3C3C46', pom='#D9A21E')
NEW = ('beanie_stars_bars', 'beanie_stripe_navy', 'beanie_stripe_ice', 'beanie_stripe_forest', 'beanie_stripe_gold', 'bracelet_link')
REG = [
    ('beanie_stars_bars', beanie_stars_bars, dict(), (0.0, TOP, 0.0)),
    ('beanie_stripe_navy', beanie_stars_bars, dict(pal=PAL_NAVY, stars=False, title='Navy stripe beanie', desc=_DESC2 % ('Deep-navy', 'white', 'navy', 'white')), (0.0, TOP, 0.0)),
    ('beanie_stripe_ice', beanie_stars_bars, dict(pal=PAL_ICE, stars=False, title='Ice stripe beanie', desc=_DESC2 % ('Ice-blue', 'white', 'blue', 'white')), (0.0, TOP, 0.0)),
    ('beanie_stripe_forest', beanie_stars_bars, dict(pal=PAL_FOREST, stars=False, title='Forest stripe beanie', desc=_DESC2 % ('Forest-green', 'cream', 'green', 'cream')), (0.0, TOP, 0.0)),
    ('beanie_stripe_gold', beanie_stars_bars, dict(pal=PAL_GOLD, stars=False, title='Black and gold beanie', desc=_DESC2 % ('Black', 'gold', 'black', 'gold')), (0.0, TOP, 0.0)),
    ('bracelet_link', bracelet_link, dict(), tuple(float(v) for v in B_)),
]
