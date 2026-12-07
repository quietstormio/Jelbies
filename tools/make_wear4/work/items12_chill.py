"""Chill Pack art round 3 (2026-12-06): three cosy winter pieces.
  headband_knit   (head)  wide cable-knit ear-warmer headband, one closed band round the head with a twisted cross-over knot at the front
  wrist_warmers   (hands) chunky ribbed rust cuff with a cream hem at each edge (arm-local frame like watch_sport, mirrored for the other arm)
  earmuffs_fluffy (head)  two big lumpy fleece ear cups joined by a slim padded band (band path and cup centres of headphones_studio)
Built like items10: kit5 / wl helpers, vertex colours only."""
from kit5 import *
import items_other as IO
from items_other import axes, B_, GLOVE_FRAME
from items2_head import torus, eloop, hdir, thick_sheet, basis_to
import items2_other as I2O
from items_head import headband_curve, TOP
from items10 import _pom, _shade

# ============================ KNIT HEADBAND ===================================
MUSTARD = hx('#D9A11C')

def headband_knit(main=MUSTARD, **k):
    """Round 3: a beanie cuff without the crown. Same idea as beanie_chunky's cuff (rows offset along the head's own normal, a soft pillow thickest in the middle of its
    height, shallow vertical ribs) but 1.6 cm thick, closed top and bottom by a rounded rolled edge that turns back in to the head, so nothing stands off.
    Height 10.2 cm at the front and sides, 8.4 cm at the back (fits between Pip's spike rows). At the front the band gathers: it pinches to half height over about 5 cm
    and a short darker wrap goes round the pinch like the knot of a bow tie."""
    reset(); NRIB = 27; PER = 3; segs = NRIB * PER
    Y0 = 0.998                                                        # lower edge, level all round (brow line 0.9455)
    HF, HB = 0.102, 0.084                                             # height at the front / at the back
    TH = 0.016                                                        # pillow thickness (a little more where it gathers)
    SG = 0.060                                                        # width of the pinch in radians (about 5 cm across)
    SS = [0.0, 0.04, 0.12, 0.25, 0.5, 0.75, 0.88, 0.96, 1.0]         # rows up the height (fractions)
    def height(phi):
        b = max(0.0, -math.sin(phi)); b = b * b * (3 - 2 * b)
        return HF + (HB - HF) * b
    def gather(phi):
        d = ((phi - math.pi / 2 + math.pi) % (2 * math.pi)) - math.pi
        return math.exp(-(d / SG) ** 2)
    rib = lambda phi: 0.5 + 0.5 * math.cos(NRIB * phi)
    def P(phi, y, off):
        e = B.egg_point(y, phi); return e + egg_n(e) * off
    def prof(s): return max(0.0, 1.0 - abs(2 * s - 1.0) ** 3) ** (1.0 / 3.0)       # rounded-rectangle section: vertical tangent at both ends, so the edge turns in
    def lf(phi):
        H = height(phi); g = gather(phi); w = 1.0 - 0.5 * g; mid = H / 2
        t = TH * (1.0 + 0.9 * g) + 0.005 * rib(phi) * (1.0 - g)
        return [P(phi, Y0 + mid + (s * H - mid) * w, 0.003 + t * prof(s)) for s in SS]
    def col(p, n):
        phi = math.atan2(p[2], p[0]); rb = 0.5 + 0.5 * math.cos(NRIB * phi)
        c = _shade(main, n, 0.10, 0.12, 0.5)
        return mix(deep(c, 0.50), tint(c, 0.05), 0.06 + 0.94 * rb ** 0.8)
    torus('band', segs, lf, col, sharp=70)
    # the wrap round the pinch: a smooth, slightly darker loop of the same knit (front half only; its ends tuck into the pinch edges)
    NU, NV = 11, 4
    ymid = Y0 + HF / 2; a = HF * 0.25 + 0.007
    def wrap(i, j):
        psi = -math.pi / 2 + math.pi * i / (NU - 1); x = (j / (NV - 1) - 0.5) * 0.070
        phi = math.pi / 2 - x / 0.45
        off = 0.011 + 0.040 * max(0.0, math.cos(psi)) ** 0.8
        e = B.egg_point(ymid + a * math.sin(psi), phi); return e + egg_n(e) * off, egg_n(e)
    thick_sheet('wrap', wrap, NU, NV, 0.008, lambda p, n: _shade(deep(main, 0.20), n, 0.10, 0.14, 0.5), deep(main, 0.4), sharp=60)
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=0, title='Knit headband', batch=6,
                desc='Bold mustard ribbed ear-warmer headband built like a beanie cuff without the crown: a soft pillow 1.6 cm thick with 27 shallow vertical ribs and rounded rolled edges that turn in to the head, 10.2 cm tall at the front and sides and 8.4 cm at the back, lower edge y 0.998 (brows 0.9455), all round the head. At the front it gathers to half height over about 5 cm with a short darker wrap round the pinch like a bow-tie knot. The crown stays open.')

# ============================ WRIST WARMERS ===================================
RUST = hx('#BB5A36'); HEM = hx('#EBDFC6')

