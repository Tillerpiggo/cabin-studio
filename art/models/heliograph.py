"""Heliograph: pearls, mirrors and the machines that aim light at them, in a very large dark hall."""
import itertools, math
import bmesh
import numpy as np
from kit import *

W = light
STEEL, DARK, BRASS = W(0xb9c3d1), W(0x1a1e26), W(0xd9b67c)
# The places Sources/Heliograph.swift knows: the overhead ring, the cage and the edge of the stage.
RING, CAGE, EDGE = 5.4, 3.55, 11.0
# The rings that the pearls hang in at rest. The floor shows them.
PEARLS = (2.2, 4.1, 6.0, 7.9, 9.8)


# ---------------------------------------------------------------- machined parts

def turned(profile, around=64, material=0, wave=None, **k):
    """A part from the lathe whose outline closes on itself, so that it is solid."""
    p = np.asarray(profile, float)
    n, w = len(p), np.arange(around) / around * TAU
    r, z = np.repeat(p[:, :1], around, 1), np.repeat(p[:, 1:2], around, 1)
    if wave is not None:
        r = wave(r, z, np.repeat(w[None], n, 0))
    points = np.stack([r * np.cos(w), r * np.sin(w), z], -1).reshape(-1, 3)
    return Clay(points, grid(n, around, True, True), material, **k)


def plug(profile, around=48, material=0, **k):
    """The same for parts without a hole: the outline starts and ends on the axis."""
    p = np.asarray(profile, float)
    c = lathe(p[1:-1], around, material, **k)
    n, m = len(c.points), len(p) - 2
    ends = Clay([(0, 0, p[0, 1]), (0, 0, p[-1, 1])], [], material, **{x: v for x, v in k.items() if np.ndim(v) < 1 or (x == "color" and np.ndim(v) == 1)})
    out = c + ends
    out.faces += [(n, j, (j + 1) % around) for j in range(around)] + [(n + 1, (m - 1) * around + (j + 1) % around, (m - 1) * around + j) for j in range(around)]
    out.material += [material] * (2 * around)
    return out


def block(sx, sy, sz, b=0.004, material=0, **k):
    """A box with chamfered edges."""
    h, points, at = np.array([sx, sy, sz]) / 2, [], {}
    for s in itertools.product((-1, 1), repeat=3):
        for a in range(3):
            p = np.array(s) * (h - b)
            p[a] = s[a] * h[a]
            at[s, a] = len(points)
            points.append(p)
    faces = [tuple(at[s, a] for a in range(3)) for s in itertools.product((-1, 1), repeat=3)]
    for a in range(3):
        u, v = (a + 1) % 3, (a + 2) % 3

        def corner(x, y, z):
            s = [0, 0, 0]
            s[a], s[u], s[v] = x, y, z
            return tuple(s)
        for x in (-1, 1):
            faces.append(tuple(at[corner(x, y, z), a] for y, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))))
        for y, z in itertools.product((-1, 1), repeat=2):
            faces.append((at[corner(-1, y, z), u], at[corner(1, y, z), u], at[corner(1, y, z), v], at[corner(-1, y, z), v]))
    return Clay(points, faces, material, **k)


def bar(path, wide, thick, side, material=0, **k):
    """A flat bar with chamfered edges along a curve. `side` is the way its width lies."""
    path = np.asarray(path, float)
    n = len(path)
    t = unit(np.gradient(path, axis=0))
    s = np.broadcast_to(np.asarray(side, float), (n, 3))
    s = unit(s - t * (t * s).sum(-1, keepdims=True))
    u = np.cross(t, s)
    a, b = np.broadcast_to(np.asarray(wide, float), (n,))[:, None] / 2, np.broadcast_to(np.asarray(thick, float), (n,))[:, None] / 2
    c = np.minimum(a, b) * 0.4
    ring = [(a - c, b), (c - a, b), (-a, b - c), (-a, c - b), (c - a, -b), (a - c, -b), (a, c - b), (a, b - c)]
    points = np.stack([path + s * x + u * y for x, y in ring], 1).reshape(-1, 3)
    faces = grid(n, 8, wrap_v=True) + [tuple(range(8)), tuple(range((n - 1) * 8, n * 8))]
    c = Clay(points, faces, material, **k)
    c.along = np.repeat(np.linspace(0, 1, n), 8)
    return c


def hoop(radius, thick, around=180, sides=8, material=0, **k):
    """A round tube bent into a ring."""
    a = np.arange(sides) / sides * TAU
    return turned(np.stack([radius + thick * np.cos(a), thick * np.sin(a)], 1), around, material, **k)


def rod(a, b, radius, sides=8, material=0, **k):
    return tube(np.array([a, b], float), radius, sides, material=material, **k)


