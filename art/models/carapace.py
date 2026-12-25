"""The night road: a beetle of polished metal, and everything it meets on its way.

Plates of armor are laid over a skin of light, so that every seam shines. In
these models +y is the way the beetle goes and +z is up.
"""
import math
import numpy as np
from kit import *

W = light


# -------------------------------------------------------------------- armor

def outward(surf, u, v, sign=1.0, e=1e-3):
    """The directions that point out of a surface of u and v."""
    p = surf(u, v)
    a = surf(np.clip(u + e, 0, 1), v) - surf(np.clip(u - e, 0, 1), v)
    b = surf(u, np.clip(v + e, 0, 1)) - surf(u, np.clip(v - e, 0, 1))
    return p, unit(np.cross(a, b)) * sign


def plate(surf, u0, u1, v0, v1, sign=1.0, gap=0.010, bevel=0.005, deep=0.024, up=0.0, lift=0.0, frame=0.0, carve=0.0035, nu=16, nv=12,
          material=0, color=1.0, inlay=None, bulge=0.0, along=None):
    """One piece of armor on a curved surface: `surf(u, v)` gives its points. It
    covers u0..u1 (which may depend on v) and v0..v1, has chamfered edges and a
    gap around it, rises by `lift` towards u1, and has a line carved `frame`
    inside its border."""
    u0 = u0 if callable(u0) else (lambda v, k=u0: 0 * v + k)
    u1 = u1 if callable(u1) else (lambda v, k=u1: 0 * v + k)
    vm = np.array([(v0 + v1) / 2])
    at = lambda s, t: surf(mix(u0(mix(v0, v1, t)), u1(mix(v0, v1, t)), s), mix(v0, v1, t))
    line = np.linspace(0, 1, 40)
    half = np.full(40, 0.5)
    long = np.linalg.norm(np.diff(at(line, half), axis=0), axis=1).sum()
    wide = max(np.linalg.norm(np.diff(at(np.full(40, x), line), axis=0), axis=1).sum() for x in (0.2, 0.5, 0.8))

    def stops(size, n):
        g, b = gap / 2, bevel
        low = [(g, -deep), (g, -b), (g + b, 0.0), (g + 2.4 * b, 0.0)]
        if frame > 0 and size > 4 * frame:
            low += [(g + frame - 0.005, 0.0), (g + frame, 0.0), (g + frame + 0.005, 0.0)]
        end = low[-1][0]
        inner = [(x, 0.0) for x in np.linspace(end, size - end, n + 2)[1:-1]] if size > 2 * end else []
        both = low + inner + [(size - x, h) for x, h in reversed(low)]
        return np.array([x for x, _ in both]), np.array([h for _, h in both])
    ds, hs = stops(long, nu)
    dt, ht = stops(wide, nv)
    s, t = np.meshgrid(ds / long, dt / wide, indexing="ij")
    h = np.minimum(*np.meshgrid(hs, ht, indexing="ij"))
    v = mix(v0, v1, t)
    u = mix(u0(v), u1(v), s)
    p, n = outward(surf, u, v, sign)
    edge = np.minimum(np.minimum(s, 1 - s) * long, np.minimum(t, 1 - t) * wide) - gap / 2
    line = (np.abs(edge - frame) < 0.0026).astype(float) if frame > 0 else 0 * edge
    top = h > -bevel * 0.5
    h = h + up + lift * s ** 1.5 - carve * line * top + bulge * np.sin(np.clip(s, 0, 1) * math.pi) * np.sin(np.clip(t, 0, 1) * math.pi)
    p = p + n * h[..., None]
    col = np.broadcast_to(np.asarray(color, float), p.shape).copy()
    if inlay is not None:
        col = np.where(((line > 0.5) & top)[..., None], np.asarray(inlay, float), col)
    faces = grid(len(ds), len(dt))
    if sign > 0:
        faces = [tuple(reversed(f)) for f in faces]
    c = Clay(p.reshape(-1, 3), faces, material, color=col.reshape(-1, 3))
    c.along = (s if along is None else along(u, v)).reshape(-1).copy()
    return c


def skin(surf, u0, u1, v0, v1, nu, nv, sign=1.0, up=0.0, **k):
    """Part of the same surface as one smooth sheet."""
    def f(a, b):
        p, n = outward(surf, mix(u0, u1, a), mix(v0, v1, b), sign)
        p = p + n * up
        return p[..., 0], p[..., 1], p[..., 2]
    c = sheet(f, nu, nv, **k)
    if sign > 0:
        c.faces = [tuple(reversed(f)) for f in c.faces]
    return c


def wire(surf, us, vs, r, sign=1.0, up=0.0, around=6, **k):
    """A thin wire laid along a surface."""
    p, n = outward(surf, np.asarray(us, float), np.asarray(vs, float), sign)
    return tube(p + n * up, r, around, **k)


def mirror(c):
    """The same on the other side."""
    m = c.copy()
    m.points = m.points * np.array([-1, 1, 1])
    m.faces = [tuple(reversed(f)) for f in m.faces]
    return m


def rounded(a, n=240):
    """A quarter of a superellipse, evenly divided: how far out and how high at 0..1."""
    p = np.linspace(0, math.pi / 2, n)
    x, z = np.sin(p) ** (2 / a), np.cos(p) ** (2 / a)
    s = np.concatenate([[0], np.cumsum(np.hypot(np.diff(x), np.diff(z)))])
    s = s / s[-1]
    q = np.linspace(0, 1, n)
    x, z = np.interp(q, s, x), np.interp(q, s, z)
    return (lambda t: np.interp(t, q, x)), (lambda t: np.interp(t, q, z))


# ------------------------------------------------------------------- beetle

def wingcase():
    """The right wing case, closed: t from the shoulder to the tip, q from the middle to the side."""
    out, high = rounded(2.5)
    back, close = rounded(2.35)
    y0, y1, long = 0.20, 0.00, 0.655
    front = (y0 - y1) / ((y0 - y1) + long * 1.24)

    def surf(t, q):
        t, q = np.asarray(t, float), np.asarray(q, float)
        a = np.clip(t / front, 0, 1)
        b = np.clip((t - front) / (1 - front), 0, 1)
        k = np.where(t < front, 1.0, close(b))
        y = np.where(t < front, mix(y0, y1, a), y1 - long * back(b))
        wide = 0.470 * k - 0.050 * np.where(t < front, (1 - a) ** 2.0, 0)
        tall = 0.345 * k ** 0.92 - 0.045 * np.where(t < front, (1 - a) ** 1.8, 0)
        z = 0.140 + tall * high(q)
        return np.stack(np.broadcast_arrays(wide * out(q), y, z), -1)
    return surf


def shield():
    """The plate over the chest: t from its rear edge to the front, q from side to side."""
    def surf(t, q):
        t, q = np.asarray(t, float), np.asarray(q, float)
        s = q * 2 - 1
        w = np.abs(s)
        half = 0.440 - 0.135 * t ** 1.7 + 0.030 * np.sin(t * math.pi)
        a = s * 1.42
        x = half * np.sin(a) / math.sin(1.42)
        tall = 0.312 - 0.130 * t ** 1.5 + 0.020 * np.sin(np.clip(t * 1.6, 0, 1) * math.pi)
        z = 0.150 + tall * np.maximum(np.cos(a), 0) ** 0.72
        # The rear edge bows back over the wing cases, the front one has two corners.
        y = 0.205 + 0.315 * t - 0.055 * (1 - w ** 2) * (1 - t) ** 2 + (0.115 * w ** 2.6 - 0.035 * (1 - w)) * t ** 2
        return np.stack(np.broadcast_arrays(x, y, z), -1)
    return surf


def turned(points, about, *turns):
    """Turns points around a place, by (angle, axis) one after another."""
    p = points - about
    for angle, axis in turns:
        c, s = math.cos(angle), math.sin(angle)
        m = {"x": [[1, 0, 0], [0, c, -s], [0, s, c]], "y": [[c, 0, s], [0, 1, 0], [-s, 0, c]], "z": [[c, -s, 0], [s, c, 0], [0, 0, 1]]}[axis]
        p = p @ np.array(m).T
    return p + about


