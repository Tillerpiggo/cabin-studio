"""The brass music machine: a clockwork that shoots steel balls, and what they land on.

Everything is made the way a watchmaker would: turned on a lathe, cut from sheet
with its edges broken, bent from rod, and held together by screws. Metal is dark
where a cloth does not reach and bright on its edges.
"""
import math
import bpy
import kit
import numpy as np
from mathutils.geometry import tessellate_polygon
from kit import *

W = light
BRASS, GOLD, COPPER = np.array([0.80, 0.52, 0.19]), np.array([0.95, 0.63, 0.22]), np.array([0.84, 0.36, 0.20])
BRONZE, STEEL, SOOT = np.array([0.50, 0.29, 0.12]), np.array([0.70, 0.72, 0.76]), np.array([0.10, 0.055, 0.025])
WOOD, NIGHT, CREAM, RUBY = W(0x3a160c), W(0x0c1c46), W(0xf1e0b8), W(0xc01828)


# The workshop.

TILE = 0.42   # how far a picture of brushed metal or wood reaches


def laid(c, u, v, period=0.0):
    """Says where a picture lies on a shape. Where it closes, u goes round by `period`."""
    n = len(c.points)
    c.uv = np.stack([np.broadcast_to(u, (n,)), np.broadcast_to(v, (n,))], 1).astype(float)
    c.period = np.broadcast_to(float(period), (n,)).copy()
    return c


def join(parts):
    out = kit.join(parts)
    for p in parts:
        if not hasattr(p, "uv"):
            laid(p, p.points[:, 0] / TILE, p.points[:, 1] / TILE)
    out.uv, out.period = np.concatenate([p.uv for p in parts]), np.concatenate([p.period for p in parts])
    return out


def rounded(points, r=0.006, n=3, closed=False):
    """A line with its corners rounded. A point can bring a radius of its own."""
    p, rs, out = [np.array(q[:2], float) for q in points], [q[2] if len(q) > 2 else r for q in points], []
    m = len(p)
    for i in range(m):
        if rs[i] <= 0 or (not closed and i in (0, m - 1)):
            out.append(p[i])
            continue
        b = p[i]
        u, v = p[i - 1] - b, p[(i + 1) % m] - b
        lu, lv = np.linalg.norm(u), np.linalg.norm(v)
        u, v = u / max(lu, 1e-9), v / max(lv, 1e-9)
        a = math.acos(float(np.clip(np.dot(u, v), -1, 1)))
        if a > math.pi - 0.06 or a < 0.02:
            out.append(b)
            continue
        t = min(rs[i] / math.tan(a / 2), 0.46 * lu, 0.46 * lv)
        rad, mid = t * math.tan(a / 2), b + unit(u + v) * t / math.cos(a / 2)
        s, e = b + u * t - mid, b + v * t - mid
        a0 = math.atan2(s[1], s[0])
        d = (math.atan2(e[1], e[0]) - a0 + math.pi) % TAU - math.pi
        out += [mid + rad * np.array([math.cos(a0 + d * k / n), math.sin(a0 + d * k / n)]) for k in range(n + 1)]
    return np.array(out)


def outward(c):
    """Turns the faces of a closed shape so that they look out."""
    v = 0.0
    for f in c.faces:
        a = c.points[f[0]]
        for i in range(1, len(f) - 1):
            v += np.dot(a, np.cross(c.points[f[i]], c.points[f[i + 1]]))
    if v < 0:
        c.faces = [tuple(reversed(f)) for f in c.faces]
    return c


def aged(c, tone, dirt=0.75, shine=0.22, cloud=0.10, seed=0.0, soot=SOOT):
    """Metal as it gets in use: dark in corners, bright on edges, never even."""
    outward(c)
    p, n = c.points, c.normals()
    e = np.array([(f[i], f[(i + 1) % len(f)]) for f in c.faces for i in range(len(f))], int)
    d = unit(p[e[:, 1]] - p[e[:, 0]])
    total, many = np.zeros(len(p)), np.zeros(len(p))
    np.add.at(total, e[:, 0], (n[e[:, 0]] * d).sum(1))
    np.add.at(total, e[:, 1], -(n[e[:, 1]] * d).sum(1))
    np.add.at(many, e[:, 0], 1)
    np.add.at(many, e[:, 1], 1)
    bend = total / np.maximum(many, 1)
    k = 1 + cloud * fbm(p * 7, 3, seed)[:, None]
    tone = np.asarray(tone, float) * k
    tone = mix(tone, np.asarray(soot) * k, (dirt * smooth(0.03, 0.30, bend))[:, None])
    c.color = np.clip(tone * (1 + shine * smooth(0.05, 0.35, -bend))[:, None], 0, 1)
    return c


def turned(profile, around=48, material=0, tone=BRASS, r=0.006, n=3, wave=None, **age):
    """Something from the lathe: a profile of (radius, height), corners broken."""
    q = rounded(profile, r, n)
    q[:, 0] = np.maximum(q[:, 0], 0.0004)
    c = aged(lathe(q, around, material, wave=wave, glow=0), tone, **age)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(q, axis=0), axis=1))])
    times = max(1, round(TAU * q[:, 0].max() / TILE))
    return laid(c, np.tile(np.arange(around) / around * times, len(q)), np.repeat(s / TILE, around), times)


def cut(loops, thick, bevel=0.004, steps=2, material=0, tone=BRASS, **age):
    """Sheet metal with an outline and holes, lying flat, its edges broken."""
    rings, points, faces, start = [], [], [], 0
    for i, l in enumerate(loops):
        l = np.asarray(l, float)
        turn = (l[:, 0] * np.roll(l[:, 1], -1) - np.roll(l[:, 0], -1) * l[:, 1]).sum()
        l = l if (turn > 0) == (i == 0) else l[::-1]
        a, b = unit(l - np.roll(l, 1, 0)), unit(np.roll(l, -1, 0) - l)
        side = unit(np.stack([-(a + b)[:, 1], (a + b)[:, 0]], 1))
        wide = 1 / np.maximum((side * np.stack([-a[:, 1], a[:, 0]], 1)).sum(1), 0.62)
        rings.append((l, side * wide[:, None]))
    levels = [(-math.pi / 2 + math.pi / 2 * k / steps, -1) for k in range(steps + 1)] + [(math.pi / 2 * k / steps, 1) for k in range(steps + 1)]
    caps = {-1: [], 1: []}
    for l, side in rings:
        n, m = len(l), len(levels)
        for a, s in levels:
            q = l + side * bevel * (1 - math.cos(a))
            points.append(np.concatenate([q, np.full((n, 1), s * (thick / 2 - bevel) + bevel * math.sin(a))], 1))
        for i in range(m - 1):
            for j in range(n):
                faces.append((start + i * n + j, start + i * n + (j + 1) % n, start + (i + 1) * n + (j + 1) % n, start + (i + 1) * n + j))
        caps[-1].append(range(start, start + n))
        caps[1].append(range(start + (m - 1) * n, start + m * n))
        start += n * m
    points = np.concatenate(points)
    for s, lists in caps.items():
        flat = [i for l in lists for i in l]
        for t in tessellate_polygon([[tuple(points[i]) for i in l] for l in lists]):
            f = tuple(flat[i] for i in t)
            z = np.cross(points[f[1]] - points[f[0]], points[f[2]] - points[f[0]])[2]
            faces.append(f if z * s > 0 else tuple(reversed(f)))
    return aged(Clay(points, faces, material, glow=0, along=0), tone, **age)


def circle(r, n=48, at=(0, 0), start=0.0):
    a = start + np.arange(n) / n * TAU
    return np.stack([at[0] + r * np.cos(a), at[1] + r * np.sin(a)], 1)


def rod(points, radius, n=40, around=10, material=0, tone=BRASS, smoothly=True, flat=1.0, **age):
    """A bent rod."""
    path = spline(points, n) if smoothly else np.asarray(points, float)
    c = aged(tube(path, radius, around, material=material, flat=flat, glow=0), tone, **age)
    long = np.linalg.norm(np.diff(path, axis=0), axis=1).sum()
    turn = np.concatenate([np.tile(np.arange(around) / around, len(path)), [0, 0]])
    return laid(c, c.along * long / TILE, turn * TAU * np.max(radius) / TILE)


def ring(radius, thick, around=72, sides=10, material=0, tone=BRASS, tall=1.0, **age):
    """A closed ring that lies flat."""
    a, b = np.arange(around) / around * TAU, np.arange(sides) / sides * TAU
    r = radius + thick * np.cos(b)[None]
    p = np.stack([r * np.cos(a)[:, None], r * np.sin(a)[:, None], np.broadcast_to(thick * tall * np.sin(b)[None], (around, sides))], -1).reshape(-1, 3)
    c = aged(Clay(p, grid(around, sides, True, True), material, glow=0, along=np.repeat(a / TAU, sides)), tone, **age)
    times = max(1, round(TAU * radius / TILE))
    return laid(c, np.repeat(a / TAU * times, sides), np.tile(b * thick / TILE, around), times)


def bead(r, material=0, tone=BRASS, detail=2, **age):
    return aged(ball(r, detail, material, glow=0), tone, **age)


def screw(r, material=0, tone=GOLD, turn=0.0):
    """A slotted head, seen from above."""
    parts = [turned([(0, 0), (r, 0), (r, r * 0.18), (0, r * 0.20)], 20, material, tone * 0.35, r * 0.05, 1)]
    a = np.linspace(0.20, math.pi - 0.20, 9)
    for s in (0, math.pi):
        half = np.stack([r * 0.97 * np.cos(a), r * 0.97 * np.sin(a)], 1)
        parts.append(cut([half], r * 0.46, r * 0.14, 2, material, tone, cloud=0).move(0, 0, r * 0.30).turn(s))
    return join(parts).turn(turn)


def stand(c, way, at=(0, 0, 0)):
    """Turns something that looks up so that it looks `way`, and puts it there."""
    way = unit(np.asarray(way, float))
    side = np.cross([0, 0, 1.0], way)
    s, k = np.linalg.norm(side), way[2]
    if s > 1e-6:
        x = side / s
        m = np.array([[0, -x[2], x[1]], [x[2], 0, -x[0]], [-x[1], x[0], 0]])
        c.points = c.points @ (np.eye(3) + m * s + m @ m * (1 - k)).T
    elif k < 0:
        c.points = c.points * [1, -1, -1]
    return c.move(*at)


def around(make, count, start=0.0):
    """The same part a number of times around the middle."""
    return [make(k).turn(start + k * TAU / count) for k in range(count)]


def made(name, parts, materials, sharp=34, even=True):
    """Hands it to Blender. Flat faces stay flat next to round edges."""
    c = parts if isinstance(parts, Clay) and hasattr(parts, "uv") else join([parts] if isinstance(parts, Clay) else parts)
    ob = place(name, c, materials, sharp)
    # Each corner of a face gets its place on the picture, past the seam if need be.
    mesh = ob.data
    v, first, count = (np.empty(len(x), np.int32) for x in (mesh.loops, mesh.polygons, mesh.polygons))
    mesh.loops.foreach_get("vertex_index", v)
    mesh.polygons.foreach_get("loop_start", first)
    mesh.polygons.foreach_get("loop_total", count)
    uv, face = c.uv[v].copy(), np.repeat(np.arange(len(count)), count)
    top = np.full(len(count), -1e9)
    np.maximum.at(top, face, uv[:, 0])
    p = c.period[v]
    uv[:, 0] += np.where((p > 0) & (top[face] - uv[:, 0] > p / 2), p, 0)
    mesh.uv_layers.new(name="UV").uv.foreach_set("vector", uv.astype(np.float32).reshape(-1))
    if even:
        m = ob.modifiers.new("Even", "WEIGHTED_NORMAL")
        m.keep_sharp = True
    return ob


def picture(name, rgb):
    """An image from numbers, rows from the bottom up."""
    if name in bpy.data.images:
        return bpy.data.images[name]
    h, w = rgb.shape[:2]
    im = bpy.data.images.new(name, w, h, alpha=False)
    im.pixels.foreach_set(np.concatenate([np.clip(rgb, 0, 1), np.ones((h, w, 1))], 2).astype(np.float32).reshape(-1))
    im.pack()
    return im


def printed(c):
    c = np.clip(c, 0, 1)
    return np.where(c < 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-9), 1 / 2.4) - 0.055)


def smear(n, along, across, seed):
    """Noise that repeats, stretched by so many points each way, from about -1 to 1."""
    g = np.random.default_rng(seed).normal(size=(n, n))
    f = np.fft.fftfreq(n)
    k = np.exp(-2 * (math.pi * along * f[None]) ** 2 - 2 * (math.pi * across * f[:, None]) ** 2)
    g = np.real(np.fft.ifft2(np.fft.fft2(g) * k))
    return (g - g.mean()) / g.std()