def bolts(count, radius, z, size, material=0, offset=0.0, **k):
    """Hexagonal heads around a circle."""
    out = []
    for i in range(count):
        a = (i + offset) * TAU / count
        out.append(plug([(0, z), (size, z), (size, z + size * 0.7), (size * 0.8, z + size), (0, z + size)], 6, material, **k).move(radius * math.cos(a), radius * math.sin(a), 0))
    return out


def machined(*more):
    """Bright metal, dark metal, a warm accent, then what the part needs besides."""
    return [paint("Steel", closed=True, metal=1, rough=0.24), paint("Dark metal", closed=True, metal=0.9, rough=0.36), paint("Brass", closed=True, metal=1, rough=0.20)] + list(more)


# ---------------------------------------------------------------- what hangs in the air

def pearl():
    parts = [ball(0.150, 3, 0, color=1, glow=1)]
    # One fine hoop stands around the glass, and the line holds it at the top. It takes a little light from
    # the core, the same all over: a glow that changes within a pixel would turn dark at the edges.
    w, t = 0.026, 0.016
    hoop_ = [(0.497, -w), (0.497 + t, -w), (0.501 + t, 0.004 - w), (0.501 + t, w - 0.004), (0.497 + t, w), (0.497, w)]
    parts.append(turned(hoop_, 112, 1, color=STEEL, glow=0.16).turn(math.pi / 2, "x"))
    parts.append(plug([(0, 0.500), (0.038, 0.500), (0.044, 0.506), (0.044, 0.524), (0.036, 0.530), (0.024, 0.534), (0.024, 0.556), (0.018, 0.562), (0.010, 0.566), (0.010, 0.60), (0, 0.60)], 24, 1, color=BRASS, glow=0.05))
    place("Pearl", join(parts), [paint("Core", closed=True, rough=0.4, skin=0xffffff, thin=1), paint("Hoop", closed=True, metal=1, rough=0.20)], sharp=32)
    return {"title": "Pearl"}


def bulb():
    """The glass around a pearl. It is a model of its own, so that light can draw its outline alone."""
    place("Bulb", ball(0.5, 4, 0, color=W(0xf4f8ff), glow=1), [paint("Glass", closed=True, rough=0.03, glass=True, alpha=0.75)])
    return {"title": "Bulb"}


def mirror():
    """Turns around the x axis. The middle of its face is the origin, and it looks to the front."""
    r = np.linspace(0, 1, 9)
    # Hollow enough that what it mirrors changes from side to side.
    dish = lambda r: 0.034 * (r / 0.452) ** 2 - 0.014
    face = [(0, dish(0))] + [(0.452 * x, dish(0.452 * x)) for x in r[1:]] + [(0.452, -0.017), (0, -0.017)]
    parts = [plug(face, 72, 3, color=1, glow=0.05)]
    rim = [(0.446, -0.044), (0.474, -0.044), (0.482, -0.036), (0.482, 0.018), (0.476, 0.024), (0.468, 0.026), (0.456, 0.016), (0.450, 0.010), (0.446, 0.0)]
    parts.append(turned(rim, 128, 0, color=STEEL, glow=0))
    parts += bolts(12, 0.466, 0.0245, 0.0060, 1, 0.5, color=DARK * 0.8, glow=0)
    # Its edge is frosted glass, which takes up light and shows it on every side.
    parts.append(turned([(0.480, -0.018), (0.497, -0.018), (0.503, -0.012), (0.503, 0.012), (0.497, 0.018), (0.480, 0.018)], 144, 4, color=W(0xe8f0ff), glow=1))
    # The back: a plate with ribs and a hub, seen when it turns over.
    parts.append(plug([(0, -0.030), (0.448, -0.030), (0.448, -0.018), (0, -0.018)], 72, 1, color=DARK * 2.2, glow=0))
    for k in range(12):
        rib = np.array([(0.085, 0, -0.040), (0.25, 0, -0.045), (0.440, 0, -0.034)])
        parts.append(bar(rib, 0.014, [0.040, 0.030, 0.012], (0, 1, 0), 0, color=STEEL * 0.8, glow=0).turn(k * TAU / 12 + TAU / 24))
    parts.append(turned([(0.255, -0.050), (0.270, -0.050), (0.270, -0.030), (0.255, -0.030)], 72, 0, color=STEEL * 0.8, glow=0))
    parts.append(plug([(0, -0.074), (0.040, -0.074), (0.048, -0.068), (0.060, -0.066), (0.085, -0.060), (0.092, -0.052), (0.092, -0.028), (0, -0.028)], 40, 0, color=STEEL, glow=0))
    parts += bolts(6, 0.072, -0.070, 0.008, 2, color=BRASS, glow=0)
    parts.append(turned([(0.050, -0.076), (0.056, -0.076), (0.056, -0.060), (0.050, -0.060)], 40, 2, color=BRASS, glow=0.0))
    # Pins it turns on.
    for side in (-1, 1):
        parts.append(plug([(0, 0.485), (0.030, 0.485), (0.030, 0.522), (0.022, 0.528), (0.022, 0.560), (0, 0.560)], 24, 2, color=BRASS, glow=0).turn(side * math.pi / 2, "y").move(0, 0, -0.012))
    whole = join(parts).turn(math.pi / 2, "x")
    place("Mirror", whole, machined(paint("Mirror", closed=True, metal=1, rough=0.03), paint("Frosted edge", closed=True, rough=0.45)), sharp=32)
    return {"title": "Mirror"}