def insect():
    """Its body, the right wing case and the right wing. The studio turns the last two about their hinges."""
    case, chest = wingcase(), shield()
    STEEL, DARK, GOLD, HOT = np.array([0.80, 0.82, 0.88]), np.array([0.055, 0.058, 0.075]), W(0xffc56a), 1.0
    CHROME, SATIN, CORE, LAMP, GEM, WING = range(6)

    # The right wing case, piece by piece.
    vee = lambda k, d=0.055: (lambda q: k + d * (q ** 1.25) - 0.010)
    rows = [0.0, 0.285, 0.520, 0.735]
    right = []
    for i, a in enumerate(rows):
        start = (lambda q: 0.004 + 0 * q) if i == 0 else vee(a)
        end = vee(rows[i + 1]) if i < 3 else (lambda q: 0.975 + 0 * q)
        for j, (c, d) in enumerate([(0.028, 0.520), (0.520, 0.905)]):
            right.append(plate(case, start, end, c, d, 1, gap=0.011, bevel=0.0055, lift=0.011 if i < 3 else 0.0, frame=0.026, nu=13 if i < 3 else 17, nv=10,
                               material=CHROME, color=STEEL, inlay=GOLD * 0.9, along=lambda u, v: u))
    # A rib along the middle, and a rim with a line of light inside of it.
    t = np.linspace(0.0, 0.982, 60)
    p, n = outward(case, t, 0 * t + 0.004, 1)
    p = p + n * 0.004
    p[:, 0] = 0.0125
    right.append(tube(p, 0.0085 * (1 - 0.45 * t), 8, material=CHROME, color=STEEL * 1.05, along=t))
    t = np.linspace(0.0, 0.995, 72)
    p, n = outward(case, np.minimum(t, 0.985), 0 * t + 0.985, 1)
    p = p + n * 0.012 + [0, 0, -0.008]
    right.append(tube(p, 0.0185 * (0.55 + 0.45 * np.sin(np.clip(t * 1.05, 0, 1) * math.pi) ** 0.5), 10, flat=0.72, material=CHROME, color=STEEL * 1.05, along=t))
    # Wires of gold: one volute on each large piece.
    def volute(u, v, size, turns, way=1, tilt=0.0, n=70):
        a = np.linspace(0, turns * TAU, n)
        r = size * (1 - a / (turns * TAU) * 0.86)
        return u + r * np.cos(a * way + tilt) * 0.80, v + r * np.sin(a * way + tilt) * 1.25
    for (u, v, size, turns, way, tilt) in [(0.150, 0.275, 0.072, 2.1, 1, 0.4), (0.410, 0.290, 0.060, 1.9, -1, 2.4), (0.175, 0.710, 0.056, 1.7, -1, 0.2)]:
        us, vs = volute(u, v, size, turns, way, tilt)
        right.append(wire(case, us, vs, 0.0030 * np.linspace(1.25, 0.6, len(us)), 1, 0.004, 5, material=CHROME, color=GOLD))
    # Light under the armor, and the inside of the case.
    right.append(skin(case, 0.002, 0.985, 0.0, 0.955, 46, 22, 1, -0.010, material=LAMP, color=1, glow=1.0))
    right[-1].along = np.repeat(np.linspace(0, 1, 46), 22)
    under = skin(case, 0.002, 0.985, 0.0, 0.985, 40, 20, -1, 0.024, material=CORE, color=DARK * 1.2,
                 glow=lambda u, v: 0.9 * np.exp(-((np.mod(v * 4, 1) - 0.5) / 0.055) ** 2) * smooth(0.04, 0.2, u) * (1 - smooth(0.7, 0.95, u)))
    right.append(under)
    right = join(right)

    # The body.
    body = []
    def belly(u, v):
        s = u * 2 - 1
        bump = 1 + 0.045 * np.abs(np.sin(u * 7 * math.pi)) ** 0.6
        r = np.clip(1 - np.abs(s) ** 2.6, 0, 1) ** 0.5
        a = v * TAU
        return 0.365 * r * np.cos(a) * bump, 0.00 - 0.60 * s + 0.0 * a, 0.195 + np.where(np.sin(a) > 0, 0.185, 0.110) * r * np.sin(a) * bump
    ribs = lambda u, v: np.exp(-((np.mod(u * 7 + 0.5, 1) - 0.5) / 0.050) ** 2) * smooth(-0.1, 0.35, np.sin(v * TAU))
    spine = lambda u, v: np.exp(-(np.abs(np.mod(v - 0.25 + 0.5, 1) - 0.5) / 0.016) ** 2)
    body.append(sheet(belly, 85, 44, CORE, wrap_v=True, color=DARK * 1.5, glow=lambda u, v: np.clip(ribs(u, v) + spine(u, v), 0, 1)))
    body[-1].faces = [tuple(reversed(f)) for f in body[-1].faces]
    # The tail under the tips of the wing cases: four plates with light between.
    def tail(t, q):
        t, q = np.asarray(t, float), np.asarray(q, float)
        a = (q - 0.5) * 2 * 1.36
        wide = 0.215 - 0.085 * t ** 1.5
        return np.stack(np.broadcast_arrays(wide * np.sin(a), -0.500 - 0.175 * np.maximum(np.cos(a), 0) ** 0.8 + 0.085 * t ** 1.4, 0.168 - 0.125 * t), -1)
    for a, b in [(0.0, 0.22), (0.22, 0.46), (0.46, 0.72), (0.72, 1.0)]:
        body.append(plate(tail, a, b, 0.04, 0.96, -1, gap=0.013, bevel=0.004, deep=0.016, nu=2, nv=20, material=CHROME, color=STEEL * 0.8))
    body.append(skin(tail, 0.0, 1.0, 0.03, 0.97, 12, 30, -1, -0.006, material=LAMP, color=1, glow=1.0))
    body[-1].along[:] = 1.0

    # Chest: a shield of five pieces with a jewel.
    for (a, b, c, d) in [(0.0, 1.0, 0.300, 0.700), (0.0, 0.52, 0.095, 0.300), (0.0, 0.52, 0.700, 0.905), (0.52, 1.0, 0.075, 0.300), (0.52, 1.0, 0.700, 0.925)]:
        body.append(plate(chest, a, b, c, d, -1, gap=0.012, bevel=0.0065, frame=0.024, nu=14, nv=12, up=0.006, material=CHROME, color=STEEL, inlay=GOLD * 0.9))
    body.append(skin(chest, 0.0, 1.0, 0.03, 0.97, 24, 44, -1, -0.006, material=LAMP, color=1, glow=1.0))
    body[-1].along[:] = 0.0
    q = np.linspace(0.02, 0.98, 60)
    for t, r in ((0.0, 0.0165), (1.0, 0.0150)):
        p, n = outward(chest, 0 * q + t, q, -1)
        body.append(tube(p + n * 0.004, r * np.sin(np.clip(q, 0.03, 0.97) * math.pi) ** 0.35, 10, material=CHROME, color=STEEL * 1.05))
    t = np.linspace(0, 1, 20)
    for q in (0.02, 0.98):
        p, n = outward(chest, t, 0 * t + q, -1)
        body.append(tube(p, 0.017, 10, material=CHROME, color=STEEL * 1.05))
    p, n = outward(chest, np.array([0.40]), np.array([0.5]), -1)
    jewel = ball(1.0, 3, GEM, color=1, glow=1.0).scale(0.052, 0.078, 0.026)
    ring = np.linspace(0, 1, 40, endpoint=False) * TAU
    bezel = tube(np.stack([np.cos(ring) * 0.060, np.sin(ring) * 0.087, 0 * ring], 1)[np.r_[0:40, 0]], 0.0095, 8, material=CHROME, color=GOLD)
    for c in (jewel, bezel):
        c.along[:] = 0.0
        body.append(c.turn(-0.20, "x").move(*(p[0] + n[0] * 0.010)))
    # A small plate where chest and wing cases meet.
    body.append(Clay(np.array([(-0.062, 0.235, 0.443), (0.062, 0.235, 0.443), (0, 0.085, 0.470), (-0.050, 0.228, 0.462), (0.050, 0.228, 0.462), (0, 0.108, 0.484)]),
                     [(3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)], CHROME, color=GOLD))

    # Head, eyes and horns.
    def head(u, v):
        a = v * TAU
        r = np.clip(1 - np.abs(u * 2 - 1) ** 2.8, 0, 1) ** 0.5
        wide = 0.185 - 0.055 * u
        return wide * r * np.cos(a), 0.47 + 0.33 * u, 0.215 - 0.045 * u + np.where(np.sin(a) > 0, 0.100 - 0.04 * u, 0.07) * r * np.sin(a)
    body.append(sheet(head, 30, 32, SATIN, wrap_v=True, color=DARK * 5))
    body[-1].faces = [tuple(reversed(f)) for f in body[-1].faces]
    for k in range(5):
        x = (k - 2) * 0.050
        body.append(tube(np.array([(x, 0.745 - abs(k - 2) * 0.018, 0.180), (x * 1.18, 0.820 - abs(k - 2) * 0.026, 0.172), (x * 1.28, 0.865 - abs(k - 2) * 0.034, 0.176)]), [0.026, 0.020, 0.002], 8, flat=0.55, material=CHROME, color=STEEL))
    for side in (-1, 1):
        body.append(ball(0.043, 3, LAMP, color=1, glow=1.0).move(side * 0.158, 0.590, 0.245))
        body[-1].along[:] = 0.0
        body.append(tube(np.stack([np.cos(ring) * 0.047, np.sin(ring) * 0.047, 0 * ring], 1)[np.r_[0:40, 0]], 0.010, 7, material=CHROME, color=STEEL).turn(side * 1.05, "y").move(side * 0.163, 0.590, 0.250))
        # A pair of horns like a new moon, with rings that get closer to the tip.
        path = spline([(side * 0.075, 0.640, 0.270), (side * 0.215, 0.740, 0.350), (side * 0.300, 0.850, 0.500), (side * 0.265, 0.930, 0.665), (side * 0.135, 0.960, 0.775)], 80)
        u = np.linspace(0, 1, 80)
        ringed = 1 + 0.13 * np.maximum(0, np.sin(u ** 1.25 * 16 * TAU)) ** 0.7 * (1 - smooth(0.62, 0.80, u)) * smooth(0.03, 0.10, u)
        body.append(tube(path, (0.046 * (1 - u) ** 0.62 + 0.0015) * ringed, 16, material=CHROME, color=mix(STEEL, STEEL * 1.1, u[:, None])))
        # Light runs along their inside.
        _, a, b = frames(path)
        inner = unit(np.stack([-side * 0.8 + 0 * u, 0.25 * np.ones(80), 0.3 + 0 * u], 1))
        inner = unit(inner - unit(np.gradient(path, axis=0)) * (inner * unit(np.gradient(path, axis=0))).sum(1, keepdims=True))
        body.append(tube((path + inner * (0.046 * (1 - u) ** 0.62)[:, None])[6:70], 0.0048, 6, material=LAMP, color=1, glow=0.85))
        body[-1].along[:] = 0.0
        # Jaws below.
        jaw = spline([(side * 0.060, 0.790, 0.150), (side * 0.135, 0.900, 0.140), (side * 0.120, 1.010, 0.140), (side * 0.035, 1.075, 0.150)], 24)
        u = np.linspace(0, 1, 24)
        body.append(tube(jaw, 0.030 * (1 - u) ** 0.7 + 0.002, 10, flat=0.6, material=CHROME, color=STEEL))
        body.append(tube(np.array([jaw[11], jaw[11] + [-side * 0.045, 0.012, 0.0]]), [0.014, 0.001], 7, material=CHROME, color=STEEL))

    # Legs, drawn in like those of a skater.
    for side in (-1, 1):
        for (hip, knee, foot, toe, thick) in [((0.23, 0.38, 0.16), (0.500, 0.560, 0.290), (0.575, 0.770, 0.060), (0.525, 0.925, 0.016), 1.10),
                                              ((0.32, 0.08, 0.14), (0.635, 0.095, 0.300), (0.705, -0.135, 0.062), (0.690, -0.320, 0.016), 1.15),
                                              ((0.27, -0.20, 0.13), (0.560, -0.300, 0.285), (0.640, -0.590, 0.062), (0.585, -0.790, 0.016), 1.25)]:
            s = np.array([side, 1, 1])
            hip, knee, foot, toe = (np.array(x) * s for x in (hip, knee, foot, toe))
            u = np.linspace(0, 1, 18)
            path = spline([hip, mix(hip, knee, 0.55) + [0, 0, 0.030], knee], 18)
            body.append(tube(path, thick * (0.030 + 0.026 * np.sin(np.clip(u * 0.95 + 0.05, 0, 1) * math.pi) ** 1.2), 14, flat=0.72, material=CHROME, color=STEEL))
            path = spline([knee, mix(knee, foot, 0.5) + [side * 0.028, 0, 0.030], foot], 22)
            u = np.linspace(0, 1, 22)
            body.append(tube(path, thick * (0.034 - 0.014 * u + 0.006 * np.sin(u * math.pi)), 12, flat=0.58, material=SATIN, color=STEEL * 0.55))
            # Thorns on the shin, like a saw.
            t = unit(foot - knee)
            for k in range(5):
                a = path[4 + 3 * k]
                out = unit(np.array([side * 0.9, 0, 0.35]) + t * 0.9)
                body.append(tube(np.array([a, a + out * 0.034, a + out * 0.070 * (1.2 - 0.10 * k)]), [0.015, 0.009, 0.0008], 6, material=CHROME, color=STEEL))
            u = np.linspace(0, 1, 20)
            path = spline([foot, mix(foot, toe, 0.5) + [side * 0.008, 0, 0.004], toe], 20)
            body.append(tube(path, thick * 0.0145 * (1 - 0.55 * u) * (1 + 0.28 * np.abs(np.sin(u * 4 * math.pi))), 9, material=CHROME, color=STEEL * 0.9))
            a = np.linspace(0, TAU, 21)
            t, q, b = (x[0] for x in frames(np.array([mix(hip, knee, 0.97), knee + (foot - hip) * 0.02])))
            body.append(tube(knee + (np.cos(a)[:, None] * q + np.sin(a)[:, None] * b) * 0.031 * thick, 0.0075, 6, material=LAMP, color=1, glow=0.9))
            body[-1].along[:] = 0.5
    body = join(body)

    # One wing, unfolded: a long blade with veins of light.
    nu, nv = 54, 21
    def wing(u, v):
        long = 1.02
        front = 0.085 * np.sin(np.clip(u, 0, 1) ** 0.8 * math.pi) + 0.02
        rear = -0.235 * np.sin(np.clip(u * 0.97 + 0.03, 0, 1) ** 0.72 * math.pi) ** 0.8 - 0.012
        y = mix(front, rear, v) - 0.20 * u ** 1.6
        x = long * u * (1 - 0.06 * v)
        z = 0.030 * np.sin(u * math.pi) - 0.045 * v ** 2 * np.sin(np.clip(u, 0, 1) * math.pi) + 0.010 * np.cos(v * 26) * np.sin(u * math.pi) * (1 - v)
        return x, y, z
    def veins(u, v):
        d = 0
        d = np.maximum(d, np.exp(-((v - 0.02) / 0.040) ** 2))
        for k, (a, b) in enumerate([(0.10, 0.20), (0.18, 0.44), (0.26, 0.70), (0.34, 0.96)]):
            path = a * smooth(0, 0.06, u) + (b - a) * u ** 1.25
            d = np.maximum(d, (0.85 - 0.12 * k) * np.exp(-((v - path) / 0.026) ** 2))
        for k in range(9):
            x = 0.16 + 0.088 * k
            d = np.maximum(d, 0.38 * np.exp(-((u - x - 0.05 * np.sin(v * 9 + k)) / 0.008) ** 2) * smooth(0.02, 0.10, v) * (1 - smooth(0.6, 0.95, v)))
        return np.clip(d + 0.10 * (1 - u), 0, 1)
    flat = sheet(wing, nu, nv, WING, color=lambda u, v: tuple(mix(W(0xcfe9ff), W(0xffb8f0), u[..., None])[..., i] for i in range(3)), glow=veins)
    flat.along = np.repeat(np.linspace(0, 1, nu), nv)

    mats = [paint("Chrome", metal=1, rough=0.13, film=110), paint("Satin", metal=0.9, rough=0.36), paint("Core", metal=0.6, rough=0.42, glow=0x7fe8ff, strength=0.5, played=1),
            paint("Light", rough=0.5, base=0x08090c, corners=False, glow=0x7fe8ff, strength=1.2, played=1), paint("Jewel", rough=0.08, coat=1, corners=False, base=0x10131a, glow=0x9ff0ff, strength=1.0, played=1),
            paint("Wings", rough=0.12, glass=True, alpha=0.72, film=260, glow=0x9fe6ff, strength=0.5, played=1)]
    return body, right, flat, mats


