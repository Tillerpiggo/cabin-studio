"""The gallery: pieces that stand well by themselves, for the Exhibit."""
import math
import bpy
import numpy as np
from mathutils.bvhtree import BVHTree
from kit import *

W = light


# ----------------------------------------------------------------------- tools

def dress(clay, uv=None, nor=None):
    """Gives points a place on a picture, and where it matters a normal of their own."""
    n = len(clay.points)
    clay.uv = np.zeros((n, 2)) if uv is None else np.broadcast_to(np.asarray(uv, float), (n, 2)).copy()
    clay.nor = np.zeros((n, 3)) if nor is None else np.broadcast_to(np.asarray(nor, float), (n, 3)).copy()
    return clay


def fuse(parts):
    """`join` for shapes that may be dressed."""
    out = join(parts)
    for k, wide in (("uv", 2), ("nor", 3)):
        setattr(out, k, np.concatenate([getattr(p, k, np.zeros((len(p.points), wide))) for p in parts]))
    if any(hasattr(p, "open") for p in parts):
        out.open = np.concatenate([getattr(p, "open", np.ones(len(p.points))) for p in parts])
    return out


def put(clay, m=None, at=(0, 0, 0)):
    """Turns and moves a shape together with its normals. The rows of `m` are the new x, y and z."""
    if m is not None:
        m = np.asarray(m, float)
        clay.points = clay.points @ m
        if hasattr(clay, "nor"):
            clay.nor = clay.nor @ m
    clay.points = clay.points + np.asarray(at, float)
    return clay


def about(axis, angle):
    """The matrix for `put` that turns around an axis."""
    a = unit(np.asarray(axis, float))
    c, s, (x, y, z) = math.cos(angle), math.sin(angle), a
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return (np.eye(3) * c + (1 - c) * np.outer(a, a) + s * k).T


def facing(way, up=(0, 0, 1)):
    """The matrix for `put` that turns z towards `way`."""
    z = unit(np.asarray(way, float))
    x = np.cross(up, z)
    x = unit(x) if np.linalg.norm(x) > 1e-6 else np.array([1.0, 0, 0])
    return np.stack([x, np.cross(z, x), z])


def printed(c):
    """Light to the numbers a picture stores."""
    c = np.clip(c, 0, 1)
    return np.where(c < 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-9), 1 / 2.4) - 0.055)


def picture(name, rgb, color=True):
    """Keeps rows of colors from 0 to 1 as an image in the file. The first row is the lowest."""
    h, w = rgb.shape[:2]
    im = bpy.data.images.new(name, w, h, alpha=False)
    if not color:
        im.colorspace_settings.name = "Non-Color"
    px = np.ones((h, w, 4), np.float32)
    px[..., :3] = np.clip(rgb, 0, 1)
    im.pixels.foreach_set(px.reshape(-1))
    im.update()
    im.pack()
    return im


def clad(m, color=None, bump=None, parts=None, shine=None):
    """Puts pictures on a material: color, relief, roughness with metal, and light."""
    t = m.node_tree
    b = t.nodes["Principled BSDF"]

    def node(im):
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = im
        return n.outputs["Color"]
    if color:
        t.links.new(node(color), b.inputs["Base Color"])
    if bump:
        n = t.nodes.new("ShaderNodeNormalMap")
        t.links.new(node(bump), n.inputs["Color"])
        t.links.new(n.outputs["Normal"], b.inputs["Normal"])
    if parts:
        s = t.nodes.new("ShaderNodeSeparateColor")
        t.links.new(node(parts), s.inputs[0])
        t.links.new(s.outputs["Green"], b.inputs["Roughness"])
        t.links.new(s.outputs["Blue"], b.inputs["Metallic"])
    if shine:
        t.links.new(node(shine), b.inputs["Emission Color"])
    return m


def stand(name, clay, materials, sharp=None):
    """`place` for shapes that are dressed."""
    ob = place(name, clay, materials, sharp)
    mesh = ob.data
    if clay.uv.any():
        at, size = np.empty(len(mesh.loops), np.int32), np.empty(len(mesh.polygons), np.int32)
        mesh.loops.foreach_get("vertex_index", at)
        mesh.polygons.foreach_get("loop_total", size)
        uv, face = clay.uv[at], np.repeat(np.arange(len(size)), size)
        # A face that closes a ring goes on past the edge of the picture.
        for k in range(2):
            top = np.full(len(size), -1e9)
            np.maximum.at(top, face, uv[:, k])
            uv[:, k] += top[face] - uv[:, k] > 0.5
        mesh.uv_layers.new(name="UV").uv.foreach_set("vector", uv.astype(np.float32).reshape(-1))
    if clay.nor.any():
        mesh.normals_split_custom_set_from_vertices(clay.nor.tolist())
    if hasattr(clay, "open"):
        mesh.attributes.new("open", "FLOAT", "POINT").data.foreach_set("value", clay.open.astype(np.float32))
    return ob