def yoke():
    """The fork a mirror hangs in. It only turns around the line it hangs on."""
    a = np.linspace(-0.10, math.pi + 0.10, 45)
    arc = np.stack([0.566 * np.cos(a), 0 * a, 0.566 * np.sin(a)], 1)
    wide = 0.046 + 0.030 * np.exp(-((a - math.pi / 2) / 0.22) ** 2) + 0.018 * (np.exp(-((a + 0.02) / 0.10) ** 2) + np.exp(-((a - math.pi - 0.02) / 0.10) ** 2))
    parts = [bar(arc, wide, 0.015, (0, 1, 0), 0, color=STEEL, glow=0)]
    for side in (-1, 1):
        parts.append(plug([(0, 0.552), (0.038, 0.552), (0.038, 0.586), (0.032, 0.592), (0.020, 0.592), (0.016, 0.586), (0, 0.586)], 28, 1, color=DARK, glow=0).turn(side * math.pi / 2, "y"))
    top = [(0, 0.562), (0.050, 0.562), (0.050, 0.592), (0.042, 0.600), (0.030, 0.602), (0.030, 0.640), (0.040, 0.646), (0.040, 0.668), (0.026, 0.676), (0.012, 0.680), (0.012, 0.760), (0.018, 0.766), (0.018, 0.800), (0.008, 0.810), (0, 0.810)]
    parts.append(plug(top, 32, 1, color=DARK * 1.4, glow=0))
    parts.append(turned([(0.029, 0.612), (0.034, 0.612), (0.034, 0.630), (0.029, 0.630)], 32, 2, color=BRASS, glow=0))
    place("Yoke", join(parts), machined(), sharp=32)
    return {"title": "Mirror Yoke"}


def head():
    """A projector. It looks to the front and turns around the origin."""
    body = [(0, -0.400), (0.088, -0.400), (0.100, -0.392), (0.104, -0.376), (0.104, -0.342), (0.118, -0.338), (0.118, -0.300)]
    for k in range(10):
        z = -0.296 + 0.026 * k
        body += [(0.120, z), (0.186, z + 0.001), (0.189, z + 0.004), (0.189, z + 0.008), (0.186, z + 0.011), (0.120, z + 0.012)]
    body += [(0.150, -0.030), (0.166, -0.024), (0.170, -0.018), (0.170, 0.098), (0.166, 0.102), (0.166, 0.110), (0.170, 0.114), (0.170, 0.150), (0.150, 0.156), (0, 0.156)]
    parts = [plug(body, 72, 1, color=DARK * 1.3, glow=0)]
    # A focus ring one could hold, then the hood.
    knurl = lambda r, z, w: r - 0.004 * (np.cos(w * 44) > 0.1) * (r > 0.181)
    parts.append(turned([(0.140, 0.158), (0.176, 0.158), (0.182, 0.164), (0.182, 0.206), (0.176, 0.212), (0.140, 0.212)], 176, 0, wave=knurl, color=STEEL, glow=0))
    parts.append(turned([(0.128, 0.200), (0.160, 0.214), (0.176, 0.220), (0.180, 0.226), (0.180, 0.330), (0.174, 0.338), (0.162, 0.338), (0.156, 0.330), (0.142, 0.262), (0.132, 0.240)], 72, 1, color=DARK, glow=0))
    parts.append(turned([(0.1765, 0.300), (0.1825, 0.300), (0.1825, 0.312), (0.1765, 0.312)], 72, 2, color=BRASS, glow=0))
    u = np.linspace(0, 1, 9)
    lens = [(0, 0.278)] + [(0.133 * x, 0.278 - 0.042 * x * x) for x in u[1:]] + [(0.133, 0.215), (0, 0.215)]
    parts.append(plug(lens, 56, 3, color=W(0x1a2440), glow=0))
    r = np.linalg.norm(parts[-1].points[:, :2], axis=1)
    parts[-1].glow = 0.18 + 0.82 * smooth(0.12, 0.0, r)
    # A rail with a grip on top, plugs behind, and the pins it turns on.
    for x in (-0.055, 0.055):
        parts.append(block(0.014, 0.020, 0.052, 0.003, 0, color=STEEL, glow=0).turn(-math.pi / 2, "x").move(x * 0, 0, 0).turn(math.pi / 2, "x").move(x, 0.176, 0.050))
    grip = spline([(0, 0.166, -0.010), (0, 0.232, 0.010), (0, 0.240, 0.050), (0, 0.232, 0.100), (0, 0.166, 0.118)], 22)
    parts.append(bar(grip, 0.040, 0.012, (1, 0, 0), 0, color=STEEL, glow=0))
    for x, y, s in ((0.045, 0.030, 0.020), (-0.045, 0.030, 0.020), (0, -0.040, 0.026)):
        parts.append(plug([(0, -0.432), (s * 0.8, -0.432), (s, -0.428), (s, -0.398), (0, -0.398)], 20, 0, color=STEEL, glow=0).move(x, y, 0))
    for side in (-1, 1):
        parts.append(plug([(0, 0.160), (0.052, 0.160), (0.052, 0.186), (0.040, 0.192), (0.040, 0.215), (0, 0.215)], 32, 0, color=STEEL, glow=0).turn(side * math.pi / 2, "y"))
    parts.append(ball(0.0065, 1, 4, color=1, glow=1).move(0.062, 0.062, -0.396))
    whole = join(parts).turn(math.pi / 2, "x")
    place("Projector", whole, machined(paint("Lens", closed=True, rough=0.06, coat=1), paint("Pilot light", closed=True, rough=0.4, glow=0xff5a3c, strength=1.2)), sharp=32)
    return {"title": "Projector"}