def beetle():
    body, _, _, mats = insect()
    place("Beetle", body, mats, sharp=38)
    return {"title": "Beetle"}


def beetlecase():
    _, case, _, mats = insect()
    place("Wing Case", case, mats, sharp=38)
    return {"title": "Wing Case"}


def beetlewing():
    _, _, wing, mats = insect()
    place("Wing", wing, mats, sharp=38)
    return {"title": "Wing"}


# --------------------------------------------------------------------- road

LONG = 2.0      # one module of the road
SIDE = 1.16     # where the rails are


def stand(c):
    """Turns what lies along the road upright, so that the studio can bend it along its length."""
    return c.turn(math.pi / 2, "x")


def strip(points, wide, material=0, up=0.0, **k):
    """A flat line of light through points on the ground, mitred at its corners."""
    p = np.asarray(points, float)
    d = unit(np.gradient(p, axis=0))
    side = np.stack([d[:, 1], -d[:, 0]], 1)
    for i in range(1, len(p) - 1):
        a, b = unit(p[i] - p[i - 1]), unit(p[i + 1] - p[i])
        m = unit(np.array([a[1] + b[1], -a[0] - b[0]]))
        side[i] = m / max(0.35, float(np.dot(m, [a[1], -a[0]])))
    a, b = np.array([[p[1][1] - p[0][1], p[0][0] - p[1][0]]]), np.array([[p[-1][1] - p[-2][1], p[-2][0] - p[-1][0]]])
    side[0], side[-1] = unit(a)[0], unit(b)[0]
    q = np.stack([p - side * wide / 2, p + side * wide / 2], 1).reshape(-1, 2)
    c = Clay(np.concatenate([q, np.full((len(q), 1), up)], 1), grid(len(p), 2), material, **k)
    if "along" not in k:
        c.along = np.repeat(np.linspace(0, 1, len(p)), 2)
    return c


