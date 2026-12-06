"""Heart Pack, art round (2026-12-06): head pieces for the premium Heart Pack.
  beret_heart    a soft rose-red felt beret slouching over one side, a snug band, a little stalk and a glossy enamel heart pin
  beanie_heart   a soft-pink chunky rib beanie, thick cream fold-over cuff, a red heart knitted INTO the front of the crown, a round cream pom
Built like items10: shell rows on the head egg (wl / kit5 helpers), vertex colours only. The shoe 'sneakerHeart' lives in tools/shoes/model_shoes.py."""
from kit5 import *
from items2_other import heart_poly
from items_other import axes
from items10 import _pom, _shade, TOP
import items5 as I5

from items_head import egg_hint
UP_ = np.array([0, 1, 0.])


def _sm(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a))); return t * t * (3 - 2 * t)


class Rows:
    """A conforming surface on the head egg: rows are fn(phi) -> (y, off) or 'pole' (off); the part is built with grid_surface and at(phi, y) samples the SAME triangulated surface (so a patch can lie on it)."""
    def __init__(self, name, segs, rows, colfn):
        self.segs = segs; self.rows = rows; self.n = len(rows)
        self.G = []
        for i in range(segs):
            phi = 2 * math.pi * i / segs; col = []
            for r in rows:
                if r[0] == 'pole': col.append((np.array([0, TOP + r[1], 0.0]), TOP + r[1]))
                else:
                    y, off = r[1](phi); p = B.egg_point(y, phi); n = egg_n(p); col.append((p + n * off, y))
            self.G.append(col)
        grid_surface(name, lambda i, j: self.G[i][j][0], segs, self.n, colfn, hint=egg_hint)

    def at(self, phi, y):
        """a point + normal ON the triangulated surface (the same triangles grid_surface made: (a,b,c),(a,c,d))"""
        u = (phi % (2 * math.pi)) / (2 * math.pi) * self.segs; i0 = int(math.floor(u)) % self.segs; i1 = (i0 + 1) % self.segs; w = u - math.floor(u)
        ys = [c[1] for c in self.G[i0]]; j = 0
        while j < self.n - 2 and ys[j + 1] < y: j += 1
        yy = [self.G[i0][j][1], self.G[i0][j + 1][1], self.G[i1][j][1], self.G[i1][j + 1][1]]
        t = (y - 0.5 * (yy[0] * (1 - w) + yy[2] * w + 0 * yy[1])) / max(1e-9, (0.5 * (yy[1] + yy[3]) - 0.5 * (yy[0] + yy[2])))
        t = min(1.0, max(0.0, (y - (yy[0] * (1 - w) + yy[2] * w)) / max(1e-9, (yy[1] * (1 - w) + yy[3] * w) - (yy[0] * (1 - w) + yy[2] * w))))
        a = self.G[i0][j][0]; b = self.G[i1][j][0]; c = self.G[i1][j + 1][0]; d = self.G[i0][j + 1][0]
        if w >= t: p = a + w * (b - a) + t * (c - b); nn = np.cross(b - a, c - b)
        else: p = a + t * (d - a) + w * (c - d); nn = np.cross(c - a, d - c)
        L = np.linalg.norm(nn); nn = nn / L if L > 1e-12 else egg_n(p)
        if np.dot(nn, egg_n(p)) < 0: nn = -nn
        return p, nn


# ============================ HEART BERET =====================================
ROSE = hx('#C8404F'); ROSE_HI = hx('#E8707A'); BAND_ROSE = hx('#8E2438'); GOLD_H = hx('#E9B53A'); ENAMEL = hx('#FFF3E4')