def base():
    """What a projector stands in. It turns around the upright axis; the head's pins sit 0.52 up."""
    parts = [plug([(0, 0.012), (0.235, 0.012), (0.262, 0.016), (0.268, 0.024), (0.268, 0.052), (0.258, 0.064), (0.205, 0.072), (0.198, 0.080), (0.198, 0.096), (0.190, 0.104), (0, 0.104)], 72, 1, color=DARK * 1.2, glow=0)]
    parts.append(turned([(0.2665, 0.034), (0.2715, 0.034), (0.2715, 0.042), (0.2665, 0.042)], 72, 2, color=BRASS, glow=0))
    parts += bolts(8, 0.232, 0.064, 0.010, 0, 0.5, color=STEEL, glow=0)
    for k in range(3):
        parts.append(plug([(0, 0), (0.030, 0), (0.034, 0.004), (0.034, 0.016), (0, 0.016)], 20, 1, color=DARK * 0.5, glow=0).move(0.20 * math.cos(k * TAU / 3), 0.20 * math.sin(k * TAU / 3), 0))
    for side in (-1, 1):
        path = spline([(side * 0.05, 0, 0.122), (side * 0.18, 0, 0.126), (side * 0.236, 0, 0.170), (side * 0.242, 0, 0.30), (side * 0.242, 0, 0.545)], 36)
        u = np.linspace(0, 1, 36)
        parts.append(bar(path, 0.110 - 0.040 * smooth(0.2, 0.75, u) + 0.030 * smooth(0.85, 1.0, u), 0.020, (0, 1, 0), 0, color=STEEL * 0.85, glow=0))
        knob = lambda r, z, w: r - 0.004 * (np.cos(w * 18) > 0) * (r > 0.053)
        parts.append(turned([(0.0005, 0.250), (0.034, 0.250), (0.034, 0.258), (0.054, 0.260), (0.054, 0.284), (0.048, 0.290), (0.0005, 0.290)], 72, 1, wave=knob, color=DARK, glow=0).turn(side * math.pi / 2, "y").move(0, 0, 0.52))
        parts.append(turned([(0.018, 0.2895), (0.030, 0.2895), (0.030, 0.293), (0.018, 0.293)], 32, 2, color=BRASS, glow=0).turn(side * math.pi / 2, "y").move(0, 0, 0.52))
    # Its cable runs off over the floor.
    path = spline([(0.0, 0.24, 0.045), (0.02, 0.32, 0.03), (0.10, 0.46, 0.014), (0.05, 0.66, 0.012), (-0.10, 0.86, 0.012), (-0.06, 1.15, 0.012)], 46)
    parts.append(tube(path, 0.012, 8, material=3, color=W(0x0b0c10), glow=0))
    place("Projector Stand", join(parts), machined(paint("Rubber", closed=True, rough=0.7)), sharp=32)
    return {"title": "Projector Stand"}