def block(wide, long, tall, bevel=0.012, material=0, color=1.0, taper=1.0, **k):
    """A block with chamfered edges, standing on the ground around the origin."""
    x, y = wide / 2, long / 2
    def ring(a, b, z, f=1.0):
        return [(a * f - bevel, -b, z), (a * f, -b + bevel, z), (a * f, b - bevel, z), (a * f - bevel, b, z), (-a * f + bevel, b, z), (-a * f, b - bevel, z), (-a * f, -b + bevel, z), (-a * f + bevel, -b, z)]
    levels = [ring(x, y, 0.0), ring(x, y, tall - bevel, taper), [(p[0] * (1 - bevel / x), p[1] * (1 - bevel / y), tall) for p in ring(x, y, 0, taper)]]
    p = np.array(levels).reshape(-1, 3)
    f = grid(3, 8, wrap_v=True) + [tuple(range(16, 24))[i:i + 0] for i in range(0)]
    f = [tuple(reversed(q)) if False else q for q in f] + [(16, 17, 18, 23), (18, 19, 22, 23), (19, 20, 21, 22)]
    return Clay(p, f, material, color=color, **k)


def sweep(profile, path, material=0, close=True, **k):
    """An outline (x, z) carried along +y."""
    profile, path = np.asarray(profile, float), np.asarray(path, float)
    n, m = len(path), len(profile)
    p = np.stack([np.repeat(profile[None, :, 0], n, 0), np.repeat(path[:, None], m, 1), np.repeat(profile[None, :, 1], n, 0)], -1).reshape(-1, 3)
    c = Clay(p, grid(n, m, wrap_v=close), material, **k)
    c.along = np.repeat((path - path[0]) / (path[-1] - path[0]), m)
    return c


def crystal(base, tip, r, sides=6, edge=0.13, shoulder=0.72, seed=0, material=(0, 1), color=1.0, foot=0.7, lean=0.25, heart=0.0):
    """A crystal with dark faces, whose edges are lines of light. `heart` is light that shows through its foot."""
    luck = np.random.default_rng(1000 + seed)
    base, tip = np.asarray(base, float), np.asarray(tip, float)
    d = tip - base
    long = np.linalg.norm(d)
    d = d / long
    a = unit(np.cross(d, [0.31, 0.95, 0.05]))
    b = np.cross(d, a)
    angle = (np.arange(sides) + luck.uniform(-0.16, 0.16, sides)) / sides * TAU
    out = luck.uniform(0.82, 1.12, sides)
    corner = np.stack([np.cos(angle) * out, np.sin(angle) * out], 1)
    levels = [(0.0, foot, 0), (shoulder * 0.55, 0.92, 0), (shoulder, 1.0, 1), (1.0, 0.012, 0)]
    cut = luck.uniform(-0.10, 0.10, sides)
    rings = []
    for h, k, top in levels:
        rows = []
        for i in range(sides):
            before, me, after = corner[i - 1], corner[i], corner[(i + 1) % sides]
            for q in (mix(me, before, edge), mix(me, after, edge)):
                e = edge * 0
                rows.append(base + d * long * (h + (cut[i] if top else e)) + (a * q[0] + b * q[1]) * r * k + a * r * lean * h * h)
        rings.append(rows)
    p = np.array(rings).reshape(-1, 3)
    m = sides * 2
    wide, thin = [], []
    for l in range(len(levels) - 1):
        for i in range(sides):
            x, y, z = l * m + 2 * i, l * m + 2 * i + 1, l * m + (2 * i + 2) % m
            thin.append((x, y, y + m, x + m))
            wide.append((y, z, z + m, y + m))
    along = np.repeat([h for h, _, _ in levels], m)
    body = Clay(p, wide, material[0], color=color, along=along, glow=heart * np.repeat([1.0, 0.55, 0.0, 0.04], m))
    light_ = Clay(p.copy(), thin, material[1], color=1.0, glow=mix(0.55, 1.0, along), along=along)
    return body + light_


GLASS = np.array([0.012, 0.012, 0.018])


def roadplate():
    """The middle of the road: black glass with an arrow of light let into it."""
    half, vee = 0.52, 0.26
    def ground(u, v):
        x = (v * 2 - 1) * half
        return np.stack(np.broadcast_arrays(x, u * LONG + vee * (1 - np.abs(x) / half), 0 * u), -1)
    parts = [plate(ground, 0, 1, 0, 1, -1, gap=0.030, bevel=0.020, deep=0.11, nu=7, nv=9, material=0, color=GLASS)]
    arrow = lambda y, w, r: np.array([(-w, y - vee * w / half), (0, y), (w, y - vee * w / half)])
    parts.append(strip(arrow(1.98 + vee - 0.12, 0.43, 0), 0.030, 1, 0.0015, color=1, glow=1.0))
    parts.append(strip(arrow(1.98 + vee - 0.21, 0.30, 0), 0.012, 1, 0.0015, color=1, glow=0.55))
    parts.append(strip(arrow(0.98 + vee - 0.12, 0.16, 0), 0.014, 1, 0.0015, color=1, glow=0.45))
    place("Road", stand(join(parts)), [paint("Black glass", rough=0.055), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x7fe8ff, strength=1.0, played=1)], sharp=30)
    return {"title": "Road"}


def roadside():
    """A plate between the middle of the road and a rail. It is the right one."""
    a, b, slope = 0.0, 0.52, -0.5
    def ground(u, v):
        x = mix(a, b, v)
        return np.stack(np.broadcast_arrays(x, u * LONG + slope * x, 0 * u), -1)
    parts = [plate(ground, 0, 1, 0, 1, -1, gap=0.030, bevel=0.020, deep=0.11, nu=7, nv=4, material=0, color=GLASS)]
    parts.append(strip(np.array([(0.40, 0.10 - 0.2), (0.40, 1.9 - 0.2)]), 0.010, 1, 0.0015, color=1, glow=0.7))
    for y in (0.5, 1.0, 1.5):
        parts.append(strip(np.array([(0.14, y - 0.07), (0.30, y - 0.15)]), 0.010, 1, 0.0015, color=1, glow=0.35))
    place("Road Side", stand(join(parts)), [paint("Black glass", rough=0.08), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x7fe8ff, strength=0.6, played=1)], sharp=30)
    return {"title": "Road Side"}


def roadrail():
    """A rail: a dark beam with a tube of light in its top, held by clamps."""
    STEEL = np.array([0.50, 0.52, 0.60])
    y = np.linspace(0, LONG, 9)
    beam = [(-0.095, -0.13), (-0.095, 0.020), (-0.060, 0.062), (-0.036, 0.062), (-0.024, 0.034), (0.024, 0.034), (0.036, 0.062), (0.060, 0.062), (0.095, 0.020), (0.095, -0.13)]
    parts = [sweep(beam, y, 0, color=STEEL * 0.32)]
    a = np.linspace(0, TAU, 11)[:-1]
    parts.append(sweep(np.stack([np.cos(a) * 0.0215, 0.050 + np.sin(a) * 0.0215], 1), y, 1, color=1, glow=1.0))
    for k in range(4):
        at = (k + 0.5) * LONG / 4
        for side in (-1, 1):
            parts.append(block(0.044, 0.085 if k % 2 else 0.16, 0.105, 0.014, 0, STEEL * 0.30).move(side * 0.080, at, -0.028))
    # A strut that reaches down into the dark.
    for k, y0 in enumerate((0.5, 1.5)):
        parts.append(block(0.055, 0.12, 0.55, 0.012, 0, STEEL * 0.5, taper=1.9).move(0, y0, -0.68))
        parts.append(block(0.070, 0.030, 0.020, 0.005, 1, 1.0, glow=0.8).move(0, y0, -0.70))
    place("Rail", stand(join(parts)), [paint("Steel", metal=1, rough=0.22), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x7fe8ff, strength=1.6, played=1)], sharp=30)
    return {"title": "Rail"}