def wrist_warmers(**k):
    reset(); NRB = 20; PER = 3; segs = NRB * PER; sq = 0.90
    # arm-local frame exactly like watch_sport: inner radius 0.098, centred on y 0.060; width 8.8 cm (y 0.016 .. 0.104).
    # The ribs run the whole width (it is all one knit tube); the cream stripe at each edge is colour, with a rolled rim.
    rib = lambda phi: 0.5 + 0.5 * math.cos(NRB * phi)
    # (y, base radius, rib weight); WornSet keeps (rho - 0.098) as the thickness above the skin, so the ribs peak at rho 0.1245 + 0.0145
    rows = [(0.0200, 0.098, 0.0), (0.0160, 0.104, 0.0), (0.0185, 0.1105, 0.45), (0.0260, 0.1130, 1.0), (0.0345, 0.1130, 1.0), (0.0358, 0.1130, 1.0),
            (0.0480, 0.1140, 1.0), (0.0600, 0.1150, 1.0), (0.0720, 0.1140, 1.0),
            (0.0842, 0.1130, 1.0), (0.0855, 0.1130, 1.0), (0.0940, 0.1130, 1.0), (0.1015, 0.1105, 0.45), (0.1040, 0.104, 0.0), (0.1000, 0.098, 0.0)]
    def lf(phi):
        out = []
        for y, r0, w in rows:
            rr = r0 + 0.0124 * w + 0.0030 * rib(phi) * w
            out.append(np.array([rr * math.cos(phi), y, rr * math.sin(phi) * sq]))
        return out
    def col(p, n):
        y = p[1]; a = math.atan2(p[2] / sq, p[0]); rad = math.hypot(p[0], p[2] / sq)
        rb = 0.5 + 0.5 * math.cos(NRB * a)
        c = HEM if (y < 0.0352 or y > 0.0848) else RUST
        return mix(deep(c, 0.34 if c is RUST else 0.22), mix(c, tint(c, 0.06), 0.5), 0.5 + 0.5 * math.cos(math.pi * rb)) if rad > 0.1 else deep(c, 0.3)
    torus('cuff', segs, lf, col, sharp=70)
    return dict(anchor='wrist', slot='hands', tags=['cute', 'sweet'], price=0, title='Wrist warmers', batch=6,
                desc='Chunky ribbed knit wrist warmers in terracotta rust with a cream stripe at each edge: one complete tube of 20 whole painted ribs (painted; 3 mm relief), 8.8 cm wide along the arm (twice the sport watch strap), inner radius 0.098, ribs peak at radius 0.129 (3.5 cm off the skin with the 4 mm fit gap). Authored for the +x arm in the arm-local frame like the sport watch; mirrored by the carry for the -x arm.',
                anchor_rest=[float(v) for v in B_], authored_local=True, local_frame=I2O.LOCAL)

# ============================ FLUFFY EARMUFFS =================================
FLEECE = hx('#F6F0E4'); BAND_C = hx('#D9876B')

def earmuffs_fluffy(**k):
    reset()
    # slim padded band: the same path as headphones_studio's band (over the crown from side to side), starting inside the cups
    pts = headband_curve(zoff=0.0, y_start=0.955, off=0.029)
    path = pts[:11] + pts[11:][::-1]
    path = [np.array(q, float) for q in path]; sm = [path[0]]                      # one Chaikin pass: a smooth arch, ends kept
    for a_, b_ in zip(path[:-1], path[1:]): sm += [0.75 * a_ + 0.25 * b_, 0.25 * a_ + 0.75 * b_]
    path = sm + [path[-1]]
    tube_curve("band", path, 0.031, 8, lambda p, n: _shade(BAND_C, n, 0.12, 0.10, 0.5), cap=True, flat=0.74)
    NG = 13; CY = 0.90; RX = 0.140; RY = 0.150
    for s in (-1, 1):
        phi0 = 0.0 if s > 0 else math.pi
        rr = random.Random(7 + (s > 0))
        bumps = [(rr.uniform(-0.85, 0.85), rr.uniform(-0.85, 0.85), rr.uniform(0.7, 1.0)) for _ in range(30)]
        def grid(i, j, s=s, phi0=phi0, bumps=bumps):
            a = -1 + 2 * i / (NG - 1); b = -1 + 2 * j / (NG - 1)
            x = a * math.sqrt(1 - b * b / 2); y = b * math.sqrt(1 - a * a / 2)           # square -> disc
            rho = min(1.0, math.hypot(x, y))
            e0 = B.egg_point(CY, phi0); dz = RX * x * (1 if s > 0 else -1)
            hd = float(B.halfDepth((CY - B.lift) / B.bodyH))
            phi = phi0 + dz / hd
            e = B.egg_point(CY + RY * y, phi); n = egg_n(e)
            lump = 0.0
            for bx, by, ba in bumps:
                d2 = (x - bx) ** 2 + (y - by) ** 2; lump += ba * math.exp(-d2 / 0.030)
            dome = (1 - rho ** 3) ** 0.45
            off = 0.019 + 0.072 * dome + 0.024 * min(lump, 1.2) * (0.35 + 0.65 * dome) + 0.004 * math.sin(9 * x + 5 * y)
            return e + n * off, n
        thick_sheet('cup%+d' % s, grid, NG, NG, 0.014, lambda p, n: mix(deep(FLEECE, 0.26), tint(FLEECE, 0.05), 0.15 + 0.85 * min(1.0, max(0.0, (math.sqrt(p[0] ** 2 + p[2] ** 2) - 0.0) * 0 + 0.5 + 0.5 * n[1] * 0.3 + 0.5 * abs(n[0]) * 0.8))), deep(FLEECE, 0.3), sharp=80)
    return dict(anchor='head_top', slot='head', tags=['cute', 'sweet'], price=0, title='Fluffy earmuffs', batch=6,
                desc='Two big lumpy sky-blue fleece ear cups on the head sides at y 0.90 (the headphones\' cup positions), conforming to the head, joined by a slim padded cream band over the crown (the headphones\' band path).')

REG = [
    ('headband_knit', headband_knit, dict(), (0.0, TOP, 0.0)),
    ('wrist_warmers', wrist_warmers, dict(), tuple(float(v) for v in B_)),
    ('earmuffs_fluffy', earmuffs_fluffy, dict(), (0.0, TOP, 0.0)),
]