def truss():
    """The ring overhead: four tubes, laced, with a clamp for every lamp."""
    half, bays, parts = 0.14, 72, []
    corners = [(RING - half, half), (RING + half, half), (RING + half, -half), (RING - half, -half)]
    for r, z in corners:
        parts.append(hoop(r, 0.022, 216, 7, 0, color=STEEL, glow=0).move(0, 0, z))

    def at(c, k):
        r, z = corners[c % 4]
        a = k * TAU / bays
        return np.array([r * math.cos(a), r * math.sin(a), z])
    for k in range(bays):
        for c in range(4):
            parts.append(rod(at(c, k), at(c + 1, k), 0.0105, 5, 0, color=STEEL * 0.9, glow=0))
            parts.append(rod(at(c + (k % 2), k), at(c + 1 - (k % 2), k + 1), 0.0105, 5, 0, color=STEEL * 0.9, glow=0))
    for k in range(24):
        a = k * TAU / 24
        parts.append(block(0.36, 0.055, 0.016, 0.004, 1, color=DARK * 1.4, glow=0).move(RING, 0, -half - 0.020).turn(a))
    # Eight joints, bolted, and the wires' eyes on them.
    for k in range(8):
        a = (k + 0.5) * TAU / 8 + TAU / 144
        for s in (-1, 1):
            for r, z in corners:
                parts.append(block(0.070, 0.018, 0.070, 0.005, 1, color=DARK * 1.4, glow=0).move(r, s * 0.012, z).turn(a))
        parts.append(turned([(0.030, -0.010), (0.046, -0.010), (0.046, 0.010), (0.030, 0.010)], 20, 2, color=BRASS, glow=0).turn(math.pi / 2, "x").move(RING, 0, half + 0.055).turn(a))
    place("Truss Ring", join(parts), machined(), sharp=32)
    return {"title": "Truss Ring"}


def lamp():
    """A small lamp that hangs from its clamp and looks down."""
    parts = [plug([(0, 0), (0.030, 0), (0.030, -0.018), (0.012, -0.022), (0.012, -0.046), (0, -0.046)], 20, 1, color=DARK, glow=0)]
    a = np.linspace(-0.25, math.pi + 0.25, 25)
    parts.append(bar(np.stack([0.088 * np.cos(a), 0 * a, -0.130 + 0.088 * np.sin(a)], 1), 0.026, 0.007, (0, 1, 0), 0, color=STEEL, glow=0))
    can = [(0, -0.075), (0.040, -0.075), (0.050, -0.082), (0.050, -0.090), (0.066, -0.092), (0.066, -0.098), (0.050, -0.100), (0.050, -0.106), (0.066, -0.108), (0.066, -0.114), (0.054, -0.116),
           (0.070, -0.124), (0.074, -0.130), (0.074, -0.225), (0.070, -0.232), (0.064, -0.232), (0.060, -0.214), (0, -0.214)]
    parts.append(plug(can, 40, 1, color=DARK * 1.5, glow=0))
    parts.append(turned([(0.0735, -0.205), (0.0765, -0.205), (0.0765, -0.212), (0.0735, -0.212)], 40, 2, color=BRASS, glow=0))
    lens = plug([(0, -0.226), (0.030, -0.224), (0.052, -0.217), (0.060, -0.211), (0, -0.211)], 32, 3, color=W(0x223052), glow=1)
    parts.append(lens)
    place("Lamp", join(parts), machined(paint("Lens", closed=True, rough=0.08, coat=1)), sharp=32)
    return {"title": "Stage Lamp"}


def cup():
    """A lens sunk into the floor, from which a beam stands up."""
    parts = [turned([(0.052, 0.000), (0.098, 0.000), (0.096, 0.007), (0.088, 0.011), (0.066, 0.011), (0.056, 0.005)], 48, 0, color=STEEL, glow=0)]
    parts += bolts(6, 0.078, 0.0095, 0.005, 1, color=DARK, glow=0)
    parts.append(plug([(0, 0.000), (0.055, 0.000), (0.054, 0.003), (0.036, 0.009), (0.018, 0.0115), (0, 0.012)], 32, 3, color=W(0x223052), glow=1))
    place("Floor Lens", join(parts), machined(paint("Lens", closed=True, rough=0.08, coat=1)), sharp=32)
    return {"title": "Floor Lens"}


# ---------------------------------------------------------------- the crystal

def cut(points, material, colors, glows, rng, rare=2):
    """The hull of some points as a gem: every facet stands alone and has its own light. The higher `rare`, the fewer are bright."""
    b = bmesh.new()
    for p in points:
        b.verts.new([float(x) for x in p])
    bmesh.ops.remove_doubles(b, verts=b.verts, dist=1e-4)
    made = bmesh.ops.convex_hull(b, input=b.verts)
    bmesh.ops.delete(b, geom=list({x for x in made["geom_interior"] + made["geom_unused"] if isinstance(x, bmesh.types.BMVert)}), context="VERTS")
    bmesh.ops.dissolve_limit(b, angle_limit=math.radians(1.5), verts=b.verts, edges=b.edges)
    out, heart = [], np.mean(np.asarray(points, float), 0)
    for f in b.faces:
        p = np.array([v.co[:] for v in f.verts])
        n = np.cross(p[1] - p[0], p[2] - p[0])
        if np.dot(n, p.mean(0) - heart) < 0:
            p = p[::-1]
        m = material if isinstance(material, int) else material[int(rng.integers(len(material)))]
        out.append(Clay(p, [tuple(range(len(p)))], m, color=mix(colors[0], colors[1], rng.random()), glow=mix(glows[0], glows[1], rng.random() ** rare)))
    b.free()
    return join(out)