def roadpad():
    """A seal of light set into the road, and a small post on each rail."""
    STEEL = np.array([0.66, 0.68, 0.76])
    parts = []
    disc = np.array([(0.0005, 0.016), (0.60, 0.016), (0.625, 0.004), (0.625, -0.02)])
    parts.append(lathe(disc, 64, 0, color=GLASS))
    for r, w, g in [(0.555, 0.050, 1.0), (0.430, 0.016, 0.55), (0.300, 0.034, 0.9), (0.075, 0.060, 1.0)]:
        parts.append(lathe(np.array([(r - w / 2, 0.0185), (r + w / 2, 0.0185)]), 64, 1, color=1, glow=g))
        parts[-1].along[:] = r / 0.6
    for k in range(24):
        a = k * TAU / 24
        r0, r1 = (0.325, 0.405) if k % 2 else (0.325, 0.500)
        parts.append(strip(np.array([(math.cos(a) * r0, math.sin(a) * r0), (math.cos(a) * r1, math.sin(a) * r1)]), 0.018, 1, 0.0185, color=1, glow=0.7))
        parts[-1].along[:] = 0.65
    for side in (-1, 1):
        parts.append(strip(np.array([(side * 0.64, 0), (side * 1.05, 0)]), 0.055, 1, 0.004, color=1, glow=0.9))
        parts[-1].along[:] = 1.0
        for y in (-0.10, 0.10):
            parts.append(strip(np.array([(side * 0.66, y), (side * 1.05, y)]), 0.012, 1, 0.004, color=1, glow=0.5))
            parts[-1].along[:] = 1.0
        parts.append(block(0.15, 0.24, 0.13, 0.022, 2, STEEL * 0.6).move(side * SIDE, 0, 0.045))
        parts.append(crystal((side * SIDE, 0, 0.15), (side * SIDE, 0, 0.50), 0.050, 4, 0.26, 0.45, 3, (2, 1), STEEL * 0.35, 1.0, 0.0))
    place("Seal", join(parts), [paint("Black glass", rough=0.12, coat=0.6), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x7fe8ff, strength=1.6, played=1), paint("Steel", metal=1, rough=0.2)], sharp=30)
    return {"title": "Seal"}


def cells(wide, low, high, seeds):
    """A slab divided into pieces: the part of it that is nearest to each seed, as an outline."""
    out = []
    for i, p in enumerate(seeds):
        ring = [np.array(q, float) for q in ((-wide, low), (wide, low), (wide, high), (-wide, high))]
        for j, q in enumerate(seeds):
            if i == j:
                continue
            n, m = q - p, (p + q) / 2
            side = [float(np.dot(c - m, n)) for c in ring]
            cut = []
            for k in range(len(ring)):
                a, b, x, y = ring[k], ring[(k + 1) % len(ring)], side[k], side[(k + 1) % len(ring)]
                if x <= 0:
                    cut.append(a)
                if (x < 0) != (y < 0) and x != y:
                    cut.append(a + (b - a) * x / (x - y))
            ring = cut
        out.append(np.array(ring))
    return out


def shard(outline, deep, bevel=0.012, gap=0.006, material=0, color=1.0):
    """A piece of dark glass standing up, lit along its edges: outline in (x, z), thick along y."""
    o = np.asarray(outline, float)
    keep = np.linalg.norm(o - np.roll(o, 1, 0), axis=1) > 1e-3
    o = o[keep]
    n, mid = len(o), o.mean(0)
    d = unit(np.roll(o, -1, 0) - o)
    inward = np.stack([-d[:, 1], d[:, 0]], 1)
    room = float(np.min(np.sum((mid - o) * inward, 1)))
    def shrunk(by):
        # Every edge moves in by the same distance.
        rows = []
        for i in range(n):
            a, b = inward[i - 1], inward[i]
            m = unit(a + b)
            rows.append(o[i] + m * by / max(0.45, float(np.dot(m, b))))
        return np.array(rows)
    big, small, core = shrunk(gap), shrunk(gap + bevel), shrunk(max(gap + bevel + 0.004, min(gap + bevel + 0.045, room * 0.7)))
    y = deep / 2
    half = [(core, y, 0.02), (small, y, 0.75), (big, y - bevel, 1.0), (big, y - bevel - 0.022, 0.07)]
    rings = [(r, -h, g) for r, h, g in half] + [(r, h, g) for r, h, g in reversed(half)]
    k = len(rings)
    p = np.concatenate([np.stack([r[:, 0], np.full(n, h), r[:, 1]], 1) for r, h, _ in rings] + [[[mid[0], -y, mid[1]], [mid[0], y, mid[1]]]])
    f = [(l * n + i, l * n + (i + 1) % n, (l + 1) * n + (i + 1) % n, (l + 1) * n + i) for l in range(k - 1) for i in range(n)]
    f += [(k * n, (i + 1) % n, i) for i in range(n)] + [(k * n + 1, (k - 1) * n + i, (k - 1) * n + (i + 1) % n) for i in range(n)]
    return Clay(p, f, material, color=color, glow=np.concatenate([np.full(n, g) for _, _, g in rings] + [[0, 0]]))


def bar(long, deep, tall, edge=0.008, line=0.014, color=1.0):
    """A closed steel bar along x with a line of light on both of its broad sides."""
    y, z, l = deep / 2, tall / 2, line / 2
    # Half of its outline. The line has corners of its own, or its light would run out over the steel.
    side = [(-y + edge, -z, 0), (y - edge, -z, 0), (y, -z + edge, 0), (y, -l, 0), (y, -l, 1), (y, l, 1), (y, l, 0), (y, z - edge, 0)]
    outline = side + [(-a, -b, g) for a, b, g in side]
    n = len(outline)
    walls = [i for i in range(n) if i % 8 not in (3, 5)]
    ends = [i for i in range(n) if i % 8 not in (4, 5)]
    c = Clay([(x, a, b) for x in (-long / 2, long / 2) for a, b, _ in outline],
             [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in walls] + [tuple(reversed(ends)), tuple(n + i for i in ends)], 2, color=color, glow=[g for _ in range(2) for *_, g in outline])
    for k, i in enumerate(walls):
        if i % 8 == 4:
            c.material[k] = 1
    return c


def roadbar():
    """The right half of a slab of dark glass across the road, cracked and full of light, made to be smashed.
    All its pieces are small and closed, so that nothing long is left over when it breaks."""
    luck = np.random.default_rng(8)
    STEEL = np.array([0.62, 0.64, 0.72])
    wide, low, high = 1.03, 0.15, 0.70
    # Large pieces at the side, small ones in the middle, where it will be hit.
    seeds = []
    while len(seeds) < 17:
        p = np.array([wide * 0.97 * luck.uniform(0.02, 1) ** 1.25, luck.uniform(low + 0.02, high - 0.02)])
        if all(np.linalg.norm((p - q) * [1, 1.15]) > 0.100 + 0.110 * p[0] for q in seeds):
            seeds.append(p)
    parts = []
    for o in cells(wide / 2, low, high, [q - [wide / 2, 0] for q in seeds]):
        parts.append(shard(o + [wide / 2, 0], 0.150 * luck.uniform(0.86, 1.16), color=np.array([0.030, 0.026, 0.040]) * luck.uniform(0.6, 1.5)).move(0, luck.uniform(-0.010, 0.010), 0))
    for z in (low - 0.022, high + 0.022):
        ends = [0.003, 0.24, 0.52, 0.80, 1.065]
        for a, b in zip(ends, ends[1:]):
            parts.append(bar(b - a - 0.006, 0.115, 0.036, color=STEEL * 0.8).move((a + b) / 2, 0, z))
    for a, b in ((0.0, 0.33), (0.335, 0.62), (0.625, 0.84)):
        slim = lambda q: 1 - 0.28 * q / 0.84
        post = block(0.17 * slim(a), 0.26 * slim(a), b - a, 0.026, 2, STEEL * 0.8, taper=slim(b) / slim(a))
        post.faces += [(7, 2, 1, 0), (7, 6, 3, 2), (6, 5, 4, 3)]
        post.material += [2] * 3
        parts.append(post.move(SIDE, 0, 0.03 + a))
    for a, b in ((0.20, 0.36), (0.365, 0.535), (0.54, 0.70)):
        parts.append(block(0.046, 0.262 - 0.075 * (b - 0.2), b - a, 0.008, 1, 1.0, glow=1.0).move(SIDE, 0, a))
    # The shards fly away from the middle of the model. A speck inside the other
    # post puts that on the middle of the road, so they all leave it to the side.
    e = SIDE + 0.085
    parts.append(Clay([(-e, 0, 0.032), (-e + 0.0005, 0.0005, 0.032), (-e + 0.0005, 0, 0.0325)], [(0, 1, 2)], 2, color=0.0))
    place("Barrier", join(parts), [paint("Obsidian", rough=0.10, coat=1), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0xff4fae, strength=1.4, played=1), paint("Steel", metal=1, rough=0.2)], sharp=30)
    return {"title": "Barrier"}