def beret_heart(main=ROSE, **k):
    reset(); segs = 48
    ph_s = 0.10                                                # slouch direction (toward +x, a touch forward)
    def sl(phi): return (0.5 + 0.5 * math.cos(phi - ph_s)) ** 3   # 1 on the slouch side, ~0.15 at the front, 0 on the other side
    y0 = lambda phi: 1.062 + 0.032 * math.sin(phi)
    def band_row(dy, off): return ('r', lambda phi: (y0(phi) + dy, off))
    rows = [band_row(0.000, 0.010), band_row(0.008, 0.030), band_row(0.024, 0.040), band_row(0.056, 0.042), band_row(0.072, 0.036)]
    def rim_y(phi): return y0(phi) + 0.100 + 0.034 * (1 - sl(phi)) - 0.088 * sl(phi)
    def rim_off(phi): return 0.120 + 0.050 * sl(phi) + 0.010 * math.cos(6 * (phi - ph_s))
    # under-side: out from the band top to the rim, then the rim roll, then up and over to the crown
    rows.append(('r', lambda phi: (y0(phi) + 0.076, 0.070 + 0.40 * (rim_off(phi) - 0.070))))
    rows.append(('r', lambda phi: (rim_y(phi) - 0.034, rim_off(phi) - 0.026)))
    rows.append(('r', lambda phi: (rim_y(phi) - 0.016, rim_off(phi) - 0.004)))
    rows.append(('r', lambda phi: (rim_y(phi), rim_off(phi))))
    rows.append(('r', lambda phi: (rim_y(phi) + 0.020, rim_off(phi) - 0.004)))
    rows.append(('r', lambda phi: (rim_y(phi) + 0.038, rim_off(phi) - 0.024)))
    for f, o in ((0.12, 0.132), (0.30, 0.130), (0.50, 0.124), (0.70, 0.114), (0.88, 0.100), (0.97, 0.088)):
        def fn(phi, f=f, o=o):
            ya = rim_y(phi) + 0.038
            gather = 0.011 * math.cos(7 * (phi - ph_s) + 0.5) * math.sin(math.pi * min(1.0, f * 1.15)) * (1.0 - 0.4 * f)
            return (ya + (TOP - 0.004 + 0.016 - ya) * f ** 0.9, o + 0.034 * sl(phi) * (1 - f) + gather - 0.010 * (1 - sl(phi)) * (1 - f))
        rows.append(('r', fn))
    rows.append(('pole', 0.096))
    def col(p, n):
        dy = p[1] - y0(math.atan2(p[2], p[0]))
        if dy < 0.070 and np.hypot(p[0], p[2]) < 0.55: return _shade(BAND_ROSE, n, 0.16, 0.16, 0.7)
        return mix(_shade(main, n, 0.18, 0.12, 0.8), ROSE_HI, 0.18 * max(0.0, n[1]) ** 2)
    R = Rows('beret', segs, rows, col)
    pt_ = PARTS[-1]
    for j in range(5):
        for i in range(segs):
            idx = j * segs + i; pt_['C'][idx] = _shade(BAND_ROSE, pt_['N'][idx], 0.16, 0.16, 0.7)
    for j in range(5, len(rows)):
        for i in range(segs):
            idx = j * segs + i
            if j in (5, 6): pt_['C'][idx] = _shade(deep(main, 0.30), pt_['N'][idx], 0.10, 0.10, 0.5); continue
            if idx < len(pt_['C']): pt_['C'][idx] = mix(_shade(main, pt_['N'][idx], 0.18, 0.12, 0.8), ROSE_HI, 0.18 * max(0.0, pt_['N'][idx][1]) ** 2)
    # the little stalk on the crown (leans a little away from the slouch)
    top = np.array([0.0, TOP + 0.096, 0.0]); tl = Matrix.Rotation(math.radians(-10), 3, 'Z')
    lathe_y('stalk', [(0.0, 0.0), (0.030, 0.0), (0.026, 0.020), (0.020, 0.046), (0.010, 0.056), (0.0, 0.058)], 12, lambda p, n: _shade(deep(main, 0.35), n, 0.1, 0.2), centre=tuple(top - np.array([0, 0.010, 0])), rotm=[list(r) for r in tl], sharp=70)
    # enamel heart pin: gold rim + cream enamel dome, standing on the band, front, a little toward the slouch side
    phi_p = math.pi / 2 - 0.22; yp = y0(phi_p) + 0.036
    p, nrm = R.at(phi_p, yp)
    x, y, nn = axes(nrm)
    rot = math.radians(-12)
    def pin(name, Rr, th, z0, col_fn, dome):
        poly = heart_poly(Rr, 44)
        def xf(px, py, pz):
            r2 = (px / Rr) ** 2 + (py / Rr) ** 2
            d = dome * max(0.0, 1.0 - r2 * 0.6) * (1 if pz > th / 2 else 0)
            qx = px * math.cos(rot) - py * math.sin(rot); qy = px * math.sin(rot) + py * math.cos(rot)
            return tuple(p + x * qx + y * qy + nn * (z0 + pz + d - 0.003))
        return slab_part(name, poly, th, col_fn, xf, cuts=0, sharp=70)
    pin('pin_rim', 0.058, 0.016, 0.0, lambda q, n: mix(deep(GOLD_H, 0.20), mix(GOLD_H, hx('#FFE9A0'), 0.9), 0.25 + 0.7 * max(0.0, n[1] * 0.5 + n[2] * 0.5)), 0.0)
    pt = pin('pin_enamel', 0.045, 0.012, 0.014, lambda q, n: mix(deep(ENAMEL, 0.10), mix(ENAMEL, (1, 1, 1), 0.9), 0.3 + 0.65 * max(0.0, n[1] * 0.6 + n[0] * -0.2 + n[2] * 0.5)), 0.022)
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=0, title='Heart beret', batch=6,
                desc='Soft rose-red felt beret slouching over one side (volume falls to the right), a snug deep-rose band gripping the head (front lower edge ~1.10, above the brows), a little stalk on the crown and a glossy cream enamel heart pin with a gold rim on the front of the band.')