def facets(rows, turn=0.0):
    """The corners of the stone whose facets look these ways: rows of (how many, how far up, offset, how far out)."""
    ways = []
    for n, up, o, far in rows:
        for k in range(n):
            a, e = (k + o) * TAU / n + turn, math.radians(up)
            ways.append(np.array([math.cos(a) * math.cos(e), math.sin(a) * math.cos(e), math.sin(e)]) / far)
    b = bmesh.new()
    for p in ways:
        b.verts.new(p)
    bmesh.ops.convex_hull(b, input=b.verts)
    out = []
    for f in b.faces:
        p = [np.array(v.co[:]) for v in f.verts][:3]
        out.append(np.linalg.solve(np.array(p), np.ones(3)))
    b.free()
    return out


def gem():
    """A crystal ball cut in rows. Its outside is glass, and fires of every color sleep inside."""
    rng = np.random.default_rng(5)
    stone = [(1, 90, 0, 0.90), (8, 61, 0, 0.955), (16, 37, 0.5, 0.985), (16, 12.5, 0, 1), (16, -12.5, 0.5, 1), (16, -37, 0, 0.985), (8, -61, 0.5, 0.955), (1, -90, 0, 0.90)]
    size = lambda k: [(n, up, o, far * k) for n, up, o, far in stone]
    fine = [(1, 90, 0, 1)] + [(n, up, o, 1) for n, up, o in ((9, 70, 0), (16, 51, 0.5), (22, 33, 0), (26, 16, 0.5), (28, 0, 0), (26, -16, 0.5), (22, -33, 0), (16, -51, 0.5), (9, -70, 0))] + [(1, -90, 0, 1)]
    parts = [cut(facets([(n, up, o, far * 0.20) for n, up, o, far in fine], 0.33), [0, 1, 2, 3, 4, 5], (W(0x8fa6c8), W(0xffffff)), (0.0, 1.0), rng, 5),
             cut(facets(size(0.39), 0.16), 6, (W(0x9fb4d6), W(0xffffff)), (0.0, 0.7), rng),
             cut(facets(size(0.50)), 7, (W(0xc8d8f0), W(0xffffff)), (0.0, 0.5), rng)]
    fires = [paint("Fire %d" % (i + 1), rough=0.10, metal=0.9, glow=c, strength=6, played=1) for i, c in enumerate((0xff2a1a, 0xff8a10, 0xffe030, 0x30ff60, 0x20a0ff, 0x8a30ff))]
    place("Crystal", join(parts), fires + [paint("Inside", rough=0.04, glass=True, alpha=0.60), paint("Outside", rough=0.03, glass=True, alpha=0.70)])
    return {"title": "Crystal"}


def ring():
    """One of the rings around the crystal, with marks of degrees on both sides. It turns on its two pins."""
    w, t = 0.026, 0.020
    parts = [turned([(1 - t, -w), (1 - t + 0.004, -w - 0.003), (1 - 0.004, -w - 0.003), (1, -w), (1, w), (1 - 0.004, w + 0.003), (1 - t + 0.004, w + 0.003), (1 - t, w)], 180, 0, color=STEEL, glow=0)]
    for k in range(72):
        long = 0.020 if k % 6 == 0 else 0.011
        for side in (-1, 1):
            parts.append(block(0.0025, 0.0035 if k % 6 else 0.006, long, 0.0005, 1, color=DARK * 0.6, glow=0).move(1.0, 0, side * (w - long / 2)).turn(k * TAU / 72))
    for side in (-1, 1):
        parts.append(plug([(0, 0.965), (0.020, 0.965), (0.024, 0.972), (0.024, 0.984), (0.036, 0.988), (0.040, 0.996), (0.040, 1.012), (0.034, 1.018), (0.018, 1.020), (0.018, 1.060), (0, 1.060)], 28, 2, color=STEEL, glow=0).turn(side * math.pi / 2, "y"))
    place("Graduated Ring", join(parts), [paint("Silver", closed=True, metal=1, rough=0.28), paint("Marks", closed=True, metal=0.5, rough=0.5), paint("Steel", closed=True, metal=1, rough=0.22)], sharp=32)
    return {"title": "Graduated Ring"}


# ---------------------------------------------------------------- the place