def shade(clay, walls, reach, rays=80):
    """How much of the sky each point sees past `walls`. The studio bakes the same by
    itself, but takes glass for a wall."""
    tree = BVHTree.FromPolygons(walls.points.tolist(), walls.faces)
    n = clay.nor if hasattr(clay, "nor") and clay.nor.any() else clay.normals()
    k = np.arange(rays)
    r, t = np.sqrt((k + 0.5) / rays), k * 2.3999632
    open_ = np.ones(len(clay.points))
    for i, (p, z) in enumerate(zip(clay.points, n)):
        x = unit(np.cross(z, [0, 0, 1] if abs(z[2]) < 0.9 else [1, 0, 0]))
        ways = np.outer(np.cos(t + i) * r, x) + np.outer(np.sin(t + i) * r, np.cross(z, x)) + np.outer(np.sqrt(np.maximum(0.02, 1 - r * r)), z)
        start, shut = (p + z * reach * 0.004).tolist(), 0.0
        for w in ways.tolist():
            d = tree.ray_cast(start, w, reach)[3]
            if d is not None:
                d = 1 - d / reach
                shut += d * (2 - d)
        open_[i] = max(0.0, 1 - shut / rays)
    clay.open = open_
    return clay


def ring(radius, wire, n=40, around=8, long=0.0, material=0, **carry):
    """A link of wire in the xz plane. `long` pulls it apart along z."""
    w = np.arange(n) / n * TAU
    path = np.stack([radius * np.cos(w), 0 * w, radius * np.sin(w) + long * np.sign(np.round(np.sin(w), 6))], 1)
    t = np.stack([-np.sin(w), 0 * w, np.cos(w)], 1)
    a, b = np.cross(t, [0, 1, 0]), np.array([0, 1.0, 0])
    v = np.arange(around) / around * TAU
    out = a[:, None] * np.cos(v)[None, :, None] + b[None, None] * np.sin(v)[None, :, None]
    c = Clay((path[:, None] + out * wire).reshape(-1, 3), grid(n, around, True, True), material, **carry)
    return dress(c, nor=out.reshape(-1, 3))


# ------------------------------------------------------------------ mirrorball