def roadhoop():
    """A great ring to fly through: a channel of light between two toothed rims."""
    STEEL = np.array([0.66, 0.68, 0.76])
    parts, around = [], 120
    R = 1.62
    def band(profile, material, n=around, star=None, **k):
        # An outline of (radius, depth) carried around; +y is the way through.
        a = np.arange(n) / n * TAU
        rows = []
        for r, y in profile:
            q = r if star is None else r + star(a) * (r > R)
            rows.append(np.stack([np.sin(a) * q, np.full(n, y), np.cos(a) * q], 1))
        p = np.stack(rows, 1)
        c = Clay(p.reshape(-1, 3), grid(n, len(profile), wrap_u=True, wrap_v=True), material, **k)
        c.along = np.repeat(np.abs(((a / TAU + 0.5) % 1) * 2 - 1), len(profile))
        return c
    for y in (-0.135, 0.135):
        s = 1 if y > 0 else -1
        parts.append(band([(R - 0.075, y - s * 0.035), (R - 0.095, y), (R - 0.060, y + s * 0.045), (R + 0.055, y + s * 0.045), (R + 0.080, y), (R + 0.080, y - s * 0.035)], 0, color=STEEL))
    parts.append(band([(R - 0.020, -0.110), (R - 0.020, 0.110), (R + 0.050, 0.110), (R + 0.050, -0.110)], 0, color=STEEL * 0.25))
    for y in (-0.052, 0.052):
        a = np.linspace(0, TAU, around + 1)
        t = tube(np.stack([np.sin(a) * (R - 0.034), 0 * a + y, np.cos(a) * (R - 0.034)], 1), 0.020, 8, cap=False, material=1, color=1, glow=1.0)
        t.along = np.repeat(np.abs(((a / TAU + 0.5) % 1) * 2 - 1), 8)
        parts.append(t)
    for y in (-0.184, 0.184):
        a = np.linspace(0, TAU, around + 1)
        t = tube(np.stack([np.sin(a) * (R - 0.004), 0 * a + y, np.cos(a) * (R - 0.004)], 1), 0.0135, 6, cap=False, material=1, color=1, glow=1.0)
        t.along = np.repeat(np.abs(((a / TAU + 0.5) % 1) * 2 - 1), 6)
        parts.append(t)
    # Clamps, and thorns on every other one.
    for k in range(24):
        a = k * TAU / 24
        big = k % 2 == 0
        c = block(0.20 if big else 0.11, 0.40 if big else 0.33, 0.150 if big else 0.105, 0.022, 0, STEEL * (1.0 if big else 0.7), taper=0.86).move(0, 0, R - 0.035)
        if big:
            c = c + block(0.050, 0.050, 0.014, 0.004, 1, 1.0, glow=1.0).move(0, -0.13, R + 0.115) + block(0.036, 0.43, 0.090, 0.004, 1, 1.0, glow=1.0).move(0, 0, R - 0.005)
            c = c + crystal((0, 0, R + 0.10), (0, 0, R + (0.62 if k % 6 == 0 else 0.34)), 0.060, 4, 0.16, 0.30, k, (0, 1), STEEL * 0.5, 1.0, 0.0)
        c.along[:] = abs(((a / TAU + 0.5) % 1) * 2 - 1)
        parts.append(c.turn(a, "y"))
    place("Hoop", join(parts), [paint("Steel", metal=1, rough=0.20), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x9a8cff, strength=1.4, played=1)], sharp=32)
    return {"title": "Hoop"}


def roadspikes():
    """A thicket of dark crystal that grows from one root below the road. It leans to the right."""
    luck = np.random.default_rng(12)
    parts = []
    for k, (x, y, lean, away, tall, r) in enumerate([(0.10, 0.00, 0.34, 0.02, 1.75, 0.135), (-0.06, 0.20, 0.10, 0.30, 1.18, 0.105), (0.05, -0.22, 0.16, -0.34, 1.05, 0.100), (0.30, 0.14, 0.78, 0.22, 1.25, 0.100), (0.28, -0.14, 0.86, -0.26, 1.00, 0.092),
                                                     (-0.14, -0.04, -0.12, -0.06, 0.72, 0.080), (0.16, 0.34, 0.42, 0.62, 0.70, 0.070), (0.12, -0.36, 0.36, -0.70, 0.62, 0.066), (0.42, 0.00, 1.15, 0.02, 0.72, 0.070), (-0.10, 0.36, -0.10, 0.60, 0.42, 0.050), (-0.08, -0.34, -0.06, -0.55, 0.40, 0.048)]):
        way = unit(np.array([lean, away, 1.0]))
        parts.append(crystal((x * 0.35, y * 0.35, -1.0), np.array([x, y, -0.18]) + way * (tall + 0.18), r, 6 if k % 3 else 5, 0.13, luck.uniform(0.58, 0.76), k, (0, 1), np.array([0.020, 0.020, 0.032]) * luck.uniform(0.7, 1.5), heart=0.30))
    place("Spikes", join(parts), [paint("Dark crystal", rough=0.07, coat=1), paint("Edges", rough=0.6, base=0x050505, corners=False, glow=0xc08cff, strength=1.2, played=1)], sharp=25)
    return {"title": "Spikes"}


def roadpillar():
    """A column on a heavy foot that telescopes up to six units, the thinnest part first."""
    STEEL = np.array([0.34, 0.35, 0.42])
    def octagon(profile, material, n=8, turn=0.5, **k):
        return lathe(np.asarray(profile, float), n, material, **k).turn(turn * TAU / n)
    foot = [octagon([(0.30, 0.02), (0.50, 0.0), (0.62, 0.10), (0.62, 0.34), (0.585, 0.40), (0.52, 0.42), (0.50, 0.30), (0.30, 0.30)], 0, color=STEEL * 0.24),
            octagon([(0.555, 0.423), (0.530, 0.423)], 1, color=1, glow=1.0)]
    foot[1].along[:] = 0
    foot = join(foot)
    # Each part is as long as the others and fits into the one below it.
    long, sections = 1.42, []
    for k, r in enumerate((0.46, 0.41, 0.36, 0.31)):
        parts = [lathe(np.array([(r * 0.86, z) for z in np.linspace(0.0, long, 5)]), 64, 0, wave=lambda q, z, w, u: (q * (1 - 0.12 * np.abs(np.cos(w * 8)) ** 3), z), color=STEEL * 0.8)]
        for z, big in ((0.42, 0), (0.86, 0), (long - 0.12, 1)):
            w, h = (r + 0.030 if k == 3 else r, 0.120) if big else (r - 0.015, 0.055)
            parts.append(octagon([(r * 0.8, z), (w - 0.03, z), (w, z + 0.03), (w, z + h - 0.03), (w - 0.03, z + h), (0.001 if big else r * 0.8, z + h)], 0, color=STEEL * (1.4 if big else 0.25)))
            if big:
                parts.append(octagon([(w + 0.004, z + 0.035), (w + 0.004, z + 0.085)], 1, color=1, glow=1.0))
        for q in range(4):
            parts.append(block(0.030, 0.020, long - 0.30, 0.004, 1, 1.0, glow=0.55).move(0, -r * 0.875, 0.10).turn(q * TAU / 4 + TAU / 8))
        part = join(parts)
        part.along[:] = (0.3 + 1.36 * k + part.points[:, 2]) / 6
        sections.append(part)

    def build(o):
        # The top one goes first. Each pulls the next one up when it is out.
        rows = [foot]
        for k, part in enumerate(sections):
            up = np.clip(o * 4 - (3 - k), 0, k + 1)
            rows.append(part.copy().move(0, 0, 0.30 - long + 0.012 * k + 1.36 * up))
        return join(rows)
    ob = place("Pillar", build(0), [paint("Iron", metal=1, rough=0.42), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x8a9cff, strength=1.0, played=1)], sharp=30)
    move(ob, [build(i / 4).points for i in range(5)], 1)
    return {"title": "Pillar", "poses": 5}