def dial():
    """Metal laid into the floor: rings, marks like those of an instrument, and the star the beams draw."""
    parts, up = [], 0.004

    def flat(r0, r1, a0=0.0, a1=TAU, n=216, tone=STEEL, glow=1.0, z=up):
        whole = a1 - a0 > TAU - 1e-6
        f = lambda u, v: (mix(r0, r1, u) * np.cos(a0 + v * (a1 - a0)), mix(r0, r1, u) * np.sin(a0 + v * (a1 - a0)), 0 * u + z)
        c = sheet(f, 2, n, 0, wrap_v=whole, color=tone, glow=glow)
        c.along[:] = (r0 + r1) / 2 / EDGE
        return c

    def strip(a, b, wide, tone=STEEL, glow=1.0, cuts=12, z=up):
        a, b = np.array(a, float), np.array(b, float)
        side = np.array([a[1] - b[1], b[0] - a[0]]) / np.linalg.norm(b - a) * wide / 2
        f = lambda u, v: tuple((a + (b - a) * u[..., None] + side * (v[..., None] * 2 - 1))[..., i] for i in range(2)) + (0 * u + z,)
        c = sheet(f, cuts, 2, 0, color=tone, glow=glow)
        c.along = np.linalg.norm(c.points[:, :2], axis=1) / EDGE
        return c
    polar = lambda r, a: (r * math.cos(a), r * math.sin(a))
    for r0, r1, tone in ((0.62, 0.66, BRASS), (0.70, 0.71, STEEL), (CAGE - 0.17, CAGE - 0.155, STEEL), (CAGE + 0.155, CAGE + 0.17, STEEL), (RING - 0.02, RING + 0.02, BRASS), (RING + 0.10, RING + 0.11, STEEL),
                         (7.02, 7.03, STEEL), (7.44, 7.48, STEEL)) + tuple((r - 0.009, r + 0.009, STEEL) for r in PEARLS):
        parts.append(flat(r0, r1, tone=tone))
    # A scale around the edge, longer marks where the mirrors hang.
    for k in range(360):
        a = k * TAU / 360
        if k % 30 == 0:
            parts.append(strip(polar(6.90, a), polar(7.46, a), 0.030, BRASS, cuts=2))
        elif k % 5 == 0:
            parts.append(strip(polar(7.12, a), polar(7.45, a), 0.014, cuts=2))
        else:
            parts.append(strip(polar(7.30, a), polar(7.45, a), 0.008, STEEL * 0.8, cuts=2))
    for k in range(24):
        a = (k + 0.5) * TAU / 24
        parts.append(strip(polar(CAGE - 0.07, a), polar(CAGE + 0.07, a), 0.010, cuts=2))
    for k in range(12):
        a, b = k * TAU / 12, (k + 5) * TAU / 12
        parts.append(strip(polar(RING - 0.02, a), polar(RING - 0.02, b), 0.012, STEEL * 0.9, cuts=26, z=up - 0.0012))
        parts.append(flat(0.0, 0.055, n=20, tone=BRASS, z=up + 0.001).move(*polar(RING, a), 0))
        parts[-1].along[:] = RING / EDGE
    # A low curb where the stage ends.
    parts.append(turned([(EDGE - 0.13, 0), (EDGE + 0.13, 0), (EDGE + 0.13, 0.055), (EDGE + 0.105, 0.075), (EDGE - 0.105, 0.075), (EDGE - 0.13, 0.055)], 240, 1, color=DARK * 1.6, glow=0))
    parts.append(turned([(EDGE - 0.136, 0.026), (EDGE - 0.128, 0.026), (EDGE - 0.128, 0.034), (EDGE - 0.136, 0.034)], 240, 2, color=1, glow=1))
    parts[-1].along[:] = 1
    place("Stage Floor", join(parts), [paint("Inlay", metal=1, rough=0.26), paint("Curb", closed=True, metal=0.7, rough=0.30), paint("Light line", closed=True, rough=0.5)], sharp=32)
    return {"title": "Stage Floor"}