def brushed(m, name, rough, cloud=0.05, deep=0.055, n=128):
    """Fine lines from a brush, and a roughness that is never even."""
    line = 0.90 * smear(n, 44, 0.5, 1) + 0.15 * smear(n, 30, 1.6, 2)
    way = np.stack([0.02 * smear(n, 6, 6, 3), deep * line, np.ones((n, n))], -1)
    way = way / np.linalg.norm(way, axis=-1, keepdims=True)
    tree, b = m.node_tree, m.node_tree.nodes["Principled BSDF"]
    a = tree.nodes.new("ShaderNodeTexImage")
    a.image = picture("lines %.2f" % deep, way * 0.5 + 0.5)
    a.image.colorspace_settings.name = "Non-Color"
    bump = tree.nodes.new("ShaderNodeNormalMap")
    tree.links.new(a.outputs["Color"], bump.inputs["Color"])
    tree.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    k = rough + cloud * (0.7 * smear(n, 9, 9, 4) + 0.5 * line)
    c = tree.nodes.new("ShaderNodeTexImage")
    c.image = picture("wear " + name, np.stack([np.ones((n, n)), np.clip(k, 0.05, 1), np.ones((n, n))], -1))
    c.image.colorspace_settings.name = "Non-Color"
    split = tree.nodes.new("ShaderNodeSeparateColor")
    tree.links.new(c.outputs["Color"], split.inputs["Color"])
    tree.links.new(split.outputs["Green"], b.inputs["Roughness"])
    return m