def fin(outline, thick, material=(0, 1), color=1.0, edge=0.035, lit=None):
    """A flat blade cut to an outline of (along, up), with a line of light on part of its edge."""
    o = np.asarray(outline, float)
    n = len(o)
    d = unit(np.roll(o, -1, 0) - np.roll(o, 1, 0))
    inside = o + np.stack([-d[:, 1], d[:, 0]], 1) * edge
    mid = o.mean(0)
    parts = []
    for side in (-1, 1):
        x = side * thick / 2
        ring = np.concatenate([np.stack([np.full(n, x * 0.25), o[:, 0], o[:, 1]], 1), np.stack([np.full(n, x), inside[:, 0], inside[:, 1]], 1), [[x, mid[0], mid[1]]]])
        f = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)] + [(n + i, n + (i + 1) % n, 2 * n) for i in range(n)]
        parts.append(Clay(ring, f if side > 0 else [tuple(reversed(q)) for q in f], material[0], color=color))
    if lit is not None:
        p = o[lit[0]:lit[1]]
        parts.append(tube(np.stack([0 * p[:, 0], p[:, 0], p[:, 1]], 1), 0.017, 6, material=material[1], color=1, glow=1.0))
    return join(parts)


def roadfin():
    """A row of these stands on the outside of a bend, leaning over the road. It is one for the right side."""
    lead = spline([(0.0, 0.0), (0.16, 0.30), (0.44, 0.66), (0.86, 0.92)], 14)
    back = spline([(0.86, 0.92), (0.66, 0.52), (0.60, 0.22), (0.62, 0.0)], 10)[1:]
    outline = np.concatenate([lead, back])[::-1]
    c = fin(outline, 0.075, (0, 1), np.array([0.40, 0.42, 0.50]), 0.045, (len(back) - 0, len(outline)))
    for k, (y, z) in enumerate([(0.34, 0.16), (0.40, 0.30), (0.50, 0.44)]):
        for x in (-0.040, 0.040):
            c = c + block(0.012, 0.17 - 0.02 * k, 0.018, 0.003, 1, 1.0, glow=0.6).move(x, y, z)
    c.along = np.clip(c.points[:, 2] / 0.92, 0, 1)
    place("Fin", c.turn(-0.34, "y"), [paint("Steel", metal=1, rough=0.20), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0x7fe8ff, strength=1.4, played=1)], sharp=30)
    return {"title": "Fin"}


def roadgate():
    """Two crescents that meet over the road: beyond them another world begins."""
    STEEL = np.array([0.62, 0.64, 0.74])
    parts = []
    path = spline([(1.30, 0, -1.10), (1.62, 0, 0.0), (1.92, 0, 1.30), (1.70, 0, 2.70), (0.92, 0, 3.80), (0.04, 0, 4.45)], 90)
    u = np.linspace(0, 1, 90)
    r = 0.150 * np.sin(np.clip(0.10 + 0.88 * u, 0, 1) * math.pi) ** 0.7 + 0.012
    rib = 1 + 0.10 * np.maximum(0, np.sin(u * 26 * TAU)) ** 0.8 * smooth(0.05, 0.15, u) * (1 - smooth(0.72, 0.9, u))
    parts.append(tube(path, r * rib, 14, flat=1.0, material=0, color=STEEL * 0.8))
    t, a, b = frames(path)
    inner = unit(np.stack([-t[:, 2], 0 * u, t[:, 0]], 1))
    inner = inner * np.sign((inner * (np.array([0.0, 0, 1.4]) - path)).sum(1, keepdims=True))
    for y, g in ((-0.045, 1.0), (0.045, 1.0)):
        parts.append(tube((path + inner * (r * 1.02)[:, None] + [0, y, 0])[4:86], 0.0165, 7, material=1, color=1, glow=g))
        parts[-1].along = np.concatenate([np.repeat(u[4:86], 7), [u[4], u[85]]])
    for k in range(9):
        i = 12 + 8 * k
        o = -inner[i]
        c = crystal(path[i] + o * r[i] * 0.7, path[i] + o * (r[i] + 0.34 - 0.02 * k) + t[i] * 0.16, 0.050, 4, 0.18, 0.35, 40 + k, (0, 1), STEEL * 0.4, 1.0, 0.0)
        c.along[:] = u[i]
        parts.append(c)
    half = join(parts)
    # A jewel where they meet.
    gem = crystal((0, 0, 4.75), (0, 0, 4.02), 0.13, 6, 0.10, 0.5, 9, (0, 1), STEEL * 0.4, 1.0, 0.0)
    gem.along[:] = 1
    place("Gate", join([half, mirror(half), gem]), [paint("Steel", metal=1, rough=0.18), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0xffffff, strength=1.4, played=1)], sharp=36)
    return {"title": "Gate"}


def roadarm():
    """A huge arm that rises on the right and curls over the road. A wave runs along it."""
    poses, segments, around, long = 12, 30, 26, 10.5
    knots = 1 - (1 - np.arange(segments + 1) / segments) ** 1.25
    inner = np.array([0.0, 0.05, 0.35, 0.68, 0.94, 0.985])
    rows = np.concatenate([[mix(knots[i], knots[i + 1], f) for f in inner] for i in range(segments)] + [[1.0]])
    saw = np.concatenate([np.array([0.0, 0.10, 0.52, 0.80, 1.0, 0.94])] * segments + [[0.0]])
    seam = np.concatenate([np.array([1.0, 0.10, 0, 0, 0, 0.35])] * segments + [[0.0]])
    fine = np.linspace(0, 1, 400)
    a = np.arange(around) / around * TAU

    def shape(phase):
        theta = 0.46 - 3.05 * fine ** 1.32 - 2.3 * fine ** 5 + 0.26 * np.sin(TAU * (phase - 1.15 * fine)) * smooth(0.02, 0.5, fine)
        x, z = np.cumsum(np.sin(theta)) * long / 400, np.cumsum(np.cos(theta)) * long / 400
        y = 0.75 * fine * np.sin(TAU * (phase - 0.85 * fine) + 0.8)
        at = lambda q: np.interp(rows, fine, q)
        path, th = np.stack([at(x), at(y), at(z)], 1), at(theta)
        out = np.stack([np.cos(th), 0 * th, -np.sin(th)], 1)
        return path, out, np.array([0, 1.0, 0])
    r = 0.66 * (1 - rows) ** 0.82 + 0.030
    back = smooth(-0.25, 0.45, np.cos(a))
    push = 1 + 0.20 * saw[:, None] * back[None] - 0.10 * smooth(0.5, 1.0, -np.cos(a))[None]
    ridge = 0.10 * np.exp(-((np.minimum(a, TAU - a)) / 0.22) ** 2)[None] * (0.4 + 0.6 * saw[:, None])

    def build(phase):
        path, out, y = shape(phase)
        p = path[:, None] + (out[:, None] * np.cos(a)[None, :, None] + y[None, None] * np.sin(a)[None, :, None]) * (r[:, None] * (push + ridge))[..., None]
        skin_ = Clay(p.reshape(-1, 3), [tuple(reversed(f)) for f in grid(len(rows), around, wrap_v=True)], 0)
        skin_.along = np.repeat(rows, around)
        tone = mix(np.array([0.020, 0.018, 0.034]), np.array([0.075, 0.060, 0.120]), (saw[:, None] * back[None])[..., None])
        skin_.color = tone.reshape(-1, 3)
        skin_.glow = np.clip(seam[:, None] * smooth(0.30, 0.70, back)[None], 0, 1).reshape(-1)
        parts = [skin_]
        for k in range(2, segments - 1):
            i = k * 6 + 3
            n = -out[i]
            for side in (-1, 1):
                w = 0.40
                d = n * math.cos(w) + y * math.sin(w) * side
                along_ = unit(path[i + 1] - path[i - 1])
                size = r[i] * 0.235
                cup = ball(1.0, 1, 1, color=1, glow=1.0)
                m = np.stack([along_ * size, np.cross(d, along_) * size, d * size * 0.55])
                cup.points = cup.points @ m + path[i] + d * r[i] * 0.93
                cup.along[:] = rows[i]
                parts.append(cup)
            if k % 2 == 0:
                tip = path[i] + out[i] * (r[i] * 1.75 + 0.05) + unit(path[i + 1] - path[i - 1]) * r[i] * 0.75
                foot = path[i] + out[i] * r[i] * 1.05
                parts.append(tube(np.array([foot, mix(foot, tip, 0.5) + out[i] * r[i] * 0.08, tip]), np.array([0.150, 0.085, 0.004]) * (r[i] / 0.5), 6, material=0, color=np.array([0.10, 0.09, 0.16])))
                parts[-1].along[:] = rows[i]
        return join(parts)
    ob = place("Arm", build(0), [paint("Hide", rough=0.24, coat=0.9, metal=0.55), paint("Cups", rough=0.4, base=0x06060a, corners=False, glow=0xb48cff, strength=0.8, played=1)], sharp=50)
    move(ob, [build(i / poses).points for i in range(poses)], 3)
    return {"title": "Arm", "poses": poses}