def hall():
    """The hall: ribs that rise into the dark and steps around, with small lights to measure it by."""
    count, parts = 40, []
    spine = spline([(31, 0), (31, 7), (30.8, 14), (28.6, 21.5), (23.0, 27.5), (14.5, 31.5), (6.0, 33.0)], 40)
    stone = W(0x3a4252)
    for k in range(count):
        a = (k + 0.5) * TAU / count
        path = np.stack([spine[:, 0], 0 * spine[:, 0], spine[:, 1]], 1)
        u = np.linspace(0, 1, 40)
        rib = bar(path, 0.95 - 0.45 * u, 1.9 - 1.1 * u, (0, 1, 0), 0, color=stone)
        # Lamps at its foot wash up the side that looks to the middle.
        inner = np.tile([0.15, 0.15, 0.1, 0.8, 1.0, 1.0, 0.8, 0.1], 40)
        rib.glow = inner * np.exp(-np.repeat(spine[:, 1], 8) / 6.5) * 0.55
        parts.append(rib.turn(a))
        parts.append(block(0.10, 0.30, 0.05, 0.01, 1, color=1, glow=1).move(29.75, 0, 0.62 + 2.1).turn(a))
    for r, z, w, h in ((30.4, 9.0, 0.5, 0.45), (30.3, 16.2, 0.45, 0.40), (6.0, 33.0, 0.7, 0.8)):
        parts.append(turned([(r - w, z - h), (r + w, z - h), (r + w, z + h), (r - w, z + h)], count * 3, 0, color=stone * 0.8, glow=0))
    # Seven steps. In front of each rib a row of small lamps leads down to the stage.
    steps = [(20.6, 0)]
    for k in range(7):
        steps += [(20.6 + 1.35 * k, 0.36 * (k + 1)), (20.6 + 1.35 * (k + 1), 0.36 * (k + 1))]
    steps += [(33.0, 2.52), (33.0, 0)]
    parts.append(turned(steps, count * 4, 0, color=stone * 0.55, glow=0))
    for k in range(7):
        for j in range(count):
            a = (j + 0.5) * TAU / count
            parts.append(block(0.03, 0.13, 0.055, 0.006, 1, color=1, glow=0.8).move(20.6 + 1.35 * k - 0.012, 0, 0.36 * k + 0.24).turn(a))
    # A rail on the first gallery.
    for z in (9.95, 10.3):
        parts.append(hoop(29.9, 0.035, count * 4, 5, 0, color=stone, glow=0).move(0, 0, z))
    place("Hall", join(parts), [paint("Stone", closed=True, rough=0.75), paint("Lights", closed=True, rough=0.5)], sharp=32)
    return {"title": "Great Hall"}


def guest():
    """Somebody who came to see it, in a long coat. A dark shape that says how large everything else is."""
    def stack(rows, around=22):
        # Ovals one above the other: height, middle, half width, half depth.
        r, w = np.array(rows, float), np.arange(around) / around * TAU
        p = np.stack([r[:, 1:2] + r[:, 3:4] * np.cos(w), r[:, 2:3] + r[:, 4:5] * np.sin(w), np.repeat(r[:, :1], around, 1)], -1).reshape(-1, 3)
        n = len(p)
        c = Clay(np.concatenate([p, [(r[0, 1], r[0, 2], r[0, 0]), (r[-1, 1], r[-1, 2], r[-1, 0])]]), grid(len(r), around, wrap_v=True))
        c.faces += [(n, (j + 1) % around, j) for j in range(around)] + [(n + 1, n - around + j, n - around + (j + 1) % around) for j in range(around)]
        c.material += [0] * (2 * around)
        return c
    up = np.linspace(0, 1, 34)
    keys = np.array([(0.43, 0, -0.01, 0.222, 0.150), (0.44, 0, -0.01, 0.236, 0.165), (0.62, 0, -0.005, 0.226, 0.158), (0.84, 0, 0, 0.208, 0.146), (1.04, 0, 0, 0.186, 0.128),
                     (1.14, 0, 0, 0.184, 0.124), (1.28, 0, -0.005, 0.204, 0.130), (1.38, 0, -0.008, 0.212, 0.122), (1.425, 0, -0.010, 0.196, 0.106), (1.455, 0, -0.008, 0.140, 0.088),
                     (1.475, 0, -0.004, 0.084, 0.076), (1.525, 0, 0.004, 0.070, 0.074), (1.532, 0, 0.004, 0.058, 0.062)])
    parts = [stack([[np.interp(u, np.linspace(0, 1, len(keys)), keys[:, k]) for k in range(5)] for u in up])]
    parts.append(tube([(0, -0.004, 1.50), (0, 0.004, 1.585)], 0.049, 14))
    # The head looks up a little.
    head = ball(1, 3).scale(0.074, 0.094, 0.113) + ball(1, 3).scale(0.080, 0.090, 0.100).move(0, -0.018, 0.022)
    parts.append(head.turn(0.22, "x").move(0, 0.012, 1.655))
    for x in (-1, 1):
        arm = spline([(0.186 * x, -0.010, 1.395), (0.232 * x, -0.030, 1.27), (0.262 * x, -0.045, 1.13), (0.245 * x, 0.010, 1.00), (0.196 * x, 0.075, 0.92)], 22)
        parts.append(tube(arm, np.interp(np.linspace(0, 1, 22), [0, 0.25, 0.55, 1], [0.060, 0.056, 0.050, 0.044]), 14))
        leg = spline([(0.085 * x, -0.005, 0.62), (0.090 * x, 0.004, 0.36), (0.098 * x, -0.008, 0.07)], 14)
        parts.append(tube(leg, np.linspace(0.074, 0.050, 14), 14))
        parts.append(ball(1, 2).scale(0.045, 0.128, 0.040).turn(-0.22 * x).move(0.108 * x, 0.045, 0.036))
    place("Guest", join(parts), [paint("Cloth", 0x14161b, rough=0.85, closed=True)], sharp=50)
    return {"title": "Visitor"}


models = {"helio" + f.__name__: f for f in (pearl, bulb, mirror, yoke, head, base, truss, lamp, cup, gem, ring, dial, hall, guest)}