def veneer(name="Lacquered wood", dark=0x260c05, pale=0x7a3516, n=256):
    """Wood under lacquer. Its fibers run along u."""
    g = 0.5 + 0.17 * smear(n, 46, 1.1, 11) + 0.15 * smear(n, 60, 5, 12) + 0.10 * smear(n, 20, 16, 13) - 0.10 * np.maximum(0, smear(n, 9, 0.7, 14) - 1.6)
    rgb = mix(W(dark), W(pale), np.clip(g, 0, 1)[..., None] ** 1.4)
    m = paint(name, closed=True, rough=0.38, coat=0.9, corners=False)
    node = m.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = picture("wood", printed(rgb))
    m.node_tree.links.new(node.outputs["Color"], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    return m


def metals(*names):
    """The paints of the workshop. All of them but glass are closed shapes."""
    make = {
        "brass": lambda: brushed(paint("Brass", closed=True, metal=1, rough=0.24), "brass", 0.25),
        "bright": lambda: paint("Polished brass", closed=True, metal=1, rough=0.11),
        "copper": lambda: brushed(paint("Copper", closed=True, metal=1, rough=0.27), "copper", 0.27),
        "steel": lambda: paint("Steel", closed=True, metal=1, rough=0.09),
        "lacquer": lambda: paint("Lacquer", closed=True, rough=0.42, coat=0.9),
        "wood": lambda: veneer(),
        "enamel": lambda: paint("Enamel", closed=True, rough=0.22, coat=1),
        "jewel": lambda: paint("Jewels", closed=True, rough=0.06, coat=1, skin=0xff5060, thin=0.8, glow=0xffffff, strength=0.05, played=1),
        "leather": lambda: paint("Leather", closed=True, rough=0.62, coat=0.12),
    }
    return [make[n]() for n in names]


# Clockwork.

MODULE = 0.0225


def wheel(teeth, spokes, thick=0.045, tone=BRASS, hub=0.05, rim=0.030, bend=0.0, seed=0.0, jewel=2):
    """A wheel of a clock: rounded teeth, a turned rim, spokes and a jewel."""
    m, rp = MODULE, MODULE * teeth / 2
    root, top, half = rp - 1.20 * m, rp + 0.92 * m, math.pi / teeth / 2 * 0.90
    outline = []
    for k in range(teeth):
        c = k * TAU / teeth
        side = [(root, half * 1.30), (root + 0.35 * m, half * 1.12), (rp, half), (rp + 0.40 * m, half * 0.80), (rp + 0.74 * m, half * 0.50), (top, half * 0.18)]
        outline += [(r, c - a) for r, a in side] + [(r, c + a) for r, a in reversed(side)]
    outline = np.array([(r * math.cos(a), r * math.sin(a)) for r, a in outline])
    r1, r2, w = hub + 0.012, root - rim, 0.013 + 0.012 * (rp > 0.3)
    holes = []
    if r2 - r1 > 0.03:
        for k in range(spokes):
            a0, a1 = k * TAU / spokes, (k + 1) * TAU / spokes
            r = np.linspace(r1, r2, 13)
            sway = bend * np.sin((r - r1) / (r2 - r1) * math.pi)
            up = [(x, a0 + w / x + s) for x, s in zip(r, sway)]
            down = [(x, a1 - w / x + s) for x, s in zip(r, sway)][::-1]
            far = [(r2, a) for a in np.linspace(up[-1][1], down[0][1], 12)[1:-1]]
            near = [(r1, a) for a in np.linspace(down[-1][1], up[0][1], 6)[1:-1]]
            loop = [(q[0], q[1], 0) for q in up] + [(*q, 0) for q in far] + [(*q, 0) for q in down] + [(*q, 0) for q in near]
            flat = [(q * math.cos(a), q * math.sin(a), 0.014 if i in (0, 12, 12 + len(far) + 1, 12 + len(far) + 13) else 0) for i, (q, a, _) in enumerate(loop)]
            holes.append(rounded(flat, 0, 3, True))
    disc = cut([outline] + holes, thick, 0.0035, 2, 0, tone, cloud=0.05, seed=seed)
    r, a = np.hypot(disc.points[:, 0], disc.points[:, 1]), np.arctan2(disc.points[:, 1], disc.points[:, 0]) / TAU % 1
    times = max(1, round(TAU * rp / TILE))
    parts = [laid(disc, a * times, r / TILE * 1.9, times)]
    edge = root - rim * 0.45
    parts.append(ring(edge, 0.006, max(40, teeth * 2), 8, 1, GOLD).move(0, 0, thick / 2))
    parts.append(turned([(0, thick / 2 - 0.002), (hub, thick / 2 - 0.002), (hub, thick / 2 + 0.010), (hub * 0.72, thick / 2 + 0.016), (hub * 0.60, thick / 2 + 0.030), (hub * 0.38, thick / 2 + 0.032), (0, thick / 2 + 0.030)], 36, 1, GOLD, 0.004))
    screws = {40: 5, 24: 3, 16: 4}[teeth]
    for k in range(screws):
        a = (k + 0.5) * TAU / screws
        parts.append(screw(hub * 0.11, 1, STEEL, k * 1.3).move(hub * 0.80 * math.cos(a), hub * 0.80 * math.sin(a), thick / 2 + 0.010))
    j = ball(hub * 0.36, 2, jewel, color=RUBY, glow=1).scale(1, 1, 0.55).move(0, 0, thick / 2 + 0.030)
    return parts + [j]


def ctwheel():
    """The big wheel, with cups that catch balls."""
    parts = wheel(40, 5, 0.05, BRASS, 0.075, 0.060, 0.20)
    for k in range(10):
        a = (k + 0.5) * TAU / 10
        v = np.linspace(0, 1, 9)
        bowl = np.concatenate([np.stack([0.040 * np.sin(v * math.pi / 2), -0.036 * np.cos(v * math.pi / 2)], 1), [(0.0425, 0.006), (0.039, 0.006)],
                               np.stack([0.0355 * np.cos(v * math.pi / 2), -0.031 * np.sin(v * math.pi / 2)], 1)])
        bowl[:, 0] = np.maximum(bowl[:, 0], 0.0004)
        cup = aged(lathe(bowl, 20, 3, glow=0), COPPER, 0.5)
        # They open against the turn, so that a ball drops in from above.
        parts.append(cup.turn(math.pi / 2, "x").turn(math.pi).move(0.372, 0, 0.062).turn(a))
        parts.append(turned([(0, 0.02), (0.010, 0.02), (0.010, 0.036), (0, 0.036)], 12, 1, GOLD, 0.002, 1).move(0.372, 0, 0).turn(a))
    made("Great Wheel", join(parts).turn(math.pi / 2, "x"), metals("brass", "bright", "jewel", "copper"))
    return {"title": "Great Wheel"}


def ctgear():
    made("Middle Gear", join(wheel(24, 6, 0.040, BRASS * 0.96, 0.050, 0.034, 0.0, 3)).turn(math.pi / 2, "x"), metals("brass", "bright", "jewel"))
    return {"title": "Middle Gear"}


def ctpinion():
    made("Pinion", join(wheel(16, 4, 0.055, COPPER * 1.02, 0.036, 0.022, 0.0, 5)).turn(math.pi / 2, "x"), metals("copper", "bright", "jewel"))
    return {"title": "Pinion"}


def ctball():
    made("Steel Ball", ball(1.0, 4, color=STEEL, glow=0), [paint("Steel", closed=True, metal=1, rough=0.07)], None, False)
    return {"title": "Steel Ball"}


# Shared furniture.

def foot(tall, wide=0.20, thick=0.020, legs=3, tone=BRASS, start=math.pi / 2):
    """Scrolled legs under a turned column, which ends at `tall`."""
    parts = []
    for k in range(legs):
        path = [(0.012, 0, 0.150), (wide * 0.34, 0, 0.150), (wide * 0.72, 0, 0.085), (wide * 0.90, 0, 0.022), (wide * 1.06, 0, 0.020), (wide * 1.10, 0, 0.052), (wide * 0.99, 0, 0.058)]
        u = np.linspace(0, 1, 30)
        leg = rod(path, thick * (1 - 0.55 * u), 30, 10, 0, tone)
        parts.append(leg.turn(start + k * TAU / legs))
        parts.append(bead(thick * 0.70, 1, GOLD).move(wide * 0.985, 0, 0.056).turn(start + k * TAU / legs))
    t = thick
    column = [(0, 0.100), (t * 0.9, 0.100), (t * 1.5, 0.118), (t * 1.5, 0.150), (t * 1.05, 0.162), (t * 1.05, 0.172), (t * 1.75, 0.190), (t * 1.75, 0.202), (t * 0.95, 0.220)]
    waist = tall * 0.55 + 0.10
    column += [(t * 0.72, 0.29), (t * 1.12, waist), (t * 1.12, waist + 0.012), (t * 0.66, waist + 0.05), (t * 0.62, tall - 0.05), (t * 1.2, tall - 0.035), (t * 1.2, tall - 0.012), (t * 0.8, tall), (0, tall)]
    parts.append(turned(column, 24, 0, tone, t * 0.22, 3))
    parts.append(turned([(0, 0.066), (t * 0.5, 0.070), (t * 0.85, 0.088), (t * 0.5, 0.104), (0, 0.108)], 18, 1, GOLD, t * 0.2, 2))
    return parts


def knob(r, material=1, tone=GOLD):
    """A knurled thumb screw, which looks up."""
    grip = lambda rr, z, w, u: (rr * np.where((z > r * 0.25) & (z < r * 0.85) & (rr > r * 0.8), 1 + 0.05 * np.cos(w * 18), 1), z)
    return turned([(0, 0), (r * 0.55, 0), (r * 0.55, r * 0.2), (r, r * 0.25), (r, r * 0.85), (r * 0.5, r * 1.0), (r * 0.32, r * 1.2), (0, r * 1.25)], 54, material, tone, r * 0.08, 2, grip)


def volute(size, turns=1.6, thick=0.02, material=0, tone=BRASS):
    """A scroll that begins at the origin going up and winds itself in to the right."""
    a = np.linspace(0, turns * TAU, 54)
    r = size * np.exp(-a * 0.26)
    x, z = size - r * np.cos(a), r * np.sin(a)
    c = rod(np.stack([x, 0 * x, z], 1), thick * (1 - 0.62 * a / a[-1]), 54, 10, material, tone, False)
    return join([c, bead(thick * 0.95, 1, GOLD).move(x[-1], 0, z[-1])])


# Drums.

def shell(r, deep, tone, material, lugs, hoop, hoop_tone, pattern=None, rope=None):
    """A drum that looks up. Its skin belongs at height 0."""
    parts, body = [], turned([(0, -deep + 0.004), (r * 0.94, -deep + 0.004), (r * 0.955, -deep), (r * 0.955, -0.004), (r * 0.93, -0.002), (r * 0.93, -r * 0.30), (0, -r * 0.30)], 72, material, tone, 0.004, 2, cloud=0.18, dirt=0.3, shine=0.1)
    parts.append(body)
    for z in (-0.014, -deep + 0.014):
        parts.append(turned([(r * 0.958, z - 0.018), (r * 1.030, z - 0.018), (r * 1.030, z + 0.022), (r * 0.975, z + 0.022), (r * 0.958, z - 0.018)], 72, hoop, hoop_tone, 0.005, 2))
        parts.append(ring(r * 1.031, 0.0045, 72, 8, 1, GOLD).move(0, 0, z + 0.002))
    if rope:
        # A cord runs up and down, and leather ears pull it tight.
        n = lugs * 2
        for k in range(n):
            t = np.linspace(0, 1, 9)
            a = (k + t) * TAU / n
            z = -0.012 + (0.022 - deep) * (t if k % 2 == 0 else 1 - t)
            parts.append(rod(np.stack([r * 1.012 * np.cos(a), r * 1.012 * np.sin(a), z], 1), 0.0095, 9, 7, rope, CREAM * 0.9, False, dirt=0.4, shine=0.1))
        for k in range(lugs):
            a = (2 * k + 1) * TAU / n
            ear = np.array([(0.0, -0.052), (0.034, -0.022), (0.026, 0.046), (0.0, 0.058), (-0.026, 0.046), (-0.034, -0.022)])
            parts.append(cut([rounded(ear, 0.012, 2, True)], 0.018, 0.005, 2, rope + 1, W(0x9a5a2c)).turn(math.pi / 2, "x").turn(math.pi / 2).move(r * 1.024, 0, -deep * 0.70).turn(a))
            parts.append(bead(0.0085, 1, GOLD, 1).move(r * 1.036, 0, -deep * 0.67).turn(a))
    else:
        for k in range(lugs):
            a = (k + 0.5) * TAU / lugs
            parts.append(aged(tube(np.array([(r * 1.050, 0, 0.004), (r * 1.050, 0, -deep - 0.004)]), 0.0065, 8, material=1, glow=0), GOLD).turn(a))
            for z in (0.012, -deep - 0.012):
                parts.append(turned([(0, -0.008), (0.013, -0.008), (0.013, 0.004), (0.007, 0.012), (0, 0.013)], 12, 1, GOLD, 0.002, 1).move(r * 1.050, 0, z).turn(a))
            lug = turned([(0, -0.050), (0.010, -0.046), (0.017, -0.030), (0.011, -0.014), (0.011, 0.014), (0.017, 0.030), (0.010, 0.046), (0, 0.050)], 14, 1, GOLD, 0.004, 2)
            parts.append(lug.move(r * 1.012, 0, -deep / 2).turn(a))
    return parts + (pattern(r, deep) if pattern else [])


def yoke(r, tall, tilt, wide=0.24, thick=0.024, low=False):
    """A fork that carries a drum between two pins, on a column or on a plate."""
    a = np.linspace(math.pi, TAU, 40)
    out = r * 1.13
    arm = np.stack([out * np.cos(a), 0 * a, tall + out * np.sin(a) * 1.02], 1)
    parts = [rod(arm, thick * (1.0 - 0.35 * np.abs(np.cos(a)) ** 3), 40, 12, 0, BRASS, False)]
    for s in (-1, 1):
        parts.append(turned([(0, -0.03), (thick * 1.25, -0.03), (thick * 1.25, 0.03), (0, 0.03)], 24, 0, BRASS, 0.006, 2).turn(math.pi / 2, "y").move(s * out, 0, tall))
        parts.append(knob(thick * 1.15).turn(s * math.pi / 2, "y").move(s * (out + 0.03), 0, tall))
        parts.append(rod([(s * r * 0.95, 0, tall), (s * out, 0, tall)], 0.012, 2, 10, 1, GOLD, False))
        parts.append(volute(0.050, 1.4, 0.010).turn(-0.5 * s, "y").scale(s, 1, 1).move(s * out * 0.72, 0, tall - out * 0.70))
    if not low:
        return parts + foot(tall - out * 1.02 + 0.01, wide, thick * 0.95)
    parts.append(turned([(0, 0), (wide, 0), (wide, 0.012), (wide * 0.92, 0.022), (wide * 0.42, 0.030), (0.052, 0.044), (0.046, 0.070), (0, 0.070)], 48, 0, BRASS, 0.005, 2))
    for k in range(4):
        a = (k + 0.5) * TAU / 4
        parts.append(screw(0.015, 1, STEEL, k * 1.1).move(wide * 0.70 * math.cos(a), wide * 0.70 * math.sin(a), 0.026))
    return parts


def drum(name, title, r, deep, tall, tilt, tone, material, lugs, hoop, hoop_tone, paints, pattern=None, rope=None, wide=0.24):
    legs, body = yoke(r, tall, tilt, wide, low=bool(rope)), join(shell(r, deep, tone, material, lugs, hoop, hoop_tone, pattern, rope))
    # The pins hold the drum at its middle, the skin is above.
    body.move(0, 0, deep / 2).turn(tilt, "x").move(0, 0, tall)
    made(title, join(legs + [body]), paints)
    print("CABIN", name, "skin at", [round(float(x), 4) for x in (0, tall + deep / 2 * math.cos(tilt), deep / 2 * math.sin(tilt))])
    return {"title": title}


def stars(count, tone, material):
    def pattern(r, deep):
        out = []
        for k in range(count):
            for z, s, o in ((-deep * 0.34, 1.0, 0), (-deep * 0.66, 0.7, 0.5)):
                a = np.arange(10) * TAU / 10 + math.pi / 2
                l = np.where(np.arange(10) % 2 == 0, 0.026, 0.0105) * s
                out.append(cut([np.stack([l * np.cos(a), l * np.sin(a)], 1)], 0.008, 0.0022, 1, material, tone).turn(math.pi / 2, "x").turn(math.pi / 2).move(r * 0.956, 0, z).turn((k + o) * TAU / count))
        return out
    return pattern


def ctkick():
    paints = metals("brass", "bright", "lacquer", "lacquer", "leather", "leather")
    return drum("ctkick", "Big Drum", 0.46, 0.34, 0.58, math.radians(42), W(0xa81c28), 2, 9, 3, W(0x3a120a), paints, None, 4, 0.25)


def ctsnare():
    return drum("ctsnare", "Snare Drum", 0.31, 0.17, 0.46, math.radians(35), COPPER, 2, 8, 0, BRASS, metals("brass", "bright", "copper"), None, None, 0.21)


def cttom():
    return drum("cttom", "Tom", 0.245, 0.27, 0.74, math.radians(40), NIGHT, 2, 6, 0, BRASS, metals("brass", "bright", "enamel"), stars(6, GOLD * 1.05, 1), None, 0.20)


def ctskin():
    """One skin for all drums, a unit wide. Its poses: at rest, pushed in, pushed out."""
    def f(push):
        def g(u, v):
            r, a = u * 1.0, v * TAU
            z = 0.035 * smooth(1.0, 0.93, u) + push * -(0.150 * np.exp(-(u / 0.34) ** 2) + 0.055 * np.clip(1 - u * u, 0, 1)) + push * 0.020 * np.cos(u * 11) * np.clip(1 - u * u, 0, 1)
            return r * np.cos(a), r * np.sin(a), z
        return g
    n = 512
    y, x = np.meshgrid((np.arange(n) + 0.5) / n * 2 - 1, (np.arange(n) + 0.5) / n * 2 - 1, indexing="ij")
    u, a = np.hypot(x, y), np.arctan2(y, x)
    p = np.stack([x * 2.2, y * 2.2, x * 0], -1)
    cloud, vein = fbm(p, 4, 3), np.exp(-(np.abs(fbm(p * 0.8, 3, 9)) / 0.030) ** 2)
    c = 0.27 * mix(W(0xf4dcae), W(0xb07c40), np.clip(0.30 + 0.45 * cloud + 0.25 * vein, 0, 1)[..., None])
    c = c * (1 - 0.35 * smooth(0.80, 1.0, u))[..., None]
    # A drum maker's print in brown ink: two rings, dots between them and a star.
    line = lambda at, wide: np.exp(-((u - at) / wide) ** 4)
    k = (a / TAU * 40) % 1 - 0.5
    dots = np.exp(-(((u - 0.785) ** 2 + (k * TAU / 40 * 0.785) ** 2) / 0.011 ** 2) ** 2)
    ray = np.abs(((a / TAU * 8) % 1) - 0.5) * 2
    long = np.where(np.floor(a / TAU * 8 + 0.5) % 2 == 0, 0.25, 0.15)
    star = smooth(-0.004, 0.004, long * (1 - ray) ** 1.6 * 0.9 + 0.035 - u) + line(0.285, 0.006)
    ink = np.clip(line(0.815, 0.010) + line(0.755, 0.005) + dots + 0.55 * star * (0.75 + 0.5 * cloud), 0, 1)
    c = mix(c, c * W(0x9a5426) * 1.1, ink[..., None] * 0.85)
    skin = paint("Skin", rough=0.52, coat=0.12, skin=0xc88040, thin=0.45, glow=0xffffff, strength=0.0, played=1, corners=False)
    node = skin.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = picture("print", printed(c))
    skin.node_tree.links.new(node.outputs["Color"], skin.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    glow = lambda u, v: (0.16 + 0.84 * np.exp(-(u / 0.50) ** 2)) * (1 - 0.55 * smooth(0.86, 1.0, u))
    base = sheet(f(0), 30, 72, 0, wrap_v=True, color=lambda u, v: (1 + 0 * u, 1 + 0 * u, 1 + 0 * u), glow=glow, thin=1.0)
    laid(base, base.points[:, 0] * 0.5 + 0.5, base.points[:, 1] * 0.5 + 0.5)
    ob = made("Drum Skin", base, [skin], None, False)
    move(ob, [sheet(f(x), 30, 72, 0, wrap_v=True).points for x in (0, 1, -1)], 1)
    return {"title": "Drum Skin", "poses": 3}


# The machine.

QUEUE = (0.656, 0.17)   # the balls that wait: how far from the middle, and how deep


def ctbody():
    """A clock's case on scrolled feet. The wheels run in front of its dial."""
    mid = 0.62
    parts = []
    # The foot of it: dark wood between brass mouldings.
    parts.append(turned([(0, 0), (0.500, 0), (0.500, 0.022), (0.478, 0.034), (0.478, 0.044), (0.452, 0.058), (0.436, 0.092), (0.436, 0.104), (0.462, 0.118), (0.462, 0.136), (0.440, 0.146), (0, 0.146)], 72, 2, WOOD, 0.007, 3, cloud=0.3, dirt=0.3).scale(1.10, 0.80, 1))
    for z, r in ((0.040, 0.482), (0.110, 0.442)):
        parts.append(ring(r, 0.0065, 96, 8, 1, GOLD).scale(1.10, 0.80, 1).move(0, 0, z))
    for k in range(16):
        a = (k + 0.5) * TAU / 16
        parts.append(bead(0.011, 1, GOLD, 1).move(0.444 * 1.10 * math.cos(a), 0.444 * 0.80 * math.sin(a), 0.075))
    # The case, a drum on its side, with three brass bands.
    case = []
    case.append(turned([(0, -0.02), (0.595, -0.02), (0.595, 0.40), (0.560, 0.43), (0, 0.44)], 96, 2, WOOD * 1.25, 0.012, 3, cloud=0.35, dirt=0.3))
    for y, w in ((0.010, 0.016), (0.195, 0.009), (0.385, 0.014)):
        case.append(turned([(0.590, y - w), (0.606, y - w), (0.610, y), (0.606, y + w), (0.590, y + w), (0.590, y - w)], 96, 0, BRASS, 0.004, 2))
    # The dial: blue enamel between two rims, twelve seats for jewels, marks for the halves.
    dial = [turned([(0.482, 0.0), (0.606, 0.0), (0.606, 0.016), (0.482, 0.016), (0.482, 0.0)], 120, 3, NIGHT, 0.003, 1, cloud=0.12, dirt=0.2)]
    for r, t in ((0.488, 0.010), (0.603, 0.012)):
        dial.append(ring(r, t, 120, 10, 1, GOLD).move(0, 0, 0.014))
    for k in range(12):
        a = k * TAU / 12
        dial.append(turned([(0.027, 0.0), (0.040, 0.0), (0.040, 0.010), (0.033, 0.018), (0.027, 0.012), (0.027, 0.0)], 24, 1, GOLD, 0.002, 1).move(0.5455 * math.cos(a), 0.5455 * math.sin(a), 0.014))
        for j in range(1, 5):
            b = a + j * TAU / 60
            dial.append(cut([np.array([(-0.0026, -0.015), (0.0026, -0.015), (0.0026, 0.015), (-0.0026, 0.015)])], 0.005, 0.001, 1, 1, GOLD).turn(-math.pi / 2).move(0.5455, 0, 0.0175).turn(b))
    # Rays behind the wheel, cut by hand, that play with the light.
    rays = lambda r, z, w, u: (r, z + 0.0035 * np.cos(w * 48) * smooth(0.02, 0.12, r))
    plate = aged(lathe([(max(0.0004, 0.486 * k / 16), 0.004) for k in range(17)] + [(0.486, -0.004), (0.0004, -0.004)], 288, 1, wave=rays, glow=0), COPPER * 0.80, 0, 0, 0.05)
    p = plate.points
    plate.color = plate.color * (0.62 + 0.38 * np.cos(np.arctan2(p[:, 1], p[:, 0]) * 48))[:, None]
    dial.append(laid(plate, np.hypot(p[:, 0], p[:, 1]) / TILE, np.abs(np.arctan2(p[:, 1], p[:, 0])) * 0.8))
    case += [c.scale(1, 1, -1).move(0, 0, -0.018) for c in dial]
    for c in case[-len(dial):]:
        outward(c)
    # Everything so far looks up; now it looks at us.
    front = join(case).turn(math.pi / 2, "x").scale(1, -1, 1)
    outward(front)
    parts.append(front.move(0, -0.03, mid))
    # Scrolled feet left and right.
    for s in (-1, 1):
        for y in (0.04, 0.30):
            path = [(0.44, y, 0.400), (0.545, y, 0.330), (0.590, y, 0.235), (0.520, y, 0.165), (0.420, y, 0.150)]
            path = [(s * a, b, c) for a, b, c in path]
            parts.append(rod(path, 0.021, 28, 10, 0, BRASS))
            parts.append(volute(0.045, 1.5, 0.013).scale(s, 1, 1).turn(s * 1.2, "y").move(s * 0.560, y, 0.340))
        parts.append(turned([(0, 0), (0.016, 0), (0.016, 0.27), (0, 0.27)], 14, 1, GOLD, 0.004, 2).turn(-math.pi / 2, "x").move(s * 0.585, 0.035, 0.235))
    # Two rails around it hold the balls that wait for their turn.
    for y in (-0.043, 0.043):
        parts.append(ring(0.672, 0.0075, 120, 8, 1, GOLD).turn(math.pi / 2, "x").move(0, QUEUE[1] + y, mid))
    for k in range(9):
        a = (k + 0.5) * TAU / 9
        parts.append(rod([(0.60, QUEUE[1] - 0.043, 0), (0.672, QUEUE[1] - 0.043, 0)], 0.006, 2, 8, 1, GOLD, False).turn(a, "y").move(0, 0, mid))
    # On top a riveted dome with a collar, where the horn stands.
    dome = turned([(0, 0), (0.235, 0), (0.235, 0.022), (0.205, 0.034), (0.196, 0.075), (0.160, 0.115), (0.118, 0.134), (0.118, 0.152), (0.098, 0.160), (0.098, 0.186), (0.060, 0.186), (0.056, 0.120), (0, 0.120)], 56, 4, COPPER, 0.007, 3)
    parts.append(dome.move(0, 0.17, mid + 0.575))
    parts.append(ring(0.119, 0.008, 48, 8, 1, GOLD).move(0, 0.17, mid + 0.575 + 0.143))
    parts.append(ring(0.232, 0.009, 64, 8, 1, GOLD).move(0, 0.17, mid + 0.575 + 0.018))
    for k in range(18):
        a = k * TAU / 18
        parts.append(bead(0.0085, 1, GOLD, 1).move(0.214 * math.cos(a), 0.17 + 0.214 * math.sin(a), mid + 0.575 + 0.034))
    # Arbors for the wheels left and right, each on an arm of the case.
    for x, z, r in SPOTS:
        y = -0.075
        parts.append(turned([(0, 0), (0.030, 0), (0.030, 0.02), (0.018, 0.03), (0.018, 0.165), (0, 0.165)], 20, 1, GOLD, 0.004, 2).turn(math.pi / 2, "x").move(x, y + 0.10, z))
        d = np.array([x, z - mid])
        l = np.linalg.norm(d)
        arm = [(x, y + 0.075, z), (x * 0.86, y + 0.075, mid + (z - mid) * 0.86), (d[0] / l * 0.55, y + 0.075, mid + d[1] / l * 0.55)]
        parts.append(rod(arm, 0.021, 14, 10, 0, BRASS))
    made("Clockwork Case", parts, metals("brass", "bright", "wood", "enamel", "copper"))
    return {"title": "Clockwork Case"}


def _spots():
    """Where the wheels beside the great one sit, so that their teeth meet."""
    out = []
    for teeth, a in ((24, math.radians(146)), (16, math.radians(28))):
        d = MODULE * (40 + teeth) / 2
        out.append((d * math.cos(a), 0.62 + d * math.sin(a), teeth))
    x, z, _ = out[1]
    a, d = math.radians(-52), MODULE * (16 + 24) / 2
    out.append((x + d * math.cos(a), z + d * math.sin(a), 24))
    return out


SPOTS = _spots()


def cthorn():
    """The mouth: a brass flower with eight petals, enamelled inside."""
    n, m = 34, 96
    u = np.linspace(0, 1, n)
    r = 0.082 + 0.022 * u + 0.262 * u ** 3.2 + 0.010 * np.exp(-((u - 0.16) / 0.05) ** 2)
    z = 0.375 * u - 0.045 * u ** 9

    def petals(rr, zz, w, v):
        return rr * (1 + 0.060 * np.cos(w * 8) * v ** 3), zz + 0.016 * np.cos(w * 8) * v ** 5
    # One closed shape: up on the outside, down on the inside.
    line = np.concatenate([np.stack([r, z], 1), np.stack([r - 0.008, z + 0.001], 1)[::-1]])
    line = np.concatenate([line, line[:1]])
    way = np.concatenate([u, u[::-1], u[:1]])
    c = lathe(line, m, 0, wave=lambda rr, zz, w, v: petals(rr, zz, w, np.repeat(way[:, None], m, 1)), glow=0)
    aged(c, BRASS * 1.02, 0.6, 0.25)
    row = np.repeat(np.arange(len(line)), m)
    inside, v = (row >= n) & (row < 2 * n), np.repeat(way, m)
    c.color = np.where(inside[:, None], mix(W(0x0a0203), W(0x9c1218), smooth(0.25, 1.0, v)[:, None] ** 1.6), c.color)
    c.glow, c.along = np.where(inside, 0.05 + 0.95 * (1 - smooth(0.05, 0.80, v)) ** 1.5, 0), v
    c.material = [1 if n <= f[0] // m < 2 * n - 1 else 0 for f in c.faces]
    parts = [c]
    a = np.arange(m) / m * TAU
    rr, zz = petals(np.full(m, r[-1] - 0.0035), np.full(m, z[-1]), a, np.ones(m))
    rim = np.stack([rr * np.cos(a), rr * np.sin(a), zz], 1)
    # Gold veins run up every petal.
    for k in range(16):
        w, v = k * TAU / 16, np.linspace(0.36 if k % 2 == 0 else 0.55, 0.985, 26)
        q, y = petals(np.interp(v, u, r) - 0.0085, np.interp(v, u, z) + 0.001, w, v)
        parts.append(aged(tube(np.stack([q * math.cos(w), q * math.sin(w), y], 1), np.linspace(0.0012, 0.0042 if k % 2 == 0 else 0.0026, 26), 6, material=2, glow=0), GOLD, 0))
    # The rim is rolled over a wire.
    side = np.arange(8) / 8 * TAU
    out = np.stack([np.cos(a), np.sin(a), 0 * a], 1)
    p = rim[:, None] + 0.0105 * (out[:, None] * np.cos(side)[None, :, None] + np.array([0, 0, 1.0]) * np.sin(side)[None, :, None])
    parts.append(aged(Clay(p.reshape(-1, 3), grid(m, 8, True, True), 2, glow=0, along=1), GOLD))
    parts.append(turned([(0.078, -0.012), (0.104, -0.012), (0.110, 0.002), (0.104, 0.018), (0.090, 0.030), (0.078, 0.030), (0.078, -0.012)], 48, 2, GOLD, 0.004, 2))
    parts.append(turned([(0.082, 0.062), (0.102, 0.064), (0.106, 0.073), (0.102, 0.082), (0.084, 0.084), (0.082, 0.062)], 48, 2, GOLD, 0.003, 2))
    made("Horn", parts, [paint("Brass", metal=1, rough=0.20, closed=True), paint("Throat", rough=0.30, coat=0.8, glow=0xffffff, strength=0.0, played=1, closed=True), paint("Polished brass", metal=1, rough=0.10, closed=True)], 60, False)
    return {"title": "Horn"}


def ctfunnel():
    """A copper funnel on a bent pipe. Balls circle in it before they fall into the clockwork. Its rim is the origin."""
    v = np.linspace(0, 1, 16)
    r, z = 0.072 + 0.133 * v ** 1.7, -0.160 * (1 - v) ** 1.25
    line = np.concatenate([np.stack([r + 0.007, z - 0.004], 1), np.stack([r, z], 1)[::-1]])
    line = np.concatenate([line, line[:1]])
    c = aged(lathe(line, 56, 0, glow=0), COPPER, 0.5, 0.2, 0.12)
    row = np.repeat(np.arange(len(line)), 56)
    c.glow = np.where((row >= 16) & (row < 32), 0.25 + 0.75 * (1 - np.repeat(np.concatenate([v, v[::-1], v[:1]]), 56)), 0)
    parts = [c, ring(0.209, 0.0095, 56, 8, 1, GOLD), ring(0.084, 0.0085, 32, 8, 1, GOLD).move(0, 0, -0.160)]
    # Fine grooves lead the balls round.
    for q in (0.86, 0.70, 0.54):
        parts.append(ring(0.072 + 0.133 * q ** 1.7, 0.0024, 48, 6, 1, GOLD).move(0, 0, -0.160 * (1 - q) ** 1.25 + 0.001))
    bend = [np.array(p) for p in [(0, 0, -0.155), (0, 0.0, -0.23), (-0.02, 0.05, -0.31), (-0.08, 0.13, -0.355), (-0.17, 0.20, -0.37)]]
    parts.append(rod(bend, 0.072, 26, 20, 2, COPPER))
    for t in (0.42, 0.80):
        p = spline(bend, 41)
        k = int(t * 40)
        parts.append(stand(turned([(0, -0.014), (0.079, -0.014), (0.084, 0), (0.079, 0.014), (0, 0.014)], 24, 1, GOLD, 0.003, 1), p[k + 1] - p[k - 1], p[k]))
    made("Funnel", parts, [paint("Copper bowl", closed=True, metal=1, rough=0.22, glow=0xffffff, played=1)] + metals("bright", "copper"), None, False)
    return {"title": "Funnel"}


def ctspring():
    turns = 4.5
    a = np.linspace(0, turns * TAU, 150)
    z = np.interp(a, [0, TAU * 0.5, a[-1] - TAU * 0.5, a[-1]], [0.006, 0.012, 0.988, 0.994])
    path = np.stack([0.088 * np.cos(a), 0.088 * np.sin(a), z], 1)
    # Squeezed later, so the wire is drawn flat here.
    c = aged(tube(path, 0.0098, 8, material=0, glow=0), STEEL * np.array([0.92, 0.80, 0.62]), 0.4)
    made("Spring", c, metals("bright"), None, False)
    return {"title": "Spring"}


def ctjewel():
    """A stone that lights up."""
    made("Jewel", ball(1.0, 3, 0, color=W(0xffffff), glow=1).scale(1, 0.62, 1), [paint("Stone", closed=True, rough=0.05, coat=1, skin=0xffffff, thin=0.9, glow=0xffffff, strength=0.0, played=1)], None, False)
    return {"title": "Jewel"}


# What else is hit.

def ctcymbal():
    """Hammered and turned bronze with a cup in the middle."""
    r = np.linspace(0.0005, 1, 60)
    cup, bow = 0.080 * np.clip(1 - (r / 0.215) ** 2.4, 0, 1) ** 0.75, 0.080 * (1 - r ** 2.1)
    z = cup + bow
    prof = np.concatenate([np.stack([r, z], 1), [(1.004, -0.004), (0.996, -0.012)], np.stack([r[::-3], z[::-3] - 0.016], 1)])
    dent = lambda rr, zz, w, u: (rr, zz + 0.0016 * noise(np.stack([rr * np.cos(w) * 5, rr * np.sin(w) * 5, rr * 0], -1), 4) * smooth(0.25, 0.4, rr))
    c = aged(lathe(prof, 96, 0, wave=dent, glow=0), np.array([0.95, 0.66, 0.26]), 0.4, 0.2, 0.10)
    p = np.linalg.norm(c.points[:, :2], axis=1)
    c.color = c.color * (1 - 0.35 * np.exp(-((p - 0.275) / 0.03) ** 2))[:, None]
    c.glow = 0.30 + 0.70 * smooth(0.55, 1.0, p)
    # Lines from the lathe all around it draw the light out into two wings.
    q = c.points
    laid(c, (np.arctan2(q[:, 1], q[:, 0]) / TAU % 1) * 6, p / 0.20, 6)
    wing = np.abs(np.cos(np.arctan2(q[:, 1], q[:, 0]) - 0.95)) ** 5
    c.color = c.color * mix(1, 0.58 + 0.80 * wing, smooth(0.22, 0.34, p))[:, None]
    made("Cymbal", c, [brushed(paint("Bronze", closed=True, metal=1, rough=0.23, glow=0xffffff, played=1), "bronze", 0.24, 0.05, 0.085)], 30)
    return {"title": "Cymbal"}


CYMBALS = [((0.0, 0.0, 1.02), 0.40), ((0.16, 0.24, 1.60), 0.29)]


def ctarms():
    """The stand of the two cymbals: a column, and an arm that swings out behind it."""
    (x0, y0, z0), _ = CYMBALS[0]
    (x1, y1, z1), _ = CYMBALS[1]
    parts = foot(z0 - 0.045, 0.24, 0.022)
    joint = 0.60
    parts.append(turned([(0, -0.030), (0.026, -0.030), (0.032, -0.018), (0.032, 0.018), (0.026, 0.030), (0, 0.030)], 24, 0, BRASS, 0.005, 2).move(0, 0, joint))
    parts.append(knob(0.017).turn(-math.pi / 2, "y").move(-0.030, 0, joint))
    way = [(0, 0, joint), (0.06, 0.09, joint + 0.02), (0.20, 0.27, joint + 0.22), (0.235, 0.33, joint + 0.52), (0.185, 0.27, z1 - 0.22), (x1, y1, z1 - 0.03)]
    parts.append(rod(way, 0.0135, 54, 10, 0, BRASS))
    parts.append(volute(0.055, 1.5, 0.0095).turn(0.5, "y").turn(math.radians(52)).move(0.115, 0.155, joint + 0.10))
    for x, y, z in ((x0, y0, z0), (x1, y1, z1)):
        parts.append(turned([(0, -0.055), (0.018, -0.055), (0.026, -0.040), (0.026, -0.030), (0.010, -0.022), (0, -0.022)], 20, 1, GOLD, 0.003, 2).move(x, y, z))
        parts.append(turned([(0, -0.03), (0.006, -0.03), (0.006, 0.085), (0, 0.085)], 10, 1, STEEL, 0.001, 1).move(x, y, z))
    made("Cymbal Stand", parts, metals("brass", "bright"))
    return {"title": "Cymbal Stand"}


def ctcap():
    """The nut on top of a cymbal, with felt under it."""
    parts = [turned([(0, 0), (0.034, 0), (0.036, 0.008), (0.032, 0.018), (0, 0.018)], 24, 1, W(0x7a1820), 0.004, 2, cloud=0.2),
             turned([(0, 0.018), (0.014, 0.018), (0.018, 0.026), (0.011, 0.040), (0.008, 0.052), (0, 0.054)], 18, 0, GOLD, 0.003, 2)]
    for s in (-1, 1):
        parts.append(rod([(s * 0.008, 0, 0.034), (s * 0.026, 0, 0.044), (s * 0.034, 0, 0.060), (s * 0.026, 0, 0.066)], 0.0055, 10, 8, 0, GOLD))
    made("Wing Nut", parts, [paint("Polished brass", closed=True, metal=1, rough=0.12), paint("Felt", closed=True, rough=0.95)])
    return {"title": "Wing Nut"}


def ctbar():
    """A golden bar with an arch below, broken edges and two pins. It lies along y."""
    w, l, t = 0.145, 0.33, 0.052
    parts = []
    n = 40
    y = np.linspace(-1, 1, n)
    crown = lambda x: 0.016 * (1 - (x / w) ** 2)
    q = rounded([(-w, 0, 0.013), (w, 0, 0.013), (w, t, 0.013)] + [(x, t + crown(x), 0) for x in np.linspace(w * 0.84, -w * 0.84, 11)] + [(-w, t, 0.013)], 0, 4, True)
    m = len(q)
    rows = []
    for v in y:
        e = abs(v)
        in_ = 0.013 * (1 - math.sqrt(max(0.0, 1 - max(0.0, (e - 0.965) / 0.035) ** 2)))
        arch = 0.026 * (1 - min(1.0, e / 0.62) ** 2.2)
        x = np.sign(q[:, 0]) * (np.abs(q[:, 0]) - in_)
        z = np.where(q[:, 1] < t * 0.5, q[:, 1] + arch + in_, q[:, 1] - in_)
        rows.append(np.stack([x, np.full(m, v * l), z], 1))
    p = np.concatenate(rows + [rows[0].mean(0, keepdims=True), rows[-1].mean(0, keepdims=True)])
    faces = grid(n, m, wrap_v=True)
    faces += [(n * m, (j + 1) % m, j) for j in range(m)] + [(n * m + 1, (n - 1) * m + j, (n - 1) * m + (j + 1) % m) for j in range(m)]
    body = aged(Clay(p, faces, 0, along=0, glow=0), np.array([0.96, 0.64, 0.22]), 0.3, 0.2, 0.05)
    # Light spreads from the middle, where the ball lands, to both ends.
    d = np.sqrt((body.points[:, 0] * 1.0) ** 2 + (body.points[:, 1]) ** 2) / l
    body.along, body.glow = np.clip(d, 0, 1), 0.14 + 0.86 * np.exp(-(d / 0.42) ** 2)
    parts.append(body)
    # Cut lines and a star in the middle, filled with enamel.
    for s in (-1, 1):
        x = np.linspace(-w * 0.84, w * 0.84, 13)
        for o, thick in ((0.150, 0.0040), (0.164, 0.0022)):
            line = np.stack([x, 0 * x + s * o, t + crown(x)], 1)
            parts.append(aged(tube(line, thick, 8, material=1, flat=0.35, glow=0), NIGHT, 0))
        parts.append(screw(0.021, 2, STEEL, 0.7 * s).move(0, s * 0.245, t + 0.014))
        parts.append(ring(0.026, 0.0045, 28, 8, 2, GOLD).move(0, s * 0.245, t + 0.015))
    made("Golden Bar", parts, [paint("Gold", closed=True, metal=1, rough=0.17, glow=0xffffff, played=1), paint("Enamel", closed=True, rough=0.2, coat=1), paint("Polished brass", closed=True, metal=1, rough=0.11)])
    return {"title": "Golden Bar"}


BARS, LEAN, HINGE = [(-22.5, 1.0), (0.0, 0.94), (22.5, 0.88)], math.radians(24), 0.292


def ctrack():
    """The curved rack of the bars. Its middle is the middle of the stage."""
    parts = []
    reach = math.radians(37)
    inner, outer = (1.04, 0.395), (1.50, 0.190)
    for r, z in (inner, outer):
        a = np.linspace(-reach, reach, 60) - math.pi / 2
        parts.append(aged(tube(np.stack([r * np.cos(a), r * np.sin(a), 0 * a + z], 1), 0.0155, 12, material=0, glow=0), BRASS))
        for s in (-1, 1):
            b = s * reach - math.pi / 2
            parts.append(bead(0.030, 1, GOLD).move(r * math.cos(b), r * math.sin(b), z))
    for s in (-1, 0, 1):
        b = s * reach * 0.985 - math.pi / 2
        if s:
            parts.append(rod([(inner[0] * math.cos(b), inner[0] * math.sin(b), inner[1]), (1.27 * math.cos(b), 1.27 * math.sin(b), 0.330), (outer[0] * math.cos(b), outer[0] * math.sin(b), outer[1])], 0.013, 14, 10, 0, BRASS))
        for r, z in (inner, outer):
            if s == 0:
                continue
            leg = turned([(0, 0), (0.034, 0), (0.034, 0.010), (0.016, 0.026), (0.013, 0.045), (0.020, z * 0.5), (0.012, z * 0.5 + 0.05), (0.012, z - 0.02), (0, z - 0.02)], 20, 0, BRASS, 0.004, 2)
            parts.append(leg.move(r * math.cos(b), r * math.sin(b), 0))
    # Cups of copper under each bar make it sing.
    for deg, size in BARS:
        b = math.radians(deg) - math.pi / 2
        for r, top, wide in ((1.36, 0.235, 0.088), (1.18, 0.300, 0.080)):
            tall = 0.150 * size + 0.02
            v = np.linspace(0, 1, 7)
            cup = [(0, top - tall)] + [(wide * math.sin(x * math.pi / 2), top - tall + wide * 0.75 * (1 - math.cos(x * math.pi / 2))) for x in v[1:]] + [(wide, top - 0.006), (wide + 0.006, top - 0.004), (wide + 0.006, top + 0.004), (wide - 0.006, top + 0.004), (wide - 0.006, top - tall + wide * 0.75), (0, top - tall + 0.012)]
            c = turned(cup, 36, 2, COPPER, 0.002, 1)
            deep = smooth(top, top - tall, c.points[:, 2]) * (np.linalg.norm(c.points[:, :2], axis=1) < wide - 0.004)
            c.glow = deep
            parts.append(c.move(r * math.cos(b), r * math.sin(b), 0))
        # In front it lies on felt. Behind it turns on a pin between two cheeks.
        r, z = 1.27 + 0.245 * math.cos(LEAN) * size, 0.352 - 0.245 * math.sin(LEAN) * size
        parts.append(turned([(0, -0.05), (0.012, -0.05), (0.012, -0.030), (0.026, -0.028), (0.026, -0.014), (0, -0.014)], 16, 3, W(0x6a1820), 0.003, 1).move(r * math.cos(b), r * math.sin(b), z))
        r, z = 1.27 - HINGE * math.cos(LEAN) * size, 0.352 + HINGE * math.sin(LEAN) * size + 0.030
        pin = [rod([(0, -0.185, 0), (0, 0.185, 0)], 0.0125, 2, 14, 1, STEEL, False)]
        for s in (-1, 1):
            cheek = rounded([(-0.030, -0.095, 0.006), (0.030, -0.095, 0.006), (0.030, 0.012, 0.028), (-0.030, 0.012, 0.028)], 0, 7, True)
            pin.append(cut([cheek], 0.016, 0.003, 2, 1, GOLD).turn(math.pi / 2, "x").move(0, s * 0.166, 0))
            pin.append(turned([(0, 0), (0.021, 0), (0.021, 0.010), (0.012, 0.018), (0, 0.018)], 20, 1, GOLD, 0.003, 2).turn(-s * math.pi / 2, "x").move(0, s * 0.176, 0))
        parts.append(join(pin).turn(b).move(r * math.cos(b), r * math.sin(b), z))
    made("Bar Rack", parts, metals("brass", "bright") + [paint("Copper cups", closed=True, metal=1, rough=0.25, glow=0xffffff, played=1), paint("Felt", closed=True, rough=0.95)])
    return {"title": "Bar Rack"}


def ctbell():
    """It hangs from the origin. A band of small windows runs around its waist."""
    out = [(0.0, -0.040), (0.045, -0.042), (0.085, -0.060), (0.108, -0.095), (0.118, -0.150), (0.131, -0.215), (0.155, -0.275), (0.196, -0.325), (0.246, -0.362), (0.262, -0.378), (0.256, -0.392), (0.238, -0.394)]
    line = spline(out, 60)
    ins = spline([(0.238, -0.394), (0.180, -0.335), (0.138, -0.275), (0.114, -0.210), (0.098, -0.120), (0.070, -0.072), (0.0, -0.060)], 24)[1:]
    c = lathe(np.concatenate([line, ins]), 72, 0, glow=0)
    aged(c, np.array([0.90, 0.66, 0.34]), 0.5, 0.2, 0.08)
    z = c.points[:, 2]
    a = np.arctan2(c.points[:, 1], c.points[:, 0])
    parts = [c]
    for zz, r, t in ((-0.105, 0.1125, 0.005), (-0.300, 0.176, 0.006), (-0.316, 0.190, 0.004), (-0.352, 0.236, 0.007)):
        parts.append(ring(r, t, 72, 8, 1, GOLD).move(0, 0, zz))
    # Windows: drops of light set into the waist.
    for k in range(12):
        w = k * TAU / 12
        for zz, s in ((-0.225, 1.0), (-0.165, 0.6)):
            r = np.interp(-zz, -line[:, 1], line[:, 0])
            d = ball(1.0, 2, 2, color=W(0xfff0d0), glow=1).scale(0.0045, 0.0125 * s, 0.024 * s).move(r + 0.0012, 0, zz)
            parts.append(d.turn(w + (0.5 * TAU / 12 if s < 1 else 0)))
    crown = [rod([(0.0, -0.036, -0.055), (0, -0.036, -0.012), (0, -0.018, 0.012), (0, 0.018, 0.012), (0, 0.036, -0.012), (0, 0.036, -0.055)], 0.011, 24, 10, 1, GOLD)]
    crown.append(crown[0].copy().turn(math.pi / 2).scale(1, 1, 0.8))
    parts += crown
    parts.append(rod([(0, 0, -0.06), (0, 0, -0.36)], 0.007, 4, 8, 1, STEEL, False))
    parts.append(bead(0.036, 1, GOLD).scale(1, 1, 1.25).move(0, 0, -0.375))
    made("Bell", parts, [paint("Bell bronze", closed=True, metal=1, rough=0.16), paint("Polished brass", closed=True, metal=1, rough=0.11), paint("Windows", closed=True, rough=0.2, coat=1, skin=0xffe0a0, thin=0.7, glow=0xffffff, strength=0.10, played=0.9)], None, False)
    return {"title": "Bell"}


def ctcrook():
    """A shepherd's crook that holds the bell at height 1.62, a little in front of its column."""
    parts = foot(0.62, 0.22, 0.021)
    path = [(0, 0, 0.60), (0, 0, 1.05), (0.015, 0, 1.48), (-0.02, 0, 1.80), (-0.16, 0, 1.965), (-0.33, 0, 1.900), (-0.375, 0, 1.760), (-0.315, 0, 1.680)]
    parts.append(rod(path, 0.0175, 70, 12, 0, BRASS))
    v = volute(0.080, 1.6, 0.012).scale(-1, 1, 1).turn(0.2, "y").move(-0.012, 0, 1.36)
    parts.append(v)
    v = volute(0.060, 1.5, 0.010).turn(-0.3, "y").move(0.010, 0, 1.18)
    parts.append(v)
    for z, r in ((1.02, 0.026), (1.52, 0.024)):
        parts.append(turned([(0, -0.02), (r * 0.8, -0.02), (r, -0.008), (r, 0.008), (r * 0.8, 0.02), (0, 0.02)], 20, 1, GOLD, 0.003, 2).move(0.004 if z < 1.3 else 0.010, 0, z))
    parts.append(ring(0.022, 0.006, 24, 8, 1, GOLD).turn(math.pi / 2, "x").move(-0.315, 0, 1.655))
    made("Bell Crook", parts, metals("brass", "bright"))
    return {"title": "Bell Crook"}


def ctgong():
    """Hammered bronze, turned bright in the middle. Rays and rings lie hidden in it. It looks towards us and hangs from its middle."""
    nr, na = 74, 144
    u = np.concatenate([np.linspace(0.0008, 0.24, 14), np.linspace(0.26, 0.96, 50), [0.975, 0.99, 1.0, 1.004, 1.0, 0.985, 0.97, 0.955, 0.94, 0.93]])
    boss = lambda r: 0.075 * (1 - smooth(0.10, 0.235, r))
    height = np.where(np.arange(nr) < 66, boss(u) + 0.030 * (1 - u ** 2), 0)
    height[64:] = [0.004, -0.004, -0.014, -0.040, -0.085, -0.100, -0.100, -0.090, -0.070, -0.050]
    rng = np.random.default_rng(5)
    a = np.arange(na) / na * TAU
    r, w = np.repeat(u[:, None], na, 1), np.repeat(a[None], nr, 0)
    x, y = r * np.cos(w), r * np.sin(w)
    # Hammer marks: every point belongs to the nearest blow.
    k = 700
    s, t = np.sqrt(rng.random(k)) * 0.95, rng.random(k) * TAU
    blows = np.stack([s * np.cos(t), s * np.sin(t)], 1)
    q = np.stack([x, y], -1).reshape(-1, 2)
    d = np.sqrt(((q[:, None] - blows[None]) ** 2).sum(-1)).min(1).reshape(nr, na)
    mark = 0.010 * smooth(0.0, 0.034, d) * smooth(0.27, 0.32, r) * (1 - smooth(0.90, 0.95, r)) * (np.arange(nr) < 64)[:, None]
    z = np.repeat(height[:, None], na, 1) + mark
    p = np.stack([x, y, z], -1).reshape(-1, 3)
    back = len(p)
    faces = [tuple(reversed(f)) for f in grid(nr, na, wrap_v=True)]
    c = Clay(p, faces, 0, along=np.clip(np.repeat(u, na), 0, 1), glow=0)
    aged(c, np.array([0.66, 0.38, 0.14]), 0.5, 0.25, 0.25)
    dark = (smooth(0.62, 0.72, r) * (1 - smooth(0.93, 0.96, r)) * 0.80 + np.exp(-((r - 0.25) / 0.022) ** 2) * 0.6).reshape(-1)
    dark = np.clip(dark + 0.10 * fbm(p * 5, 3, 2), 0, 0.9)
    c.color = mix(c.color, W(0x2a160c), dark[:, None])
    rings_ = sum(np.exp(-((r - q0) / 0.011) ** 2) for q0 in (0.30, 0.44, 0.60, 0.93))
    ray = np.exp(-((np.abs(np.mod(w * 16 / TAU, 1) - 0.5) * 2) / (0.030 / np.maximum(r, 0.2) + 0.02)) ** 2) * smooth(0.44, 0.47, r) * (1 - smooth(0.585, 0.60, r))
    small = np.exp(-((np.abs(np.mod(w * 32 / TAU + 0.5, 1) - 0.5) * 2) / 0.16) ** 2) * np.exp(-((r - 0.78) / 0.055) ** 2)
    c.glow = np.clip(0.20 + rings_ + ray + small + 0.8 * (1 - smooth(0.0, 0.22, r)), 0, 1).reshape(-1) * (np.repeat(np.arange(nr), na) < 66)
    ob = [c.turn(math.pi / 2, "x")]
    for s in (-1, 1):
        ob.append(turned([(0, 0), (0.030, 0), (0.030, 0.014), (0, 0.016)], 16, 1, GOLD, 0.004, 2).turn(math.pi / 2, "x").move(s * 0.42, -0.01, 0.83))
        # Its cords, up to where the ring holds them.
        ob.append(rod([(s * 0.42, -0.018, 0.83), (s * 0.484, 0, 1.20)], 0.0095, 2, 8, 2, CREAM * 0.7, False))
    made("Gong", ob, [paint("Hammered bronze", closed=False, metal=1, rough=0.30, glow=0xffffff, played=1), paint("Polished brass", closed=True, metal=1, rough=0.11), paint("Cord", closed=True, rough=0.8)], None, False)
    return {"title": "Gong"}


def ctmeridian():
    """The graduated ring in which the gong hangs, like the horizon of an orrery. Its middle is the origin."""
    R = 0.80
    q = rounded([(R - 0.030, -0.018), (R + 0.030, -0.018), (R + 0.030, 0.018), (R - 0.030, 0.018)], 0.006, 2, True)
    q = np.concatenate([q, q[:1]])
    parts = [aged(lathe(q, 160, 0, glow=0), BRASS)]
    parts.append(turned([(R - 0.018, 0.016), (R + 0.018, 0.016), (R + 0.018, 0.0205), (R - 0.018, 0.0205), (R - 0.018, 0.016)], 160, 2, NIGHT, 0.001, 1, dirt=0.1))
    for k in range(72):
        long = 0.030 if k % 6 == 0 else 0.015
        parts.append(cut([np.array([(-long / 2, -0.0024), (long / 2, -0.0024), (long / 2, 0.0024), (-long / 2, 0.0024)])], 0.004, 0.001, 1, 1, GOLD).move(R - 0.016 + long / 2, 0, 0.022).turn(k * TAU / 72))
        parts[-1].glow[:] = 1
    front = join(parts).turn(math.pi / 2, "x")
    parts = [front]
    # Pins for the cords of the gong, and a finial on top.
    for s in (-1, 1):
        parts.append(turned([(0, -0.028), (0.012, -0.028), (0.016, -0.016), (0.016, 0.016), (0.012, 0.028), (0, 0.028)], 14, 1, GOLD, 0.003, 1).turn(math.pi / 2, "x").move(s * 0.302, 0, 0.752))
    top = turned([(0, 0), (0.040, 0), (0.044, 0.012), (0.022, 0.026), (0.016, 0.040), (0.034, 0.060), (0.040, 0.084), (0.030, 0.106), (0.012, 0.122), (0.007, 0.150), (0.0, 0.170)], 24, 1, GOLD, 0.004, 2)
    parts.append(top.move(0, 0, R + 0.024))
    # Two arms carry it from below.
    for s in (-1, 1):
        parts.append(rod([(s * 0.10, 0, -2.10), (s * 0.12, 0, -1.55), (s * 0.34, 0, -1.10), (s * 0.60, 0, -0.80), (s * 0.66, 0, -0.52)], 0.022, 50, 12, 0, BRASS))
        v = volute(0.080, 1.6, 0.013).scale(s, 1, 1).turn(s * 0.9, "y").move(s * 0.36, 0, -1.07)
        parts.append(v)
    parts.append(turned([(0, -2.13), (0.24, -2.13), (0.24, -2.10), (0.17, -2.07), (0.15, -2.02), (0, -2.02)], 40, 0, BRASS, 0.007, 2))
    made("Meridian Ring", parts, metals("brass", "bright", "enamel"))
    return {"title": "Meridian Ring"}


STRINGS, LIFT = 7, 0.46


def string_at(k):
    """The ends of a string in the lyre."""
    x = (k - (STRINGS - 1) / 2) * 0.056
    return (x * 0.95, 0.365), (x * 1.10, 1.215)


def ctharp():
    """A lyre: two curved arms, a sound box of wood and a yoke with pins, on a column."""
    parts = []
    box = np.array([(-0.17, 0.03), (0.17, 0.03), (0.240, 0.12), (0.255, 0.23), (0.205, 0.325), (0.10, 0.360), (-0.10, 0.360), (-0.205, 0.325), (-0.255, 0.23), (-0.240, 0.12)])
    line = spline(box, 70, True)[:-1]
    parts.append(cut([line, circle(0.058, 32, (0, 0.200))], 0.13, 0.018, 3, 2, WOOD))
    parts.append(ring(0.060, 0.0085, 40, 8, 1, GOLD).move(0, 0.200, 0.066))
    parts.append(turned([(0, 0.030), (0.056, 0.030), (0.056, 0.036), (0, 0.036)], 32, 3, W(0x140805), 0.001, 1).move(0, 0.200, 0))
    trim = np.stack([line[:, 0] * 0.89, 0.195 + (line[:, 1] - 0.195) * 0.85], 1)
    n = len(trim)
    parts.append(aged(tube(np.concatenate([np.concatenate([trim, trim[:1]]), np.full((n + 1, 1), 0.066)], 1), 0.0048, 6, cap=False, material=1, glow=0), GOLD))
    for s in (-1, 1):
        path = [(s * 0.205, 0.30, 0), (s * 0.285, 0.46, 0), (s * 0.300, 0.66, 0), (s * 0.235, 0.90, 0), (s * 0.222, 1.06, 0), (s * 0.290, 1.27, 0), (s * 0.365, 1.355, 0), (s * 0.425, 1.305, 0), (s * 0.402, 1.240, 0), (s * 0.355, 1.262, 0)]
        u = np.linspace(0, 1, 90)
        parts.append(rod(path, 0.029 * (1 - 0.60 * u ** 1.6), 90, 12, 0, BRASS))
        parts.append(bead(0.017, 1, GOLD).move(s * 0.355, 1.262, 0))
        parts.append(ring(0.031, 0.007, 28, 8, 1, GOLD).turn(math.pi / 2, "x").move(s * 0.300, 0.62, 0))
        parts.append(ring(0.025, 0.006, 28, 8, 1, GOLD).turn(math.pi / 2, "x").move(s * 0.222, 1.02, 0))
    parts.append(rod([(-0.285, 1.225, 0), (0.285, 1.225, 0)], 0.020, 4, 14, 0, BRASS, False))
    parts.append(rod([(-0.20, 0.365, 0.048), (0.20, 0.365, 0.048)], 0.011, 4, 10, 1, GOLD, False))
    for k in range(STRINGS):
        a, b = string_at(k)
        parts.append(turned([(0, -0.036), (0.007, -0.036), (0.007, 0.030), (0.012, 0.034), (0.012, 0.052), (0, 0.054)], 12, 1, STEEL, 0.002, 1).move(b[0], 1.225, 0))
        parts.append(bead(0.0075, 1, GOLD, 1).move(a[0], 0.352, 0.058))
    parts.append(turned([(0, 0), (0.028, 0), (0.028, 0.012), (0.013, 0.026), (0.019, 0.060), (0.010, 0.085), (0, 0.090)], 20, 1, GOLD, 0.003, 2).turn(-math.pi / 2, "x").move(0, 1.238, 0))
    # It lay flat on the bench until here.
    c = join(parts).turn(math.pi / 2, "x").move(0, 0, LIFT)
    made("Lyre", [c] + foot(LIFT + 0.02, 0.23, 0.024), metals("brass", "bright", "wood", "lacquer"))
    return {"title": "Lyre"}


def ctstring():
    """One string a unit long. Its poses: at rest, and bent to either side."""
    u = np.linspace(0, 1, 26)

    def bent(x):
        c = tube(np.stack([0 * u, 0 * u, u], 1), 1.0, 6, glow=0.25 + 0.75 * np.sin(u * math.pi), color=np.array([0.95, 0.80, 0.50]))
        c.points[:, :2] *= 0.0055
        c.points[:, 0] += x * np.sin(np.clip(c.points[:, 2], 0, 1) * math.pi) * 0.10
        return c
    ob = made("String", bent(0), [paint("Gut", rough=0.30, metal=0.6, coat=0.4, glow=0xffffff, strength=0.0, played=1)], None, False)
    move(ob, [bent(x).points for x in (0, 1, -1)], 1)
    return {"title": "String", "poses": 3}


def pipe(tall, r, tone, material):
    """An organ pipe with a lip and a wide mouth on top."""
    foot_, lip = 0.16, 0.055
    prof = [(0, 0.0), (r * 0.30, 0.0), (r * 0.34, 0.012), (r * 0.92, foot_ - 0.02), (r * 1.10, foot_ - 0.012), (r * 1.10, foot_), (r * 1.0, foot_ + 0.006), (r * 1.0, tall - 0.115), (r * 1.10, tall - 0.110), (r * 1.10, tall - 0.095), (r * 1.0, tall - 0.090),
            (r * 1.02, tall - 0.050), (r * 1.16, tall - 0.020), (r * 1.42, tall - 0.004), (r * 1.44, tall + 0.004), (r * 1.36, tall + 0.004), (r * 1.06, tall - 0.026), (r * 0.90, tall - 0.060), (r * 0.88, tall - 0.30), (0, tall - 0.30)]
    c = turned(prof, 40, material, tone, 0.004, 2)
    p = c.points
    # The mouth faces us (-y): the wall is pushed in and leaves a dark slot.
    q = np.linalg.norm(p[:, :2], axis=1)
    c.glow = smooth(tall - 0.12, tall - 0.02, p[:, 2]) * (q < r * 1.0) * (p[:, 2] < tall + 0.01) * 1.0
    parts = [c]
    slot = np.array([(-r * 0.62, 0), (r * 0.62, 0), (r * 0.62, lip), (-r * 0.62, lip)])
    s = cut([rounded(slot, 0.006, 2, True)], 0.010, 0.002, 1, 2, W(0x0a0505), dirt=0)
    s.points[:, 2] += -(s.points[:, 0] ** 2) * 0.5 / r
    parts.append(s.turn(math.pi / 2, "x").move(0, -r * 0.985, foot_ + 0.014))
    top = np.array([(-r * 0.70, 0), (r * 0.70, 0), (r * 0.42, lip * 1.7), (0, lip * 2.3), (-r * 0.42, lip * 1.7)])
    l = cut([rounded(top, 0.006, 2, True)], 0.007, 0.002, 1, 1, GOLD)
    l.points[:, 2] += -(l.points[:, 0] ** 2) * 0.55 / r
    parts.append(l.turn(math.pi / 2, "x").move(0, -r * 1.0, foot_ + 0.014 + lip))
    return parts


def _pipe(name, tall, r, tone):
    def build():
        # Its mouth lights up from within, so all of its paint can.
        mats = [paint("Pipe", closed=True, metal=1, rough=0.17, glow=0xffffff, played=1)] + metals("bright") + [paint("Dark", closed=True, rough=0.9)]
        made(name, pipe(tall, r, tone, 0), mats)
        return {"title": name}
    return build


ctpipe1, ctpipe2, ctpipe3 = _pipe("Tall Pipe", 1.30, 0.072, GOLD * 0.92), _pipe("Pipe", 1.06, 0.062, COPPER), _pipe("Short Pipe", 0.84, 0.054, GOLD * 0.92)


def ctchest():
    """The wind chest under the pipes: lacquered wood, a grille and a gauge."""
    parts = []
    plan = rounded([(-0.40, -0.13), (0.40, -0.13), (0.40, 0.13), (-0.40, 0.13)], 0.03, 4, True)
    parts.append(cut([plan], 0.30, 0.012, 3, 2, WOOD * 1.2, cloud=0.35, dirt=0.3).move(0, 0, 0.21))
    big = rounded([(-0.425, -0.155), (0.425, -0.155), (0.425, 0.155), (-0.425, 0.155)], 0.036, 4, True)
    for z in (0.050, 0.372):
        parts.append(cut([big], 0.026, 0.008, 3, 0, BRASS).move(0, 0, z))
    for x in (-0.36, 0.36):
        for y in (-0.10, 0.10):
            parts.append(turned([(0, 0), (0.026, 0), (0.030, 0.014), (0.018, 0.036), (0, 0.040)], 18, 1, GOLD, 0.004, 2).move(x, y, 0))
    # A row of turned bars in front, with a glow behind.
    parts.append(cut([rounded([(-0.30, -0.075), (0.30, -0.075), (0.30, 0.075), (-0.30, 0.075)], 0.02, 3, True)], 0.012, 0.003, 1, 3, W(0xffe0b0) * 0.3).turn(math.pi / 2, "x").move(0, -0.130, 0.21))
    parts[-1].glow[:] = 1
    for k in range(13):
        x = (k - 6) * 0.046
        parts.append(turned([(0, -0.082), (0.007, -0.082), (0.005, -0.05), (0.0095, 0), (0.005, 0.05), (0.007, 0.082), (0, 0.082)], 10, 1, GOLD, 0.002, 2).move(x, -0.146, 0.21))
    frame = [rounded([(-0.325, -0.10), (0.325, -0.10), (0.325, 0.10), (-0.325, 0.10)], 0.026, 3, True), rounded([(-0.300, -0.076), (0.300, -0.076), (0.300, 0.076), (-0.300, 0.076)], 0.018, 3, True)]
    parts.append(cut(frame, 0.018, 0.005, 2, 0, BRASS).turn(math.pi / 2, "x").move(0, -0.140, 0.21))
    for x, r in zip((-0.29, -0.15, 0.0, 0.15, 0.29), (0.054, 0.062, 0.072, 0.062, 0.054)):
        parts.append(turned([(0, 0), (r * 1.05, 0), (r * 1.05, 0.010), (r * 0.62, 0.030), (r * 0.44, 0.034), (0, 0.034)], 28, 1, GOLD, 0.004, 2).move(x, 0, 0.383))
    made("Wind Chest", parts, metals("brass", "bright", "wood") + [paint("Grille light", closed=True, rough=0.6, glow=0xffb060, strength=0.25, played=0.8)])
    return {"title": "Wind Chest"}


# The stage.

DECK, WIDE, LAMPS, GUTTER = 0.32, 2.0, 40, 2.175


def ctstage():
    """A round platform with a dark side, brass bands and seats for forty lamps."""
    parts = []
    parts.append(turned([(1.30, 0.045), (WIDE + 0.030, 0.045), (WIDE + 0.030, 0.078), (WIDE - 0.010, 0.094), (WIDE - 0.045, 0.100), (WIDE - 0.045, 0.262), (WIDE - 0.005, 0.274), (WIDE + 0.030, 0.290), (WIDE + 0.030, DECK - 0.004), (WIDE + 0.020, DECK), (WIDE - 0.05, DECK - 0.001), (WIDE - 0.05, DECK - 0.03), (1.30, DECK - 0.03)], 200, 2, W(0x34100c), 0.007, 3, cloud=0.3, dirt=0.25))
    for z, r, t in ((0.0615, WIDE + 0.032, 0.0105), (0.304, WIDE + 0.032, 0.0115), (0.104, WIDE - 0.040, 0.006), (0.258, WIDE - 0.040, 0.006)):
        parts.append(ring(r, t, 200, 8, 1 if t < 0.007 else 0, GOLD if t < 0.007 else BRASS).move(0, 0, z))
    for k in range(LAMPS):
        a = k * TAU / LAMPS
        seat = turned([(0, 0), (0.050, 0), (0.050, 0.008), (0.040, 0.013), (0.036, 0.006), (0.024, 0.010), (0.022, 0.022), (0, 0.022)], 24, 1, GOLD, 0.003, 1)
        parts.append(seat.turn(math.pi / 2, "y").move(WIDE - 0.046, 0, 0.181).turn(a))
        b = a + math.pi / LAMPS
        parts.append(cut([rounded([(-0.040, 0), (0, -0.017), (0.040, 0), (0, 0.017)], 0.003, 1, True)], 0.010, 0.003, 1, 1, GOLD).turn(math.pi / 2, "y").move(WIDE - 0.043, 0, 0.181).turn(b))
    for k in range(20):
        a = (k + 0.5) * TAU / 20
        parts.append(turned([(0, 0), (0.040, 0), (0.052, 0.018), (0.044, 0.038), (0.030, 0.050), (0, 0.050)], 18, 0, BRASS, 0.006, 2).move(WIDE - 0.10, 0, 0).turn(a))
    made("Stage", parts, metals("brass", "bright", "lacquer"))
    return {"title": "Stage"}


def grain(along, across, seed):
    """Wood: long fibers, slow bands, a few dark pores."""
    p = np.stack([along * 1.3, across * 22, 0 * along + seed], -1)
    band = 0.5 + 0.5 * np.sin(across * 46 + 5.0 * noise(np.stack([along * 1.1, across * 3.5, 0 * along + seed * 3], -1), 2) + seed * 9)
    fine = noise(np.stack([along * 7, across * 150, 0 * along + seed], -1), 5)
    return np.clip(0.50 + 0.22 * noise(p, 1) + 0.24 * (band - 0.5) + 0.16 * fine, 0, 1)


def ctfloor():
    """The top of the stage: a rose of veneers under lacquer, with lines of brass."""
    n = 1024
    t = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(t * WIDE, t * WIDE)
    r, a = np.hypot(x, y), np.arctan2(y, x)
    out = np.zeros((n, n, 3))

    def lay(mask, along, across, dark, pale, seed):
        g = grain(along, across, seed)[..., None]
        c = mix(W(dark), W(pale), g ** 1.3)
        out[mask] = c[mask]
    # Thirty-six rays, by turns of two woods, with the fibers running outwards.
    for k in range(36):
        b = k * TAU / 36
        d = (a - b + math.pi) % TAU - math.pi
        m = (np.abs(d) <= TAU / 72 + 1e-6) & (r > 0.80)
        lay(m, r * np.cos(d), r * np.sin(d) + k, 0x2a0f07 if k % 3 else 0x3c1a0b, 0x6e3416 if k % 3 else 0x8a4a22, k * 1.7)
    # Dark ebony at the edge, for the scale.
    m = r > 1.60
    lay(m, a * 1.8, r, 0x0c0605, 0x24120c, 77)
    # A star of twelve points, each half in shade.
    b = (a + TAU / 24) % (TAU / 12) - TAU / 24
    lay(r <= 0.80, x, y, 0x1c0a06, 0x3a1a0e, 40)
    p0, p1 = np.array([0.76, 0]), np.array([0.44 * math.cos(TAU / 24), 0.44 * math.sin(TAU / 24)])
    e = p1 - p0
    edge = np.abs(p0[0] * e[1]) / np.abs(np.cos(b) * e[1] - np.abs(np.sin(b)) * e[0] + 1e-9)
    star = r < edge
    lay(star & (b >= 0), x * 0.9, y, 0x9a6a34, 0xd8a860, 41)
    lay(star & (b < 0), y * 0.9, x, 0x54240f, 0x8a4a22, 42)
    # Dirt and wear.
    q = np.stack([x, y, 0 * x], -1)
    out *= (0.86 + 0.20 * fbm(q * 1.4, 4, 7))[..., None]
    seam = np.ones((n, n))
    for q0 in (0.80, 1.60):
        seam *= 1 - 0.75 * np.exp(-((r - q0) / 0.006) ** 2)
    d = np.abs((a + TAU / 72) % (TAU / 36) - 0) * r
    d = np.minimum(d, np.abs((a + TAU / 72) % (TAU / 36) - TAU / 36) * r)
    seam *= np.where((r > 0.80) & (r < 1.60), 1 - 0.55 * np.exp(-(d / 0.0035) ** 2), 1)
    out *= seam[..., None] * 1.25
    wood = paint("Veneer", corners=False, rough=0.34, coat=0.6, alpha=0.80)
    b0 = wood.node_tree.nodes["Principled BSDF"]
    node = wood.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = picture("veneer", printed(out))
    wood.node_tree.links.new(node.outputs["Color"], b0.inputs["Base Color"])
    top = sheet(lambda u, v: (WIDE * 0.985 * u * np.cos(v * TAU), WIDE * 0.985 * u * np.sin(v * TAU), 0 * u), 12, 120, 0, wrap_v=True, glow=0)
    lines = []
    for q0, w in ((0.80, 0.0075), (1.60, 0.0080), (1.86, 0.010), (0.30, 0.005)):
        lines.append(turned([(q0 - w, 0), (q0 + w, 0), (q0 + w, 0.0016), (q0 - w, 0.0016), (q0 - w, 0)], 160, 1, GOLD, 0, 1, dirt=0))
    for k in range(12):
        b = (k + 0.5) * TAU / 12
        lines.append(cut([np.array([(0.80, -0.0035), (1.60, -0.0035), (1.60, 0.0035), (0.80, 0.0035)])], 0.0032, 0.0008, 1, 1, GOLD, dirt=0).turn(b))
    for k in range(120):
        long = 0.105 if k % 10 == 0 else 0.070 if k % 5 == 0 else 0.040
        w = 0.0036 if k % 10 == 0 else 0.0022
        lines.append(cut([np.array([(1.86 - long, -w), (1.86, -w), (1.86, w), (1.86 - long, w)])], 0.0032, 0.0008, 1, 1, GOLD, dirt=0).turn((k + 5) * TAU / 120))
    laid(top, top.points[:, 0] / WIDE * 0.5 + 0.5, top.points[:, 1] / WIDE * 0.5 + 0.5)
    made("Marquetry", [top] + lines, [wood, paint("Inlay", closed=True, metal=1, rough=0.26)], None, False)
    return {"title": "Marquetry"}


def ctgutter():
    """A channel around the foot of the stage. Balls drop in and roll home."""
    r, w = GUTTER, 0.108
    v = np.linspace(-1, 1, 15)
    inside = [(r + w * x, 0.022 + 0.064 * x * x) for x in v]
    parts = [turned([(r - w - 0.012, 0.030)] + [(r - w - 0.012, 0.088)] + inside + [(r + w + 0.012, 0.088), (r + w + 0.018, 0.030), (r + w - 0.02, 0.006), (r - w + 0.02, 0.006), (r - w - 0.012, 0.030)], 200, 1, COPPER, 0.004, 2, dirt=0.35, soot=SOOT)]
    parts.append(ring(r + w + 0.008, 0.0125, 200, 8, 0, BRASS).move(0, 0, 0.088))
    parts.append(ring(r - w - 0.006, 0.0085, 200, 8, 0, BRASS).move(0, 0, 0.088))
    parts.append(ring(r + w + 0.020, 0.0055, 200, 6, 0, GOLD).move(0, 0, 0.046))
    # Straps hold it, each with a screw.
    for k in range(LAMPS // 2):
        strap = turned([(0, 0), (0.030, 0), (0.030, 0.010), (0.020, 0.018), (0, 0.018)], 18, 0, GOLD, 0.003, 2).turn(math.pi / 2, "y").move(r + w + 0.010, 0, 0.044)
        parts.append(strap.turn((k + 0.5) * TAU / (LAMPS // 2)))
    made("Channel", parts, metals("brass", "copper"))
    return {"title": "Channel"}


def ctbulb():
    """A small lamp with a filament in a brass socket. It looks towards us."""
    v = np.linspace(0, 1, 16)
    glass = np.stack([0.0275 * np.sin(np.clip(v * 0.90 + 0.10, 0, 1) ** 0.8 * math.pi) ** 0.8 + 0.0003, 0.064 * (1 - v) + 0.004], 1)
    parts = [lathe(glass, 24, 1, color=W(0x6a5a48), glow=0.35, thin=1.0)]
    a = np.linspace(0, 1, 40)
    wire = np.stack([0.0085 * np.cos(a * TAU * 3), 0.0085 * np.sin(a * TAU * 3), 0.022 + 0.026 * a], 1)
    parts.append(tube(wire, 0.0017, 5, material=2, color=1, glow=1))
    parts.append(turned([(0, -0.012), (0.017, -0.012), (0.019, 0.0), (0.0155, 0.010), (0, 0.012)], 18, 0, GOLD, 0.002, 1))
    c = join(parts).turn(math.pi / 2, "x")
    made("Filament Lamp", c, [paint("Polished brass", closed=True, metal=1, rough=0.12), paint("Lamp glass", rough=0.06, glass=True, alpha=0.32, glow=0xffffff, strength=0.0, played=1),
                              paint("Filament", closed=True, rough=0.5, glow=0xff8a2a, strength=1.6, played=0.95)], None, False)
    return {"title": "Filament Lamp"}


# The hall around it.

def ctroom():
    """The floor of the hall: dark boards under wax, running away from us."""
    n, boards = 512, 8
    v, u = np.meshgrid((np.arange(n) + 0.5) / n, (np.arange(n) + 0.5) / n, indexing="ij")
    b = np.floor(v * boards)
    luck = np.random.default_rng(3).random((boards, 4))
    k = b.astype(int)
    shade, joint = 0.65 + 0.70 * luck[k, 0], luck[k, 1]
    # A board repeats after one picture, so its fibers have to as well.
    g = np.stack([0.5 + 0.20 * smear(n, 60, 0.9, 20 + j) + 0.14 * smear(n, 80, 3.5, 40 + j) for j in range(2)])
    g = np.where(luck[k, 2] < 0.5, g[0], g[1])
    out = mix(W(0x160a06), W(0x4c2614), np.clip(g, 0, 1)[..., None] ** 1.2) * shade[..., None]
    e = np.minimum(v * boards - b, 1 - (v * boards - b))
    d = np.abs((u - joint + 0.5) % 1 - 0.5)
    out *= ((1 - 0.9 * np.exp(-(e / 0.018) ** 2)) * (1 - 0.85 * np.exp(-(d / 0.0022) ** 2)))[..., None]
    wood = paint("Boards", corners=False, rough=0.55, coat=0.12)
    node = wood.node_tree.nodes.new("ShaderNodeTexImage")
    node.image = picture("boards", printed(out))
    wood.node_tree.links.new(node.outputs["Color"], wood.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    R = 12.0
    c = sheet(lambda u, v: (R * u * np.cos(v * TAU), R * u * np.sin(v * TAU), 0 * u), 16, 72, 0, wrap_v=True, glow=0)
    laid(c, c.points[:, 1] / 1.7, c.points[:, 0] / 1.7)
    made("Boards", c, [wood], None, False)
    return {"title": "Boards"}


def opening(w, sill, spring, n=22):
    """The outline of an arched window."""
    a = np.linspace(0, math.pi, n)
    return np.concatenate([[(w, sill)], np.stack([w * np.cos(a), spring + w * np.sin(a)], 1), [(-w, sill)]])


def window(w, sill, spring, across, up, seed=0.0):
    """Panes that give off light, with bars and a frame. It lies on the bench like sheet metal."""
    parts, top = [], spring + w

    def pane(u, v):
        y = sill + (top - sill) * u
        half = np.where(y < spring, w, np.sqrt(np.maximum(0, w * w - np.maximum(0, y - spring) ** 2)))
        return half * (2 * v - 1), y, 0 * u - 0.10

    def sky(u, v):
        # Brightest where the moon is, darker below, with clouds in front.
        x, y, _ = pane(u, v)
        cloud = fbm(np.stack([x * 0.9, y * 1.5, 0 * x + seed], -1), 4, 2)
        return np.clip((0.16 + 0.84 * smooth(sill - 0.3, top, y)) * (0.74 + 0.42 * cloud), 0.02, 1)
    parts.append(sheet(pane, 34, 18, 2, color=W(0x05070c), glow=sky))
    bar = 0.030 if w > 1 else 0.022
    for k in range(1, across):
        x = w * (2 * k / across - 1)
        parts.append(rod([(x, sill, 0), (x, spring + 0.5 * w * math.sqrt(max(0, 1 - (x / w * 2) ** 2)) if abs(x) < w / 2 else spring, 0)], bar, 2, 8, 1, W(0x1c100a), False))
    for k in range(1, up + 1):
        y = sill + (spring - sill) * k / up
        parts.append(rod([(-w, y, 0), (w, y, 0)], bar * (1.5 if k == up else 1), 2, 8, 1, W(0x1c100a), False))
    a = np.linspace(0, math.pi, 25)
    parts.append(rod(np.stack([w / 2 * np.cos(a), spring + w / 2 * np.sin(a), 0 * a], 1), bar, 25, 8, 1, W(0x1c100a), False))
    for q in (0.25, 0.5, 0.75):
        c, h = math.cos(q * math.pi), math.sin(q * math.pi)
        parts.append(rod([(w / 2 * c, spring + w / 2 * h, 0), (w * c, spring + w * h, 0)], bar, 2, 8, 1, W(0x1c100a), False))
    edge = np.concatenate([opening(w, sill, spring, 40), np.zeros((42, 1)) + 0.16], 1)
    parts.append(rod(edge, 0.070, 42, 10, 1, W(0x2c1a10), False))
    parts.append(rod(edge * [1.0, 1.0, 1.0] + [0, 0, 0.055], 0.022, 42, 8, 3, BRASS, False))
    parts.append(cut([rounded([(-w - 0.20, sill - 0.13), (w + 0.20, sill - 0.13), (w + 0.20, sill), (-w - 0.20, sill)], 0.02, 2, True)], 0.42, 0.02, 2, 1, W(0x2c1a10)).move(0, 0, 0.12))
    return parts


def cthall():
    """The end of an old hall far behind the stage: one tall window, two more on each side."""
    def bay(wide, tall, holes, lights):
        wall = [np.array([(-wide / 2, 0), (wide / 2, 0), (wide / 2, tall), (-wide / 2, tall)])] + [opening(w, a, b, 28) + [x, 0] for x, w, a, b in holes]
        parts = [cut(wall, 0.26, 0.015, 1, 0, W(0x4a3a34), dirt=0.2, shine=0.05, cloud=0.25)]
        for (x, w, a, b), (n, m) in zip(holes, lights):
            parts += [p.move(x, 0, 0) for p in window(w, a, b, n, m, x)]
        # Panelled below, and a rail above it.
        parts.append(cut([np.array([(-wide / 2, 0), (wide / 2, 0), (wide / 2, 0.16), (-wide / 2, 0.16)])], 0.10, 0.02, 2, 1, W(0x2c1a10)).move(0, 0, 0.16))
        return join(parts).turn(math.pi / 2, "x")
    middle, side = 4.2, 5.0
    parts = [bay(middle, 6.2, [(0, 1.36, 0.95, 3.05)], [(4, 3)])]
    for s in (-1, 1):
        w = bay(side, 6.2, [(-1.18, 0.66, 1.0, 3.0), (1.18, 0.66, 1.0, 3.0)], [(2, 3), (2, 3)])
        parts.append(w.move(s * side / 2, 0, 0).turn(-s * math.radians(34)).move(s * middle / 2, 0, 0))
        flutes = lambda r, z, a, u: (r * (1 - 0.055 * np.maximum(0, np.cos(a * 14)) * smooth(0.5, 0.7, z) * smooth(4.6, 4.4, z)), z)
        for x, y in ((s * middle / 2, -0.10), (s * (middle / 2 + side * math.cos(math.radians(34))), -0.10 - side * -math.sin(math.radians(-34)))):
            col = turned([(0, 0), (0.26, 0), (0.26, 0.20), (0.22, 0.26), (0.24, 0.34), (0.175, 0.42), (0.170, 4.60), (0.21, 4.66), (0.18, 4.72), (0.27, 4.98), (0.30, 5.0), (0.30, 5.12), (0, 5.12)], 56, 0, W(0x5a463c), 0.02, 2, flutes, cloud=0.2, dirt=0.4)
            parts.append(col.move(x, y, 0))
    made("Hall", parts, [paint("Plaster", closed=True, rough=0.85), paint("Dark oak", closed=True, rough=0.45, coat=0.3), paint("Night", rough=0.3, glow=0xffffff, strength=0.0, played=1), paint("Brass", closed=True, metal=1, rough=0.3)])
    return {"title": "Hall"}


def ctlamp():
    """An old light bulb on a long cord. Its middle is the origin."""
    v = np.linspace(0, 1, 26)
    glass = np.stack([0.105 * np.sin(np.clip(v, 0, 1) ** 0.72 * math.pi * 0.93 + 0.004) ** 0.85 + 0.022 * v ** 6, 0.30 * v - 0.12], 1)
    parts = [lathe(glass, 32, 1, color=W(0xfff0d8), glow=0.30, thin=1.0)]
    wire = []
    for k in range(6):
        a = k * TAU / 6
        wire += [(0.020 * math.cos(a), 0.020 * math.sin(a), 0.09), (0.040 * math.cos(a + 0.35), 0.040 * math.sin(a + 0.35), -0.055)]
    parts.append(tube(np.array(wire + [wire[0]]), 0.0032, 6, material=2, color=1, glow=1))
    parts.append(rod([(0, 0, -0.03), (0, 0, 0.16)], 0.007, 2, 8, 3, W(0x9098a0), False))
    parts.append(turned([(0, 0.150), (0.030, 0.150), (0.034, 0.165), (0.048, 0.172), (0.050, 0.185), (0.042, 0.195), (0.044, 0.255), (0.050, 0.262), (0.050, 0.275), (0.026, 0.310), (0.012, 0.330), (0, 0.330)], 28, 0, BRASS, 0.004, 2))
    parts.append(rod([(0, 0, 0.32), (0, 0, 5.0)], 0.010, 2, 8, 3, W(0x1a100c), False))
    made("Hanging Lamp", parts, metals("bright") + [paint("Lamp glass", rough=0.06, glass=True, alpha=0.5, glow=0xffffff, strength=0.0, played=1),
                                                     paint("Filament", closed=True, rough=0.5, glow=0xffa040, strength=0.7, played=0.88), paint("Cord", closed=True, rough=0.8)], None, False)
    return {"title": "Hanging Lamp"}


def ctdrape():
    """A velvet curtain across the back, and swags with a fringe above it."""
    wide, tall = 13.0, 6.4

    def cloth(u, v):
        x = (v - 0.5) * wide
        y = tall * (1 - u)
        # Folds are deep below and gathered above.
        fold = np.sin(x * TAU / 0.62 + 1.1 * np.sin(x * 1.9) + 0.35 * np.sin(x * 4.3 + 2)) + 0.35 * np.sin(x * TAU / 0.27 + 2.0 * np.sin(x * 1.3) + 1.5 * u)
        z = fold * (0.055 + 0.085 * u ** 0.7) + 0.05 * np.sin(x * 0.9 + 1)
        return x + 0.05 * np.cos(x * TAU / 0.62) * u, -0.017 * x * x - z, y

    def velvet(u, v):
        x = (v - 0.5) * wide
        fold = 0.5 + 0.5 * np.sin(x * TAU / 0.62 + 1.1 * np.sin(x * 1.9) + 0.35 * np.sin(x * 4.3 + 2))
        c = mix(W(0x2a0508), W(0x9a1a22), (0.10 + 0.90 * fold ** 1.5)[..., None])
        hem = (smooth(0.958, 0.960, u) * (1 - smooth(0.968, 0.970, u)))[..., None]
        c = mix(c, W(0x9a6420) * (0.35 + 0.65 * fold)[..., None], np.clip(hem, 0, 1))
        return c[..., 0], c[..., 1], c[..., 2]
    parts = [sheet(cloth, 26, 520, 0, color=velvet, glow=0)]
    for k in range(-3, 3):
        x0, x1 = k * 2.05, (k + 1) * 2.05

        def swag(u, v):
            x = x0 + (x1 - x0) * v
            hang = np.sin(np.clip(v, 0, 1) * math.pi) ** 0.8
            y = 4.95 - 0.10 * u - hang * (0.10 + 0.86 * u)
            ridge = np.sin(u * 5.5 * TAU) * 0.055 * hang ** 0.5
            return x, -0.017 * x * x - 0.42 - 0.20 * hang * np.sin(u * math.pi * 0.9) - ridge, y

        def shade(u, v):
            r = 0.5 + 0.5 * np.sin(u * 5.5 * TAU)
            c = mix(W(0x2a0508), W(0xa81c24), (0.12 + 0.88 * r ** 1.4)[..., None])
            c = mix(c, W(0xa87428), smooth(0.955, 0.965, u)[..., None])
            return c[..., 0], c[..., 1], c[..., 2]
        parts.append(sheet(swag, 44, 40, 0, color=shade, glow=0))
        # The fringe is a row of threads.
        t = np.linspace(0.02, 0.98, 60)
        q = np.stack(np.broadcast_arrays(*swag(np.ones(60), t)), 1)
        for p in q:
            parts.append(aged(tube(np.array([p, p - [0, 0, 0.10]]), 0.009, 5, material=1, glow=0), W(0xc89038), 0.2))
        # A knot with a tail where two of them meet.
        parts.append(aged(tube(np.array([(x0, -0.017 * x0 * x0 - 0.50, 5.0), (x0, -0.017 * x0 * x0 - 0.52, 4.55), (x0, -0.017 * x0 * x0 - 0.50, 4.05)]), np.array([0.07, 0.10, 0.16]), 14, material=0, glow=0, star=lambda a, u: 1 + 0.16 * math.cos(a * 7)), W(0x7a141c), 0.6))
    made("Curtain", parts, [paint("Velvet", rough=0.80, skin=0x801018, thin=0.25), paint("Gold thread", closed=True, metal=0.7, rough=0.45)], None, False)
    return {"title": "Curtain"}


models = {n: f for n, f in list(globals().items()) if n.startswith("ct") and callable(f)}