def roadpetal():
    """One petal of the great blossom at the end of the road, from closed to open. It is one unit long and
    grows out of the origin: up is away from the middle of the blossom, -y is where that looks.
    The middle is 0.4 below its foot, and the tip of a closed petal lies there."""
    poses, rows, ribs, foot = 12, 44, 23, 0.40
    u = np.linspace(0, 1, rows)
    half = 0.335 * (0.56 + 0.44 * smooth(0, 0.42, u)) * np.clip(1 - u ** 2.8, 0, 1) ** 0.75 + 0.003
    rim = np.minimum(0.0135, half * 0.6)
    # Across: the lit edge, the ribs, the lit edge.
    inside = np.linspace(-1, 1, ribs)
    across = np.concatenate([-half[:, None], inside[None] * (half - rim)[:, None], half[:, None]], 1)
    v = across / half.max()
    raised = np.concatenate([[0], (np.arange(ribs) % 4 == 1) * 1.0, [0]])
    fine = np.linspace(0, 1, 400)

    def build(o):
        # How far it leans away from the axis: closed it bends in, open it bends back. The foot opens first.
        e = smooth(0, 1, np.clip(o * 1.4 - 0.4 * fine, 0, 1))
        a = mix(np.radians(24 - 102 * fine), np.radians(50 + 64 * fine ** 1.2), e)
        run = lambda f: np.interp(u, fine, np.concatenate([[0], np.cumsum((f[1:] + f[:-1]) / 2)]) / 399)
        out, up = run(np.sin(a)), run(np.cos(a))
        a, e = np.interp(u, fine, a), np.interp(u, fine, e)
        n = np.stack([np.cos(a), -np.sin(a)], 1)
        bend = mix(np.maximum(foot + out, 0.24), 0.95, e)[:, None]
        x, sag = bend * np.sin(across / bend), bend * (1 - np.cos(across / bend))
        # One edge lies over its neighbor, the other one under.
        off = 0.040 * v - sag
        sheets = []
        for side in (1, -1):
            h = off + side * 0.008 + (0.007 * raised[None] * (half[:, None] > 0.05) if side > 0 else 0)
            r, z = foot + out[:, None] + n[:, :1] * h, up[:, None] + n[:, 1:] * h
            # Closed petals wind around each other like those of a morning glory.
            w = (mix(1.05, 0.08, o) * u ** 1.5)[:, None]
            sheets.append(np.stack([x * np.cos(w) + r * np.sin(w), -z, r * np.cos(w) - x * np.sin(w) - foot], -1).reshape(-1, 3))
        return np.concatenate(sheets)
    m = ribs + 2
    IRON = np.array([0.30, 0.29, 0.36])
    uu = np.repeat(u, m)
    veins = np.tile(raised, rows) * 0.62 * (1 - uu) ** 0.7 + 0.34 * np.exp(-uu / 0.16)
    edge = np.tile(np.concatenate([[1, 1], np.zeros(ribs - 2), [1, 1]]), rows)
    points = build(0)
    k = rows * m
    c = Clay(points, [], 0, color=IRON, along=np.concatenate([uu, uu]))
    c.glow = np.concatenate([edge, np.maximum(edge, veins)])
    for sheet_, first in ((0, 0), (1, k)):
        for i in range(rows - 1):
            for j in range(m - 1):
                q = first + i * m + j
                c.faces.append((q, q + 1, q + m + 1, q + m))
                c.material.append(1 if j in (0, m - 2) else 2 if sheet_ else 0)
    for i in range(rows - 1):
        for j in (0, m - 1):
            q = i * m + j
            c.faces.append((q, q + m, q + m + k, q + k))
            c.material.append(1)
    ob = place("Petal", c, [paint("Iron", metal=1, rough=0.30), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0xff5a2a, strength=1.0, played=1), paint("Inside", metal=0.8, rough=0.38, glow=0xff5a2a, strength=0.6, played=1)], sharp=50)
    move(ob, [build(i / (poses - 1)) for i in range(poses)], 2)
    return {"title": "Petal", "poses": poses}


def roadheart():
    """What the blossom hides: a deep well with rings of light, a fire at its end, and threads around its mouth."""
    IRON = np.array([0.20, 0.19, 0.25])
    parts, steps = [], 7
    # The petals stand on a dark dish.
    parts.append(lathe(np.array([(3.7, 0.0), (5.2, 0.25), (6.8, 0.62), (8.0, 1.2), (8.2, 1.9)]), 96, 0, wave=lambda r, z, w, u: (r, z + 0.10 * np.cos(w * 24) * smooth(3.7, 6.0, r)), color=IRON * 0.7))
    flutes = lambda r, z, w, u: (r * (1 - 0.045 * np.abs(np.cos(w * 12)) ** 3), z)
    for k in range(steps):
        r, deep, next_ = 3.7 * 0.86 ** k, 1.35 * k, 3.7 * 0.86 ** (k + 1)
        lit = 0.02 + 0.45 * (k / (steps - 1)) ** 1.6
        parts.append(lathe(np.array([(r, deep), (r, deep + 0.5), (r, deep + 1.0)]), 96, 0, wave=flutes, color=IRON, glow=[lit * 0.6, lit * 0.8, lit]))
        parts.append(lathe(np.array([(r * 0.985, deep + 1.02), (r * 0.945, deep + 1.10)]), 96, 1, color=1, glow=0.35 + 0.65 * k / (steps - 1)))
        parts.append(lathe(np.array([(r * 0.945, deep + 1.12), (next_, deep + 1.35)]), 96, 0, color=IRON * 0.8, glow=[lit, lit * 1.2]))
    parts.append(lathe(np.array([(0.001, 9.5), (0.45, 9.5), (0.95, 9.5), (1.35, 9.45)]), 48, 1, color=1, glow=[1.0, 0.9, 0.6, 0.25]))
    well = join(parts).turn(-math.pi / 2, "x")
    luck = np.random.default_rng(5)
    threads = []
    for ring, (n, r, tip, tall) in enumerate([(12, 3.35, 2.75, 3.6), (12, 2.85, 1.95, 4.6)]):
        for k in range(n):
            w = (k + 0.5 * ring + luck.uniform(-0.16, 0.16)) * TAU / n
            d, h = np.array([math.cos(w), 0, math.sin(w)]), tall * luck.uniform(0.86, 1.12)
            path = spline([d * r + [0, 1.4, 0], d * (r - 0.25) + [0, -0.3 * h, 0], d * mix(r, tip, 0.75) + [0, -0.75 * h, 0], d * tip + [0, -h, 0]], 16)
            threads.append(tube(path, np.linspace(0.060, 0.032, 16), 6, material=0, color=IRON * 1.6))
            threads.append(ball(1.0, 2, 1, color=1, glow=1.0).scale(0.105, 0.20, 0.105).move(*path[-1]))
    place("Heart", join([well] + threads), [paint("Iron", metal=0.8, rough=0.36, glow=0xff5a2a, strength=0.5, played=1), paint("Light", rough=0.6, base=0x050505, corners=False, glow=0xff5a2a, strength=1.4, played=1)], sharp=34)
    return {"title": "Heart"}


models = {f.__name__: f for f in (beetle, beetlecase, beetlewing, roadplate, roadside, roadrail, roadpad, roadbar, roadhoop, roadspikes, roadpillar, roadfin, roadgate, roadarm, roadpetal, roadheart)}