def glasses(cells=4, n=128):
    """Sixteen small mirrors: ground edges, a few scratches, smudges and blind spots."""
    rng = np.random.default_rng(5)
    x = (np.arange(n) + 0.5) / n * 2 - 1
    x, y = np.meshgrid(x, x)
    tone, turn, rough = np.zeros((n * cells, n * cells, 3)), np.zeros((n * cells, n * cells, 3)), np.ones((n * cells, n * cells, 3))
    slope = lambda v: np.sign(v) * np.clip((np.abs(v) - 0.905) / 0.085, 0, 1) ** 0.8
    for i in range(cells * cells):
        cut = np.s_[i // cells * n:(i // cells + 1) * n, i % cells * n:(i % cells + 1) * n]
        edge = np.maximum(np.abs(x), np.abs(y))
        c = mix(W(0xf4f6fa), W([0xf4f6fa, 0xe6ecf6, 0xf8efe8, 0xeef4f2][i % 4]), 0.8) * rng.uniform(0.86, 1.0)
        c = np.ones((n, n, 1)) * c
        c = mix(c, W(0x4f7a70), (smooth(0.90, 0.93, edge) * 0.62)[..., None])
        c = mix(c, W(0x070908), smooth(0.965, 0.985, edge)[..., None])
        r = 0.035 + 0.05 * np.round(smooth(0.1, 0.9, fbm(np.stack([x * 1.6, y * 1.6, 0 * x + i * 3.7], -1), 2)) * 5) / 5 + 0.20 * smooth(0.90, 0.95, edge)
        for _ in range(rng.integers(0, 4)):
            a, d = rng.uniform(0, math.pi), rng.uniform(-0.7, 0.7)
            line = np.abs(x * math.cos(a) + y * math.sin(a) - d + 0.05 * (x * math.sin(a) - y * math.cos(a)) ** 2) < 0.010
            c, r = np.where(line[..., None], c * 0.72, c), np.where(line, 0.22, r)
        if i % 5 == 2:
            # Where the silver came off, at a corner.
            q = np.hypot(x - rng.choice([-1, 1]) * 0.95, y - rng.choice([-1, 1]) * 0.95) + 0.10 * noise(np.stack([x * 6, y * 6, 0 * x + i], -1))
            c = mix(c, W(0x15110d), (smooth(0.42, 0.34, q) * 0.9)[..., None])
        tone[cut], rough[cut] = np.round(printed(c) * 63) / 63, np.stack([np.ones((n, n)), np.clip(r, 0, 1), np.ones((n, n))], -1)
        turn[cut] = np.stack([slope(x) * 0.62, slope(y) * 0.62, np.ones((n, n))], -1)
    return picture("Mirrors", tone), picture("Mirror edges", np.round((turn * 0.5 + 0.5) * 255) / 255, False), picture("Mirror polish", rough, False)


def mirrorball():
    rng = np.random.default_rng(12)
    rings, open_, cells = 38, 0.05, 4
    step = math.pi / rings
    a = step / 2 * (1 - open_)
    parts = [dress(ball(0.988, 4, 1, color=W(0x1b1c24), glow=0))]
    square = np.array([[-1, -1, 0], [1, -1, 0], [1, 1, 0], [-1, 1, 0]], float)
    points, normals, places = [], [], []
    for i in range(rings):
        th = (i + 0.5) * step
        if th < 0.16 or th > math.pi - 0.09:
            continue
        # As many tiles of one size as fit, so every ring starts somewhere else.
        many, start = int(TAU * math.sin(th) / step), rng.uniform(0, TAU)
        for k in range(many):
            f = start + (k + rng.uniform(-0.04, 0.04)) / many * TAU
            n = np.array([math.sin(th) * math.cos(f), math.sin(th) * math.sin(f), math.cos(th)])
            e = np.array([-math.sin(f), math.cos(f), 0])
            m = np.stack([e, np.cross(n, e), n])
            # Glued by hand: none lies quite flat, and a few not at all.
            off = 0.095 if rng.random() < 0.14 else 0.034
            m = about([1, 0, 0], rng.normal(0, off)) @ about([0, 1, 0], rng.normal(0, off)) @ about([0, 0, 1], rng.normal(0, 0.014)) @ m
            points.append(square * a @ m + n * rng.uniform(1.0, 1.004))
            normals.append(np.repeat(m[2:], 4, 0))
            cell = rng.integers(cells, size=2)
            places.append((np.roll(square[:, :2], rng.integers(4), 0) * 0.499 + 0.5 + cell) / cells)
    tiles = Clay(np.concatenate(points), [tuple(range(i * 4, i * 4 + 4)) for i in range(len(points))], 0, glow=0)
    parts.append(dress(tiles, np.concatenate(places), np.concatenate(normals)))
    # The fitting on top, and the chain it hangs from.
    brass = dict(color=W(0xffd9a0), glow=0)
    top = [(0.0005, 1.112), (0.030, 1.111), (0.040, 1.104), (0.043, 1.092), (0.043, 1.078), (0.050, 1.073), (0.110, 1.064), (0.142, 1.051), (0.156, 1.040), (0.163, 1.032), (0.164, 1.024), (0.164, 0.975)]
    parts.append(dress(lathe(spline(top, 64), 72, 2, **brass)))
    parts.append(dress(lathe([(0.044 + 0.0055 * math.cos(w), 1.084 + 0.0055 * math.sin(w)) for w in np.linspace(TAU, 0, 13)], 48, 2, **brass)))
    low = [(0.0005, -1.034), (0.030, -1.033), (0.062, -1.026), (0.080, -1.014), (0.085, -0.975)]
    parts.append(dress(lathe(spline(low, 20)[::-1], 40, 2, **brass)))
    for k in range(4):
        # Four screws hold the fitting.
        w = k * TAU / 4 + 0.5
        screw = lathe([(0.0005, 0.0075), (0.007, 0.0070), (0.0115, 0.0045), (0.0125, 0.0), (0.0125, -0.006)], 16, 2, **brass)
        parts.append(dress(put(screw, facing([math.cos(w) * 0.16, math.sin(w) * 0.16, 1]), (0.104 * math.cos(w), 0.104 * math.sin(w), 1.0655))))
    z = 1.146
    parts.append(put(ring(0.040, 0.0115, 40, 12, 0, 2, **brass), at=(0, 0, z)))
    z += 0.040
    for k in range(3):
        long, r = 0.030, 0.034
        z += r + long - 0.010
        parts.append(put(ring(r, 0.0105, 32, 12, long, 2, **brass), about([0, 0, 1], (k + 1) * math.pi / 2 + rng.uniform(-0.12, 0.12)), (0, 0, z)))
        z += r + long - 0.010
    parts.append(put(ring(0.075, 0.0125, 48, 12, 0, 2, **brass), at=(0, 0, z + 0.066)))
    tone, turn, rough = glasses(cells)
    mats = [clad(paint("Mirrors", metal=1, rough=0.04, corners=False), tone, turn, rough), paint("Core", rough=0.7), paint("Brass", metal=1, rough=0.22)]
    stand("Mirror Ball", fuse(parts), mats)
    return {"title": "Mirror Ball"}


# --------------------------------------------------------------------- crystal

def gem(planes, bevel, wide=8.0):
    """The body inside some planes (normal, distance), with narrow bevels. Every point
    has the normal of its facet, so only the bevels are round and nothing can tear.
    Without a bevel the facets are apart."""
    faces = []
    for i, (n, d) in enumerate(planes):
        m = facing(n, (0.31, 0.95, 0.12))
        poly = [m[2] * d + (m[0] * x + m[1] * y) * wide for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        for j, (o, e) in enumerate(planes):
            if j == i or len(poly) < 3:
                continue
            out = []
            for k, p in enumerate(poly):
                q = poly[(k + 1) % len(poly)]
                a, b = p @ o - e, q @ o - e
                if a <= 0:
                    out.append(p)
                if (a < 0 < b) or (b < 0 < a):
                    out.append(p + (q - p) * (a / (a - b)))
            poly = out
        tidy = [p for k, p in enumerate(poly) if np.linalg.norm(p - poly[k - 1]) > 1e-7]
        if len(tidy) >= 3:
            faces.append((np.asarray(n, float), tidy))
    if not bevel:
        points = [p for _, poly in faces for p in poly]
        starts = np.cumsum([0] + [len(poly) for _, poly in faces])
        c = Clay(points, [tuple(range(i, i + len(poly))) for i, (_, poly) in zip(starts, faces)])
        return dress(c, nor=np.concatenate([np.repeat([n], len(poly), 0) for n, poly in faces]))
    # Corners that several facets share.
    spots, find = [], []
    for n, poly in faces:
        ids = []
        for p in poly:
            k = next((k for k, q in enumerate(spots) if np.linalg.norm(p - q) < 1e-5), None)
            if k is None:
                k = len(spots)
                spots.append(p)
            ids.append(k)
        find.append(ids)
    points, normals, out, at = [], [], [], {}
    for f, ((n, poly), ids) in enumerate(zip(faces, find)):
        # The facet, a little smaller.
        c = len(poly)
        inward = [unit(np.cross(n, poly[(k + 1) % c] - poly[k])) for k in range(c)]
        size = min(abs((np.mean(poly, 0) - poly[k]) @ inward[k]) for k in range(c))
        w = min(bevel, size * 0.45)
        for k in range(c):
            a, b = inward[k - 1], inward[k]
            points.append(poly[k] + (a + b) * w / (1 + a @ b))
            normals.append(n)
            at[f, ids[k]] = len(points) - 1
        out.append(tuple(at[f, i] for i in ids))
    edges, half = {}, {}
    for f, ids in enumerate(find):
        for k, i in enumerate(ids):
            edges[i, ids[(k + 1) % len(ids)]] = f
    lines = len(out)
    for (i, j), f in edges.items():
        g = edges.get((j, i))
        if g is None or f > g:
            continue
        # The line of the edge itself, between the two facets.
        n = unit(np.add(normals[at[f, i]], normals[at[g, i]]))
        for k in (i, j):
            m = (points[at[f, k]] + points[at[g, k]]) / 2
            half[f, g, k] = half[g, f, k] = len(points)
            points.append(m + n * np.linalg.norm(points[at[f, k]] - points[at[g, k]]) * 0.14)
            normals.append(n)
        for x, y in ((f, g), (g, f)):
            q = (at[x, i], half[f, g, i], half[f, g, j], at[x, j])
            out.append(q if x == f else q[::-1])
    for i in range(len(spots)):
        # The facets around a corner, one after another, and the edges between them.
        near = [f for f, ids in enumerate(find) if i in ids]
        turn = [near[0]]
        while len(turn) < len(near):
            ids = find[turn[-1]]
            g = edges.get((ids[ids.index(i)], ids[ids.index(i) - 1]))
            if g is None or g in turn:
                break
            turn.append(g)
        if len(turn) > 2:
            loop = []
            for k, x in enumerate(turn):
                loop.append(at[x, i])
                if (x, turn[(k + 1) % len(turn)], i) in half:
                    loop.append(half[x, turn[(k + 1) % len(turn)], i])
            out.append(tuple(loop))
    c = Clay(points, out)
    c.material = [0] * lines + [1] * (len(out) - lines)
    return dress(c, nor=normals)


def sliced(clay, levels, axis=2):
    """Cuts all faces at some heights, so that a long facet can bend."""
    p, nor, uv, faces = [*clay.points], [*clay.nor], [*clay.uv], list(zip(clay.faces, clay.material))
    for z in levels:
        cut, out = {}, []
        for f, m in faces:
            side = [p[i][axis] - z for i in f]
            if min(side) > -1e-6 or max(side) < 1e-6:
                out.append((f, m))
                continue
            low, high = [], []
            for k, i in enumerate(f):
                j, a, b = f[(k + 1) % len(f)], side[k], side[(k + 1) % len(f)]
                if a <= 1e-6:
                    low.append(i)
                if a >= -1e-6:
                    high.append(i)
                if (a < -1e-6 and b > 1e-6) or (a > 1e-6 and b < -1e-6):
                    key = (min(i, j), max(i, j))
                    if key not in cut:
                        t = a / (a - b)
                        cut[key] = len(p)
                        p.append(p[i] + (p[j] - p[i]) * t)
                        nor.append(unit(nor[i] + (nor[j] - nor[i]) * t))
                        uv.append(uv[i] + (uv[j] - uv[i]) * t)
                    low.append(cut[key])
                    high.append(cut[key])
            out += [(tuple(x), m) for x in (low, high) if len(x) > 2]
        faces = out
    c = Clay(p, [f for f, _ in faces])
    c.material = [m for _, m in faces]
    return dress(c, uv, nor)


def quartz(rng, tall, wide, deep=0.25, bevel=0.007, slices=0.09):
    """One point of quartz: six uneven sides and a tip with three large faces and three
    small. Once with polished edges and once as bare facets."""
    turn, planes = rng.uniform(0, TAU), [((0, 0, -1), deep)]
    lean = math.radians(51.8)
    for k in range(6):
        a = turn + k * TAU / 6 + rng.normal(0, 0.025)
        e = rng.uniform(0.010, 0.030)
        planes.append((unit(np.array([math.cos(a), math.sin(a), e])), wide * rng.uniform(0.80, 1.06)))
        z = tall + wide * (rng.uniform(0.0, 0.16) if k % 2 else rng.uniform(0.20, 0.55))
        planes.append((np.array([math.sin(lean) * math.cos(a), math.sin(lean) * math.sin(a), math.cos(lean)]), z * math.cos(lean)))
    out = []
    for c in (gem(planes, bevel), gem([(n, d - 0.004) for n, d in planes], 0)):
        # Lines of growth run across the sides, not over the tip.
        flat = np.abs(c.nor[:, 2]) < 0.2
        c.uv = np.stack([np.where(flat, np.arctan2(c.nor[:, 1], c.nor[:, 0]) * 0.3 + c.points[:, 0] + c.points[:, 1], 0), np.where(flat, c.points[:, 2] * 0.9 + turn % 1, 0)], 1)
        out.append(sliced(c, np.arange(-deep + slices, tall, slices)) if slices else c)
    return out


def held(c, inside=False):
    """Bare facets that stay together when the studio melts them: all of a stone's
    points share one normal, and the picture `facets` turns it to each facet."""
    tip = c.nor[:, 2] > 0.3
    c.uv = np.stack([c.points[:, 2] * (-1 if inside else 1), np.where(tip, 0.75, 0.25)], 1)
    c.nor = np.zeros_like(c.nor) + np.array([0, 0, -1 if inside else 1])
    c.faces = [tuple(reversed(f)) if inside else f for f in c.faces if not (c.points[list(f), 2] < c.points[:, 2].min() + 1e-6).all()]
    c.material = [0] * len(c.faces)
    return c


def facets():
    """Two rows: the sides of a crystal, straight out, and the faces of its tip. Along
    its length they waver a little, as grown glass does."""
    n, r = 256, np.zeros((8, 256, 3))
    way = 0.10 * grain(n, 5, 3, 3)[0]
    for k in range(8):
        lean = (math.pi / 2 if k < 4 else math.radians(51.8)) + way
        r[k] = np.stack([0.5 + 0.5 * np.sin(lean), np.full(n, 0.5), 0.5 + 0.5 * np.maximum(np.cos(lean), 0)], 1)
    return picture("Facets", np.round(r * 255) / 255, False)


def growth():
    """Fine steps across a crystal, as a relief."""
    n = 512
    y = np.arange(n) / n
    rng, line = np.random.default_rng(8), np.zeros(n)
    for _ in range(70):
        w, h = rng.uniform(0.0012, 0.006), rng.uniform(-1, 1) * 0.10
        d = np.mod(y - rng.random() + 0.5, 1) - 0.5
        line += h * np.exp(-(d / w) ** 2)
    k = np.round((0.5 + 0.5 * np.clip(line, -0.35, 0.35)) * 255) / 255
    return picture("Growth", np.stack([np.full((n, 8), 0.5), np.repeat(k[:, None], 8, 1), np.ones((n, 8))], -1), False)


def grain(n, cells, octaves=4, seed=0, gain=0.55):
    """Noise from -1 to 1 on a square that repeats without a seam."""
    rng, out, amp = np.random.default_rng(seed), np.zeros((n, n)), 1.0
    for _ in range(octaves):
        g = rng.uniform(-1, 1, (cells, cells))
        t = np.arange(n) / n * cells
        i, f = t.astype(int), t % 1
        f = f * f * f * (f * (f * 6 - 15) + 10)
        j = (i + 1) % cells
        x = g[:, i] * (1 - f) + g[:, j] * f
        out += amp * (x[i] * (1 - f)[:, None] + x[j] * f[:, None])
        cells, amp = cells * 2, amp * gain
    return out


def relief(high, deep):
    """A height that repeats, as a normal map."""
    x, y = (np.roll(high, 1, 1) - np.roll(high, -1, 1)) * deep, (np.roll(high, 1, 0) - np.roll(high, -1, 0)) * deep
    n = np.stack([x, y, np.ones_like(x)], -1)
    n = n / np.linalg.norm(n, axis=-1, keepdims=True)
    return np.stack([np.round((n[..., 0] * 0.5 + 0.5) * 63) / 63, np.round((n[..., 1] * 0.5 + 0.5) * 63) / 63, n[..., 2] * 0 + 1], -1)


def cells(n, many, seed):
    """Random cells on a square that repeats: which one, and how far from its middle and its edge."""
    rng = np.random.default_rng(seed)
    q = rng.random((many, 2))
    x = (np.arange(n) + 0.5) / n
    x, y = np.meshgrid(x, x)
    near, next_, who = np.full((n, n), 9.0), np.full((n, n), 9.0), np.zeros((n, n), int)
    way = np.zeros((n, n, 2))
    for i, (a, b) in enumerate(q):
        dx, dy = (x - a + 0.5) % 1 - 0.5, (y - b + 0.5) % 1 - 0.5
        d = np.hypot(dx, dy)
        first = d < near
        next_ = np.where(first, near, np.minimum(next_, d))
        near, who = np.where(first, d, near), np.where(first, i, who)
        way[first] = np.stack([dx, dy], -1)[first]
    return who, near, next_ - near, way


def boxed(clay, sizes, calm=14):
    """Lays pictures on a rough thing from three sides: how large they are for each
    material."""
    n, parts, f, kind = clay.normals(), [], np.array(clay.faces), np.array(clay.material)
    # Where it faces apart from its small bumps, so that sides stay in one piece. Its
    # normals are a little calmer as well, or it would grow thorns when it melts.
    way = n
    for i in range(calm):
        n = way if i == 3 else n
        near = np.zeros_like(way)
        for k in range(f.shape[1]):
            np.add.at(near, f[:, k], way[f[:, k - 1]])
        way = unit(way + near)
    way = np.abs(way[f].sum(1)).argmax(1)
    for m, size in sizes.items():
        for k in range(3):
            mine = f[(way == k) & (kind == m)]
            if len(mine):
                used, at = np.unique(mine, return_inverse=True)
                q = clay.points[used] / size
                p = Clay(clay.points[used], at.reshape(mine.shape), m, color=clay.color[used], glow=clay.glow[used])
                parts.append(dress(p, np.stack([q[:, 1 if k == 0 else 0], q[:, 1 if k == 2 else 2]], 1), n[used]))
    return fuse(parts)


def crystal():
    rng = np.random.default_rng(23)
    # The stone: a lump with broken faces.
    b = ball(1.0, 5)
    d = b.points
    far = np.full(len(d), 9.0)
    for n in unit(rng.normal(size=(54, 3))):
        x = rng.uniform(0.82, 1.02) / np.maximum(d @ n, 0.05)
        far = -np.logaddexp(-far * 34, -x * 34) / 34
    q = d * far[:, None]
    q = q * (1 + 0.05 * fbm(q * 2.6, 4, 3) + 0.018 * fbm(q * 11, 3, 5))[:, None] * np.array([0.92, 0.82, 0.44])
    low = -0.13 + 0.02 * noise(q * 4, 8)
    q[:, 2] = np.where(q[:, 2] < low, low + (q[:, 2] - low) * 0.06, q[:, 2])
    b.points = q
    b.move(0, 0, 0.142)
    p, n = b.points, b.normals()
    crust = smooth(0.66, 0.30, np.hypot(p[:, 0], p[:, 1] * 1.1) + 0.20 * fbm(p * 3.4, 3, 13)) * smooth(0.25, 0.6, n[:, 2])
    b.points = p + n * (crust * 0.022)[:, None]
    p, n = b.points, b.normals()
    b.material = [1 if x else 0 for x in crust[np.array(b.faces)].mean(1) > 0.5]
    b.glow = 0.55 * smooth(0.55, 0.05, np.hypot(p[:, 0], p[:, 1])) * crust

    def ground(x, y):
        return np.argmin((p[:, 0] - x) ** 2 + (p[:, 1] - y) ** 2 - 10 * p[:, 2])
    front, back = [], []

    def grow(tall, wide, at, axis, **k):
        side = np.cross(axis, [0.3, 0.2, 0.9])
        for c, m, to in zip(quartz(rng, tall, wide, **k), (3, 2), (front, back)):
            h = c.points[:, 2] / tall
            # Light that enters is thrown back by the far facets, so these are mirrors.
            c = held(c, True) if m == 2 else c
            put(c, facing(axis, side), at)
            c.color = mix(W(0x8a3cff), W(0xe6eeff), smooth(0.0, 0.62, h)[:, None])
            c.glow = smooth(0.70, -0.05, h) ** 1.5
            c.along = np.clip(h, 0, 1)
            c.material = [x + m for x in c.material]
            to.append(c)
    grow(1.74, 0.225, (0.02, 0, p[ground(0.02, 0), 2] - 0.06), (0.041, 0.028, 1))
    for tall, wide, x, y, lean, way in [(1.22, 0.155, -0.20, 0.06, 0.28, 2.8), (1.02, 0.150, 0.22, 0.08, 0.36, 0.35), (0.86, 0.130, 0.05, -0.23, 0.34, 4.9), (0.80, 0.125, -0.02, 0.24, 0.42, 1.65),
                                        (0.66, 0.110, -0.27, -0.14, 0.58, 3.7), (0.60, 0.105, 0.27, -0.15, 0.62, 5.65), (0.52, 0.090, 0.33, 0.20, 0.80, 0.75), (0.46, 0.085, -0.30, 0.24, 0.80, 2.3)]:
        grow(tall, wide, (x, y, p[ground(x, y), 2] - 0.06), (math.sin(lean) * math.cos(way), math.sin(lean) * math.sin(way), math.cos(lean)))
    for _ in range(24):
        a, r = rng.uniform(0, TAU), rng.uniform(0.22, 0.50)
        x, y, s = r * math.cos(a), r * math.sin(a) * 0.9, rng.uniform(0.5, 1.0) * (1.15 - r)
        lean, way = rng.uniform(0.1, 0.5) + r * 0.9, a + rng.normal(0, 0.35)
        grow(0.34 * s, 0.060 * s, (x, y, p[ground(x, y), 2] - 0.05), (math.sin(lean) * math.cos(way), math.sin(lean) * math.sin(way), math.cos(lean)), bevel=0.004, slices=0)
    glass, inner = fuse(front), fuse(back)
    glass.color = mix(W(0x4a10c0), W(0xffffff), smooth(-0.1, 0.6, glass.along)[:, None]) * mix(0.55, 0.16, smooth(0.0, 0.6, glass.along))[:, None]
    glass.glow = 0.12 + 0.88 * smooth(0.25, 0.9, glass.along)
    # A carpet of tiny points between them.
    tiny, sown = [], np.nonzero(crust > 0.35)[0]
    for i in rng.choice(sown, 170, False):
        s = rng.uniform(0.016, 0.040) * (0.6 + 0.4 * crust[i])
        c = held(quartz(rng, s * rng.uniform(1.1, 2.2), s * 0.62, deep=0.03, bevel=0, slices=0)[1])
        put(c, facing(n[i] + rng.normal(0, 0.28, 3), rng.normal(size=3)), p[i])
        c.color = mix(W(0x6a2fd0), W(0xf6efff), rng.uniform(0.25, 1.0) * np.ones((len(c.points), 1)))
        c.glow = np.full(len(c.points), 0.5 * smooth(0.6, 0.1, np.hypot(*p[i, :2])))
        c.material = [5] * len(c.faces)
        tiny.append(c)
    tiny = fuse(tiny)
    stone = boxed(b, {0: 0.62, 1: 0.21})
    walls = [b, glass, tiny]
    at = np.cumsum([0] + [len(w.points) for w in walls])
    walls = Clay(np.concatenate([w.points for w in walls]), [tuple(i + o for i in f) for w, o in zip(walls, at) for f in w.faces])
    shade(stone, walls, 0.8)
    shade(tiny, walls, 0.4, 40)
    # Pictures: speckled rock, and a crust of cells.
    k = 256
    g, fine = grain(k, 4, 5, 1), grain(k, 32, 3, 2)
    crack = np.exp(-(np.abs(grain(k, 3, 4, 7)) / 0.035) ** 2)
    c = mix(W(0x1d1b20), W(0x6b6268), np.clip(0.42 + 0.34 * g + 0.22 * fine, 0, 1)[..., None])
    c = mix(c, W(0x7d5640), (smooth(0.35, 0.9, grain(k, 3, 4, 12)) * 0.40)[..., None])
    c = mix(c, W(0xc2b6c0), (smooth(0.68, 0.85, fine) * 0.42)[..., None]) * (1 - 0.7 * crack)[..., None]
    rock = clad(paint("Stone", rough=0.72, corners=False), picture("Stone", np.round(printed(c) * 31) / 31), picture("Stone relief", relief(g * 0.7 + fine * 0.35 - crack * 0.5, 2.2), False))
    k = 192
    who, near, edge, way = cells(k, 130, 4)
    r = np.random.default_rng(6)
    turn, tone = r.uniform(0, TAU, 130)[who], r.uniform(0.2, 0.9, 130)[who]
    a = np.floor((np.arctan2(way[..., 1], way[..., 0]) + turn) / (TAU / 6)) * (TAU / 6) + TAU / 12 - turn
    tip = np.concatenate([np.round(np.stack([np.cos(a), np.sin(a)], -1) * 0.31 * 63 + 31.5) / 63, np.ones((k, k, 1))], -1)
    c = mix(W(0x2a1060), W(0xd9c8ff), (tone * smooth(0.0, 0.03, edge))[..., None])
    druse = clad(paint("Druse", rough=0.16, coat=0.6, glow=0x8a3cff, strength=0.35, played=0.5, corners=False), picture("Druse", np.round(printed(c) * 31) / 31), picture("Druse relief", tip, False))
    turn = facets()
    mats = [rock, druse, clad(paint("Far facets", metal=0.90, rough=0.06, glow=0x8f3dff, strength=1.1, played=0.5), bump=turn),
            clad(paint("Quartz", rough=0.04, glass=True, alpha=0.85, glow=0xb4ccff, strength=0.11, played=0.4), bump=growth()),
            paint("Edges", rough=0.10, glass=True, alpha=0.9, glow=0xd4d8ff, strength=0.15, played=0.4),
            clad(paint("Tiny points", rough=0.10, coat=1, glow=0x9a50ff, strength=0.45, played=0.5), bump=turn)]
    stand("Crystal", fuse([stone, inner, glass, tiny]), mats)
    for m in mats[2:5]:
        m.use_backface_culling = True
    lamp = bpy.data.objects.new("Heart", bpy.data.lights.new("Heart", "POINT"))
    lamp.data.energy, lamp.data.color, lamp.location = 30, light(0xa060ff), (0.02, 0, 0.62)
    bpy.context.scene.collection.objects.link(lamp)
    return {"title": "Crystal"}


models = {f.__name__: f for f in (mirrorball, crystal)}