# ============================ HEART BEANIE ====================================
BN_PINK = hx('#F6A6BE'); BN_CUFF = hx('#FBF1E2'); BN_RED = hx('#D8243F'); BN_RED_HI = hx('#F5546C')
NRIB = 14

def beanie_heart(main=BN_PINK, cuff=BN_CUFF, heart=BN_RED, **k):
    reset(); segs = 56
    y0 = lambda phi: 1.012 + 0.045 * math.sin(phi)
    def damp(phi, y):                                        # the ribs flatten a little behind the heart so it reads from every angle (colour still follows the ribs)
        return 1.0                                          # (ribs run unbroken over the crown: the heart is on the cuff)
    def rib(phi, amp, y=1.0): return amp * math.cos(NRIB * (phi - math.pi / 2)) * (damp(phi, y) if y < 1.4 else 1.0)
    rows = []
    def A(dy, off, amp=0.0): rows.append(('r', lambda phi, dy=dy, off=off, amp=amp: (y0(phi) + dy, off + rib(phi, amp))))
    A(0.010, 0.014); A(-0.004, 0.050); A(0.012, 0.084, 0.006); A(0.048, 0.094, 0.010); A(0.092, 0.094, 0.010); A(0.128, 0.086, 0.006); A(0.1425, 0.080)   # thick cuff, rolled
    A(0.145, 0.070, 0.012)                                                                                                              # the fold: crown comes out under the cuff lip
    CROWN = [(0.00, 0.062), (0.12, 0.066), (0.27, 0.066), (0.43, 0.062), (0.60, 0.056), (0.76, 0.050), (0.89, 0.042), (0.975, 0.034)]
    for f, o in CROWN:
        amp = 0.019 * (1.0 - 0.50 * f ** 1.5)
        def fn(phi, f=f, o=o, amp=amp):
            ya = y0(phi) + 0.145; yy = ya + (TOP - 0.004 - ya) * f; return (yy, o + rib(phi, amp, yy))
        rows.append(('r', fn))
    rows.append(('pole', 0.046))
    HC = (math.pi / 2, 1.250)                                # heart centre: front of the crown (phi, y)
    def hmask(phi, y):                                       # returns (inside_amount 0..1) via the same heart used for the patch
        return 0.0
    def col(p, n):
        ph = math.atan2(p[2], p[0]); dy = p[1] - y0(ph)
        rb = 0.5 + 0.5 * math.cos(NRIB * (ph - math.pi / 2))
        c = cuff if dy < 0.1198 else main
        if dy < 0.1198:                                       # cuff: a soft rolled shade, rib valleys darker
            return mix(_shade(c, n, 0.14, 0.12), deep(c, 0.26), 0.5 * (1 - rb) ** 1.3)
        return mix(_shade(c, n, 0.14, 0.14), deep(c, 0.36), 0.62 * (1 - rb) ** 1.2)
    R = Rows('beanie', segs, rows, col)
    pt_ = PARTS[-1]
    for j in range(7):
        for i in range(segs):
            idx = j * segs + i; ph = 2 * math.pi * i / segs; rb = 0.5 + 0.5 * math.cos(NRIB * (ph - math.pi / 2))
            pt_['C'][idx] = mix(_shade(cuff, pt_['N'][idx], 0.14, 0.12), deep(cuff, 0.26), 0.5 * (1 - rb) ** 1.3)
    for j in range(7, len(rows)):
        for i in range(segs):
            idx = j * segs + i; ph = 2 * math.pi * i / segs; rb = 0.5 + 0.5 * math.cos(NRIB * (ph - math.pi / 2))
            if idx < len(pt_['C']): pt_['C'][idx] = mix(_shade(main, pt_['N'][idx], 0.14, 0.14), deep(main, 0.36), 0.62 * (1 - rb) ** 1.2)
    # the heart, knitted into the surface: the heart outline is CLIPPED against the shell's own triangles (index space), so the patch lies exactly on them,
    # lifted 0.3 mm at its edge to 1.2 mm inside (ribs carry on through it by colour)
    Wd, Hh = 0.200, 0.118
    rad_x = float(B.egg_point(1.13, 0.0)[0]) + 0.090
    hp = heart_poly(1.0, 160)
    hxm = max(abs(q[0]) for q in hp); hy0 = min(q[1] for q in hp); hy1 = max(q[1] for q in hp)
    outl = [(q[0] / hxm, (q[1] - (hy0 + hy1) / 2) / ((hy1 - hy0) / 2)) for q in hp]
    def to_idx(ux, uy):
        phi = math.pi / 2 - (ux * Wd / 2) / rad_x; y = 1.128 + uy * Hh / 2
        ci = (phi % (2 * math.pi)) / (2 * math.pi) * segs; i0 = int(math.floor(ci)); w = ci - i0
        ys = [R.G[i0 % segs][j][1] * (1 - w) + R.G[(i0 + 1) % segs][j][1] * w for j in range(R.n)]
        j = 0
        while j < R.n - 2 and ys[j + 1] < y: j += 1
        return np.array([ci, j + (y - ys[j]) / (ys[j + 1] - ys[j])])
    def convex(pl):
        return all(cr3(pl[m - 1], pl[m], pl[(m + 1) % len(pl)]) >= -1e-6 for m in range(len(pl)))
    def orient(pl):
        A = sum(pl[k][0] * pl[(k + 1) % len(pl)][1] - pl[(k + 1) % len(pl)][0] * pl[k][1] for k in range(len(pl)))
        return pl if A > 0 else pl[::-1]
    def cr3(a_, b_, c_): return (b_[0] - a_[0]) * (c_[1] - b_[1]) - (b_[1] - a_[1]) * (c_[0] - b_[0])
    def convex_decomp(poly):                                  # ear clipping, then Hertel-Mehlhorn merging into convex pieces
        V = list(range(len(poly))); tris = []
        def inside(p, a_, b_, c_): return cr3(a_, b_, p) >= 0 and cr3(b_, c_, p) >= 0 and cr3(c_, a_, p) >= 0
        guard = 0
        while len(V) > 3 and guard < 5000:
            guard += 1
            for k in range(len(V)):
                i0, i1, i2 = V[k - 1], V[k], V[(k + 1) % len(V)]
                if cr3(poly[i0], poly[i1], poly[i2]) <= 1e-12: continue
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
                                M = A_[ka + 1:] + A_[:ka + 1]; M = M[:-1] if False else M          # starts at v ... ends at u
                                Bn = B_[kb + 2:] + B_[:kb + 1]                                     # from after u round to before ... v exclusive handled below
                                new = [A_[(ka + 1 + q) % len(A_)] for q in range(len(A_))]         # v ... u
                                new = new[:-1] + [A_[ka]]                                          # (keep u at the end)
                                ins = [B_[(kb + 2 + q) % len(B_)] for q in range(len(B_) - 2)]     # the B vertices strictly between u and v going round B
                                cand = new + ins
                                P_ = [poly[q] for q in cand]
                                if all(cr3(P_[m - 1], P_[m], P_[(m + 1) % len(P_)]) >= -1e-9 for m in range(len(P_))):
                                    pcs[x] = cand; pcs.pop(y); done = True
                                break
                        if done: break
                    if done: merged = True; break
                if merged: break
        return pcs
    H = orient([to_idx(*q) for q in outl[::3]])
    pieces = convex_decomp(H)
    halves = [[H[q] for q in pc] for pc in pieces]
    print('heart convex pieces', len(halves), [convex(h) for h in halves])
    def clip(subj, cp):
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
    pt_sh = PARTS[-1]
    allh = np.array(halves[0] + halves[1]); i_lo = int(math.floor(allh[:, 0].min())) - 1; i_hi = int(math.ceil(allh[:, 0].max())) + 1
    j_lo = max(0, int(math.floor(allh[:, 1].min())) - 1); j_hi = min(R.n - 3, int(math.ceil(allh[:, 1].max())) + 1)
    outline_pts = [to_idx(*q) for q in outl]
    def dist_edge(q):
        best = 9.0
        for m in range(len(outline_pts)):
            a_ = outline_pts[m]; b_ = outline_pts[(m + 1) % len(outline_pts)]; ab = b_ - a_; t = max(0.0, min(1.0, np.dot(q - a_, ab) / max(1e-12, np.dot(ab, ab))))
            best = min(best, np.linalg.norm(q - (a_ + ab * t)))
        return best * 0.034                                       # index units -> about metres
    HP = []; HN = []; HF = []; key = {}
    def vert(q, tri):
        (ia, ja), (ib, jb), (ic, jc) = tri
        Pa, Pb, Pc = [R.G[i % segs][j][0] for i, j in tri]; Na, Nb, Nc = [np.array(pt_sh['N'][(j * segs + (i % segs))]) for i, j in tri]
        qa, qb, qc = [np.array(t_, float) for t_ in tri]
        M = np.array([[qb[0] - qa[0], qc[0] - qa[0]], [qb[1] - qa[1], qc[1] - qa[1]]]); uv = np.linalg.solve(M, q - qa)
        p = Pa + (Pb - Pa) * uv[0] + (Pc - Pa) * uv[1]; nn = Na + (Nb - Na) * uv[0] + (Nc - Na) * uv[1]; nn = nn / np.linalg.norm(nn)
        d = dist_edge(q); lift = 0.0003 + 0.0009 * min(1.0, d / 0.010)
        P_ = p + nn * lift; kk = tuple(np.round(P_, 6))
        if kk not in key: key[kk] = len(HP); HP.append(P_)
        return key[kk]
    def pip(q):
        c = False
        for m in range(len(H)):
            a_ = H[m]; b_ = H[(m + 1) % len(H)]
            if (a_[1] > q[1]) != (b_[1] > q[1]) and q[0] < (b_[0] - a_[0]) * (q[1] - a_[1]) / (b_[1] - a_[1]) + a_[0]: c = not c
        return c
    def seg_hit(p0, p1):
        for m in range(len(H)):
            a_ = H[m]; b_ = H[(m + 1) % len(H)]
            d1 = cr3(p0, p1, a_) if False else (p1[0] - p0[0]) * (a_[1] - p0[1]) - (p1[1] - p0[1]) * (a_[0] - p0[0])
            d2 = (p1[0] - p0[0]) * (b_[1] - p0[1]) - (p1[1] - p0[1]) * (b_[0] - p0[0])
            d3 = (b_[0] - a_[0]) * (p0[1] - a_[1]) - (b_[1] - a_[1]) * (p0[0] - a_[0])
            d4 = (b_[0] - a_[0]) * (p1[1] - a_[1]) - (b_[1] - a_[1]) * (p1[0] - a_[0])
            if d1 * d2 < 0 and d3 * d4 < 0: return True
        return False
    def tri_has(sb, q):
        return cr3(sb[0], sb[1], q) >= 0 and cr3(sb[1], sb[2], q) >= 0 and cr3(sb[2], sb[0], q) >= 0
    for i in range(i_lo, i_hi + 1):
        for j in range(j_lo, j_hi + 1):
            a_, b_, c_, d_ = (i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)
            for tri in ((a_, b_, c_), (a_, c_, d_)):
                subj = [np.array(t_, float) for t_ in tri]
                if all(pip(q) for q in subj) and not any(seg_hit(subj[m], subj[(m + 1) % 3]) for m in range(3)):          # wholly inside: keep the shell triangle as it is
                    ids = [vert(q, tri) for q in subj]; HF.append(tuple(ids)); continue
                if not any(pip(q) for q in subj) and not any(seg_hit(subj[m], subj[(m + 1) % 3]) for m in range(3)) and not any(tri_has(subj, h) for h in H): continue
                for hh in halves:
                    poly = clip(subj, hh)
                    if len(poly) < 3: continue
                    if abs(sum(poly[k][0] * poly[(k + 1) % len(poly)][1] - poly[(k + 1) % len(poly)][0] * poly[k][1] for k in range(len(poly)))) < 1e-7: continue
                    ids = [vert(q, tri) for q in poly]
                    for m in range(1, len(ids) - 1):
                        if len({ids[0], ids[m], ids[m + 1]}) == 3: HF.append((ids[0], ids[m], ids[m + 1]))
    def hcol(p, n):
        ph = math.atan2(p[2], p[0]); rb = 0.5 + 0.5 * math.cos(NRIB * (ph - math.pi / 2))
        c = mix(deep(heart, 0.10), BN_RED_HI, 0.30 * max(0.0, n[1] * 0.8 + n[2] * 0.4))
        return mix(_shade(c, n, 0.06, 0.10, 0.5), deep(c, 0.42), 0.72 * (1 - rb) ** 1.1)
    HF2 = []
    for a_, b_, c_ in HF:                                      # every triangle faces outward (the clipped pieces come out in no fixed order)
        nf = np.cross(HP[b_] - HP[a_], HP[c_] - HP[a_]); cen = (HP[a_] + HP[b_] + HP[c_]) / 3
        HF2.append((a_, b_, c_) if np.dot(nf, egg_n(cen)) >= 0 else (a_, c_, b_))
    add_part('knit_heart', HP, HF2, hcol, hint=egg_hint)
    print('heart tris', len(HF))
    _pom('pom', (0.0, TOP + 0.130, -0.010), 0.124, lambda p, n: mix(deep(cuff, 0.08), cuff, 0.55 + 0.45 * n[1]), segs=20, fluff=0.014)
    sh = autofit(0.004, 0.002, (0, 1, 0), skip=('pom',))
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=0, title='Heart beanie', batch=6, fit_shift=round(sh, 4),
                desc='Soft pink chunky-rib beanie (14 strong ribs) with a thick cream fold-over cuff (front edge ~1.06, above the brows) carrying one big red heart knitted into its front (colour in the surface, raised ~1 mm) and a round cream pom.')


REG = [
    ('beret_heart', beret_heart, dict(), (0.0, TOP, 0.0)),
    ('beanie_heart', beanie_heart, dict(), (0.0, TOP, 0.0)),
]
