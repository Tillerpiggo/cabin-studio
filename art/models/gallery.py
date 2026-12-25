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
            uv[:, k] += np.round(top[face] - uv[:, k])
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
    """Noise from -1 to 1 on a picture that repeats without a seam. Both sizes may be
    (rows, columns)."""
    (h, w), (a, b) = (k if isinstance(k, tuple) else (k, k) for k in (n, cells))
    rng, out, amp = np.random.default_rng(seed), np.zeros((h, w)), 1.0

    def steps(n, cells):
        t = np.arange(n) / n * cells
        i, f = t.astype(int), t % 1
        return i, (i + 1) % cells, f * f * f * (f * (f * 6 - 15) + 10)
    for _ in range(octaves):
        g = rng.uniform(-1, 1, (a, b))
        i, j, f = steps(w, b)
        x = g[:, i] * (1 - f) + g[:, j] * f
        i, j, f = steps(h, a)
        out += amp * (x[i] * (1 - f)[:, None] + x[j] * f[:, None])
        a, b, amp = a * 2, b * 2, amp * gain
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


# --------------------------------------------------------------------- speaker

def filleted(points, radii, steps=4, gap=9.0):
    """A line with round corners. Returns its points, which way it faces (to the right
    of where it goes) and how far along each point is."""
    p = np.asarray(points, float)
    radii = np.broadcast_to(np.asarray(radii, float), (len(p),))
    right = lambda t: np.array([t[1], -t[0]])
    way = [unit(b - a) for a, b in zip(p, p[1:])]
    out, nor = [p[0]], [right(way[0])]
    for i in range(1, len(p) - 1):
        a, b, r = way[i - 1], way[i], radii[i]
        turn = math.atan2(a[0] * b[1] - a[1] * b[0], a @ b)
        cut = min(r * math.tan(abs(turn) / 2), 0.49 * np.linalg.norm(p[i] - p[i - 1]), 0.49 * np.linalg.norm(p[i + 1] - p[i]))
        r = cut / max(1e-9, math.tan(abs(turn) / 2)) * (1 if turn > 0 else -1)
        heart = p[i] - a * cut - right(a) * r
        for k in range(steps + 1):
            c, s_ = math.cos(turn * k / steps), math.sin(turn * k / steps)
            m = right(np.array([a[0] * c - a[1] * s_, a[0] * s_ + a[1] * c]))
            out.append(heart + m * r)
            nor.append(m)
    out.append(p[-1])
    nor.append(right(way[-1]))
    # Long straight parts get points in between, so that they can bend.
    line, face = [out[0]], [nor[0]]
    for k in range(1, len(out)):
        n = max(1, math.ceil(np.linalg.norm(out[k] - out[k - 1]) / gap - 1e-6))
        for j in range(1, n + 1):
            line.append(out[k - 1] + (out[k] - out[k - 1]) * j / n)
            face.append(unit(nor[k - 1] + (nor[k] - nor[k - 1]) * j / n))
    line = np.array(line)
    return line, np.array(face), np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])


def outward(clay):
    """Turns every face to the side its normals are on."""
    p, n = clay.points, clay.nor
    for i, f in enumerate(clay.faces):
        q = p[list(f)]
        m = np.cross(q[2] - q[0], q[3 % len(f)] - q[1]) if len(f) == 4 else np.cross(q[1] - q[0], q[2] - q[0])
        if m @ n[list(f)].sum(0) < 0:
            clay.faces[i] = f[::-1]
    return clay


def spun(line, around=48, material=0, held=True, wave=None, **carry):
    """Turns a line from `filleted` around z. `held` parts have one normal, z, so that
    they stay in one piece on whatever they sit on; the picture `turned` tilts it."""
    (p, n, far), m = line, len(line[0])
    w = np.arange(around) / around * TAU
    r = np.repeat(p[:, 0:1], around, 1)
    if wave is not None:
        r = wave(r, np.repeat(w[None], m, 0), np.repeat(np.arange(m)[:, None], around, 1))
    points = np.stack([r * np.cos(w), r * np.sin(w), np.repeat(p[:, 1:2], around, 1)], -1).reshape(-1, 3)
    c = Clay(points, grid(m, around, wrap_v=True), material, **{k: np.repeat(np.asarray(v, float), around, 0) if np.ndim(v) and len(v) == m else v for k, v in carry.items()})
    c.nor = np.stack([n[:, 0:1] * np.cos(w), n[:, 0:1] * np.sin(w), np.repeat(n[:, 1:2], around, 1)], -1).reshape(-1, 3)
    outward(c)
    if held:
        tilt = np.arctan2(n[:, 0], n[:, 1]) / math.pi + 0.5
        dress(c, np.stack([np.repeat(far * 64, around), np.repeat(tilt, around)], 1), (0, 0, 1))
        c.along = np.repeat(tilt * 0.35, around)
    else:
        c.uv = np.stack([np.repeat(far, around), np.tile(w / TAU, m)], 1)
    return c


def kept(clay, rows):
    """Marks points in turns, or the lighter versions would drop those of flat parts,
    and these could no longer twist."""
    k = np.arange(len(clay.points))
    clay.along = 1.0 * ((k // rows + k % rows) % 2)
    return clay


def turned():
    """The tilt of a turned part from its inside (lowest row) to its outside, with the
    fine lines a lathe leaves."""
    h, w = 128, 16
    lean = np.linspace(-1, 1, h)[:, None] * math.pi / 2
    lean = lean * 127 / 128 + np.random.default_rng(3).normal(0, 0.022, w)[None] * np.cos(lean)
    return picture("Turned", np.stack([0.5 + 0.5 * np.sin(lean), np.full((h, w), 0.5), 0.5 + 0.5 * np.cos(lean)], -1), False)


def rounded(w, h, r, gap=0.045, corner=8, extra=()):
    """A rectangle with round corners from the middle of its lower side, counterclockwise:
    points, which way they face, how far along they are."""
    p, n = [], []
    x, y = w / 2 - r, h / 2 - r

    def line(a, b, m, add=()):
        k = max(1, math.ceil(math.dist(a, b) / gap))
        t = np.linspace(0, 1, k + 1)
        for e in add:
            t[np.argmin(np.abs(t[1:-1] - e)) + 1] = e
        for q in t[:-1]:
            p.append((a[0] + (b[0] - a[0]) * q, a[1] + (b[1] - a[1]) * q))
            n.append(m)

    def bow(cx, cy, start):
        for k in range(corner):
            a = start + math.pi / 2 * k / corner
            p.append((cx + r * math.cos(a), cy + r * math.sin(a)))
            n.append((math.cos(a), math.sin(a)))
    line((0, -h / 2), (x, -h / 2), (0, -1))
    bow(x, -y, -math.pi / 2)
    line((w / 2, -y), (w / 2, y), (1, 0), [(e + y) / (2 * y) for e in extra])
    bow(x, y, 0)
    line((x, h / 2), (-x, h / 2), (0, 1))
    bow(-x, y, math.pi / 2)
    line((-w / 2, y), (-w / 2, -y), (-1, 0), [(y - e) / (2 * y) for e in extra])
    bow(-x, -y, math.pi)
    line((-x, -h / 2), (0, -h / 2), (0, -1))
    p, n = np.array(p), np.array(n, float)
    far = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(np.concatenate([p, p[:1]]), axis=0), axis=1))])
    return p, n, far[:-1] / far[-1]


def framed(loop, line, material=0, held=False, wide=1.0, laps=2.0, **carry):
    """Runs a line (outward, up) around a loop in the xy plane."""
    (p, n, far), (q, m, s) = loop, line
    a, b = len(p), len(q)
    points = np.concatenate([(p[:, None] + n[:, None] * q[None, :, 0:1]), np.broadcast_to(q[None, :, 1:2], (a, b, 1))], -1).reshape(-1, 3)
    c = Clay(points, grid(a, b, wrap_u=True), material, **carry)
    c.nor = np.concatenate([n[:, None] * m[None, :, 0:1], np.broadcast_to(m[None, :, 1:2], (a, b, 1))], -1).reshape(-1, 3)
    outward(c)
    if held:
        tilt = np.arctan2(m[:, 0], m[:, 1]) / math.pi + 0.5
        c.along = np.tile(tilt * 0.35, a)
        return dress(c, np.stack([np.tile(s * 64, a), np.tile(tilt, a)], 1), (0, 0, 1))
    c.uv = np.stack([np.repeat(far * laps, b), np.tile(s / wide, a)], 1)
    return kept(c, b)


def pierced(edge, heart, hole, size, rings=6, material=0, **carry):
    """A plate in the xy plane with a round hole. A picture of `size` lies over it."""
    heart, edge = np.array(heart, float), np.asarray(edge, float)
    d = edge - heart
    far, w = np.hypot(d[:, 0], d[:, 1]), np.arctan2(d[:, 1], d[:, 0])
    # What covers the edge of the hole darkens it, but not farther out.
    skirt = hole + min(0.02, hole * 0.2)
    r = np.concatenate([np.full((1, len(far)), hole), skirt + (far - skirt)[None] * np.linspace(0, 1, rings - 1)[:, None]])
    points = np.stack([heart[0] + r * np.cos(w), heart[1] + r * np.sin(w), 0 * r], -1).reshape(-1, 3)
    c = dress(Clay(points, grid(rings, len(edge), wrap_v=True), material, **carry), points[:, :2] / np.array(size) + 0.5, (0, 0, 1))
    return kept(outward(c), len(edge))


def raked(size, hearts, margin, corner, n=(800, 288), wide=0.0172):
    """Lacquer raked like sand: rings around some places (x, y, radius) that meet where
    they are as far out, and a smooth margin."""
    y, x = ((np.arange(k) + 0.5) / k * s - s / 2 for k, s in zip(n, size[::-1]))
    x, y = np.meshgrid(x, y)
    far = np.stack([np.hypot(x - a, y - b) for a, b, _ in hearts])
    out = far - np.array([c for _, _, c in hearts])[:, None, None]
    who = out.argmin(0)[None]
    pick = lambda k: np.take_along_axis(k, who, 0)[0]
    way = np.stack([pick(np.stack([p - h[k] for h in hearts]) / far) for k, p in enumerate((x, y))], -1)
    t = pick(out) / wide % 1
    q = np.maximum(np.abs(np.stack([x, y], -1)) - np.array(size) / 2 + margin + corner, 0)
    inside = smooth(0.0, -0.004, np.hypot(q[..., 0], q[..., 1]) - corner) * (pick(out) > 0)
    slope = -0.60 * np.cos(math.pi * t) * smooth(0, 0.10, np.minimum(t, 1 - t)) * inside
    m = unit(np.concatenate([way * slope[..., None], np.ones(n + (1,))], -1)) * 0.5 + 0.5
    m[..., :2] = np.round(m[..., :2] * 25) / 25
    m[..., 2] = 1
    return picture("Raked", m, False)


def walnut(h=256, w=1024):
    """Oiled walnut. The grain runs along the rows, and both ends fit together."""
    u, v = np.meshgrid(np.arange(w) / w, (np.arange(h) + 0.5) / h)
    bend = grain((h, w), (2, 3), 3, 5, 0.4)
    across = v - 0.46 + 0.10 * bend
    rings = np.sqrt(across ** 2 + (0.13 + 0.10 * np.cos(TAU * u) + 0.05 * np.cos(2 * TAU * u + 1.3)) ** 2) * 21 + 0.5 * grain((h, w), (5, 4), 3, 9)
    late = rings % 1
    late = smooth(0.35, 0.93, late) * smooth(1.0, 0.93, late)
    fiber, pores = grain((h, w), (52, 5), 3, 2, 0.7), grain((h, w), (110, 40), 2, 4, 0.6)
    tone = 0.56 + 0.20 * grain((h, w), (3, 2), 2, 8) - 0.27 * late + 0.15 * fiber - 0.30 * smooth(0.45, 0.8, pores)
    tone = np.round(np.clip(tone, 0, 1) * 23) / 23
    c = np.where(tone[..., None] < 0.5, mix(W(0x2e1b11), W(0x75492d), tone[..., None] * 2), mix(W(0x75492d), W(0xb58359), tone[..., None] * 2 - 1))
    return picture("Walnut", printed(c))


def speaker():
    wide, high, deep = 0.62, 1.58, 0.46
    low, small = -0.215, 0.405   # where the two cones sit, from the middle
    front, back = facing((0, -1, 0)), facing((0, 1, 0))
    WOOD, LACQUER, COPPER, RUBBER, CONE, DARK, BRIGHT = range(7)
    still, moving = [], []

    def on_front(c, x=0.0, y=0.0, z=0.0):
        return put(put(c, None, (x, y, z)), front, (0, -deep / 2, 0))

    def on_back(c, x=0.0, y=0.0, z=0.0):
        return put(put(c, None, (x, y, z)), back, (0, deep / 2, 0))
    # The body: one board of walnut bent all the way round.
    shell = framed(rounded(wide, high, 0.105), filleted([(-0.060, -0.030), (-0.030, -0.030), (-0.030, 0), (0, 0), (0, -deep), (-0.030, -deep), (-0.030, -deep + 0.030), (-0.060, -deep + 0.030)], [0, 0.001, 0.005, 0.018, 0.018, 0.005, 0.001, 0], 5, 0.055), WOOD, wide=0.62)
    still.append(on_front(shell))
    # The front: lacquer raked around both cones, so that the lines meet between them.
    w, h = wide - 0.072, high - 0.072
    big, tiny, margin = 0.236, 0.122, 0.013
    hearts = [(0, low, big + 0.014), (0, small, tiny + 0.014)]
    a, c_ = (hearts[0][2] - hearts[1][2]) / 2, (small - low) / 2
    curve = lambda x: (low + small) / 2 + a * np.sqrt(1 + x * x / (c_ * c_ - a * a))
    meet = float(curve(w / 2 - margin))
    loop = rounded(w, h, 0.105 - 0.036, extra=[meet])
    rim = framed(loop, filleted([(-margin, 0), (0, 0), (0, -0.04)], [0, 0.009, 0], 5), LACQUER)
    rim.uv = np.full((len(rim.points), 2), 0.002)
    p = loop[0] - loop[1] * margin
    x = np.linspace(-w / 2 + margin, w / 2 - margin, 13)
    line = np.stack([x, curve(x)], 1)
    top = p[:, 1] > meet - 1e-6
    k = np.nonzero(top & ~np.roll(top, 1))[0][0]
    upper, lower = np.roll(p, -k, 0)[:top.sum()], np.roll(p, -k - top.sum() + 1, 0)[:len(p) - top.sum() + 2]
    face = [rim, pierced(np.concatenate([lower, line[::-1][1:-1]]), (0, low), big - 0.008, (w, h), 7, LACQUER),
            pierced(np.concatenate([upper, line[1:-1]]), (0, small), tiny - 0.008, (w, h), 6, LACQUER)]
    plain = [fuse([c]) for c in face]
    still += [on_front(c, z=0.004) for c in face]

    def trim(R, width, around):
        t = np.linspace(-1, 1, 11)
        t = 0.5 * (t + np.sign(t) * np.abs(t) ** 2.2)
        line = np.stack([R - width * (1 - t) / 2, 0.003 + 0.0115 * (1 - np.abs(t) ** 2.6)], 1)
        line = np.concatenate([[[R - width, -0.012]], line, [[R, -0.001]]])
        slope = np.gradient(line, axis=0)
        slope[0], slope[-1] = (0, 1), (0, -1)
        return spun((line, unit(np.stack([-slope[:, 1], slope[:, 0]], 1)), np.arange(13) / 640), around, COPPER)

    def screws(R, width, bolts, size):
        head = filleted([(size, -0.002), (size, 0.0038), (size * 0.62, 0.0038), (size * 0.56, 0.0006), (0.0002, 0.0006)][::-1], [0, 0, 0, 0.0016, 0], 2)
        hexed = lambda r, w, i: np.where(i < 3, r * math.cos(math.pi / 6) / np.cos((w % (TAU / 6)) - math.pi / 6), r)
        ways = [TAU * (k + 0.5) / bolts for k in range(bolts)]
        return [put(spun(head, 12, DARK, wave=hexed), about((0, 0, 1), k * 0.7), ((R - width * 0.5) * math.cos(w), (R - width * 0.5) * math.sin(w), 0.0138)) for k, w in enumerate(ways)]

    def driver(R, at, width, depth, neck, cap, dome, rows, around, bolts, out):
        """One loudspeaker, with its cone moved by `out`. Returns what stands and what moves."""
        inner = R - width
        fixed = [trim(R, width, around)] + screws(R, width, bolts, 0.0078 if R > 0.2 else 0.0055)
        fixed.append(spun(filleted([(R - 0.001, 0.0), (R + 0.001, 0.0032), (R + 0.0045, 0.0032), (R + 0.0055, -0.001)], [0, 0.001, 0.001, 0], 2), around, BRIGHT, glow=1))
        # The roll of rubber follows the cone.
        roll = width * 1.1
        rc = inner - roll
        t = np.linspace(0, 1, 11)
        lean = t + 0.10 * np.sin(TAU * t) * np.sign(out) * min(1, abs(out) * 14)
        line = np.stack([rc + roll * lean - 0.002 + 0.004 * t, out * smooth(1, 0, t) + (roll * 0.50 - abs(out) * 0.10) * np.sin(math.pi * t) ** 0.72], 1)
        slope = np.gradient(line, axis=0)
        roll_ = spun((line, unit(np.stack([-slope[:, 1], slope[:, 0]], 1)), np.arange(11) / 640), around, RUBBER)
        r = np.linspace(0, 1, rows)
        z = -depth * (1 - r) ** 1.30
        for rib in (0.58, 0.72, 0.86):
            z = z + depth * 0.05 * np.exp(-((r - rib) / 0.026) ** 2)
        line = np.stack([neck + (rc + 0.002 - neck) * r, z + out], 1)
        slope = np.gradient(line, axis=0)
        cone = spun((line, unit(np.stack([-slope[:, 1], slope[:, 0]], 1)), np.arange(rows) / 640), around, CONE)
        z0 = float(np.interp(cap, line[:, 0], line[:, 1]))
        t = np.linspace(0, math.pi / 2, 9)
        line = np.stack([np.maximum(cap * np.sin(t), 0.0004), z0 + dome * np.cos(t)], 1)
        line = np.concatenate([line, [[cap + 0.003, z0 - 0.001]]])
        slope = np.gradient(line, axis=0)
        ball_ = spun((line, unit(np.stack([-slope[:, 1], slope[:, 0]], 1)), np.arange(10) / 640), around, COPPER)
        return fuse(fixed), [on_front(c, 0, at, 0.004) for c in (roll_, cone, ball_)]
    kick = lambda t: float(np.interp(t % 1, np.arange(13) / 12, [0, 0.86, 1, 0.62, 0.16, -0.20, -0.34, -0.30, -0.18, -0.08, -0.03, -0.01, 0]))
    big_ = lambda t: driver(big, low, 0.036, 0.088, 0.050, 0.060, 0.030, 30, 64, 8, 0.048 * kick(t))
    tiny_ = lambda t: driver(tiny, small, 0.022, 0.040, 0.020, 0.029, 0.034, 24, 48, 6, 0.018 * kick(t + 0.5))
    still += [on_front(big_(0)[0], 0, low, 0.004), on_front(tiny_(0)[0], 0, small, 0.004)]
    # A plate with a small wave on it, and a lamp.
    plate = framed(rounded(0.118, 0.026, 0.0129, 0.02, 6), filleted([(-0.0125, 0.0045), (0, 0.0045), (0, -0.002)], [0, 0.0025, 0], 3), DARK, held=True)
    x = np.linspace(-0.040, 0.026, 46)
    wave = tube(np.stack([x, 0.0052 * np.sin((x + 0.007) / 0.066 * TAU * 2.5) * np.exp(-((x + 0.007) / 0.024) ** 2), 0 * x + 0.0045], 1), 0.0011, 5, True, BRIGHT, glow=1)
    lamp = spun(filleted([(0.0002, 0.0072), (0.0030, 0.0070), (0.0042, 0.0042)], [0, 0.001, 0], 2), 14, BRIGHT, glow=1)
    y = -h / 2 + 0.075
    still += [on_front(c, 0, y, 0.004) for c in (plate, dress(wave, (0.5, 0.5), (0, 0, 1)), put(lamp, None, (0.044, 0, 0)))]
    # The back is raked in the same way, around the port and a dish for the cable.
    still += [on_back(fuse([c]), z=-0.010) for c in plain]
    port = filleted([(0.062, -0.20), (0.062, -0.07), (tiny - 0.020, 0.004)], [0, 0.09, 0], 9, 0.05)
    dish = filleted([(0.0004, -0.020), (0.100, -0.020), (0.102, -0.014), (0.134, -0.014), (0.136, -0.008), (0.168, -0.008), (0.170, -0.002), (big - 0.034, -0.002)], [0, 0.002, 0.002, 0.002, 0.002, 0.002, 0.002, 0], 1, 0.06)
    still += [on_back(c, 0, small, -0.006) for c in [trim(tiny, 0.022, 48), spun(port, 48, DARK), put(spun(filleted([(0.0004, 0), (0.0625, 0)], 0), 48, RUBBER), None, (0, 0, -0.19))]]
    still += [on_back(c, 0, low, -0.006) for c in [trim(big, 0.036, 64), spun(dish, 64, DARK)] + screws(big, 0.036, 8, 0.0078)]
    for side in (-1, 1):
        knurl = lambda r, w, i: r * (1 + np.where((i > 2) & (i < 9), 0.035 * np.sign(np.sin(w * 12)), 0))
        post = spun(filleted([(0.034, 0.0), (0.034, 0.006), (0.024, 0.009), (0.024, 0.044), (0.013, 0.050), (0.0004, 0.050)][::-1], [0, 0.002, 0.004, 0.003, 0.002, 0], 2), 48, COPPER, wave=knurl)
        still.append(on_back(post, side * 0.052, low, -0.026))
    # Four cones to stand on, each on a small disc.
    for x in (-0.205, 0.205):
        for y in (-0.145, 0.145):
            foot = spun(filleted([(0.0004, -0.078), (0.025, -0.078), (0.025, -0.067), (0.009, -0.067), (0.026, -0.016), (0.036, -0.012), (0.036, 0.004)], [0, 0.002, 0.002, 0.001, 0.004, 0.003, 0], 2), 24, COPPER, held=False)
            still.append(put(dress(foot, (0.5, 0.5), foot.nor), None, (x, y, -high / 2)))
    still = fuse(still)
    move_ = lambda t: fuse(big_(t)[1] + tiny_(t)[1])
    first = move_(0)
    all_ = fuse([still, first])
    up = np.array([0, 0, high / 2 + 0.078])
    all_.points = all_.points + up
    poses = [np.concatenate([still.points, move_(k / 12).points]) + up for k in range(12)]
    lathed = turned()
    mats = [clad(paint("Walnut", rough=0.38, coat=0.55, corners=False), walnut()),
            clad(paint("Lacquer", 0xeee2ca, rough=0.30, coat=0.8, corners=False), bump=raked((w, h), hearts, margin, 0.056)),
            clad(paint("Copper", 0xf0a06c, metal=1, rough=0.34, corners=False), bump=lathed),
            clad(paint("Rubber", 0x141418, rough=0.50, corners=False), bump=lathed),
            clad(paint("Cone", 0xe8915a, metal=1, rough=0.40, corners=False), bump=lathed),
            clad(paint("Dark metal", 0x33353c, metal=0.7, rough=0.40, corners=False), bump=lathed),
            paint("Ring of light", 0x30180a, rough=0.4, glow=0xffa24a, strength=1.1, played=1, corners=False)]
    ob = stand("Speaker", all_, mats)
    move(ob, poses, 0.5)
    return {"title": "Speaker", "poses": 12}


# ------------------------------------------------------------------- armillary

def arc(x, y, a, b, start, end, n=22):
    w = np.radians(np.linspace(start, end, n))
    return np.stack([x + a * np.cos(w), y + b * np.sin(w)], 1)


# Figures as an engraver cuts them: one or two strokes, 1 high.
FIGURES = {"0": [arc(0.3, 0.5, 0.26, 0.5, 0, 360)], "1": [[(0.12, 0.80), (0.33, 1), (0.33, 0)]],
           "2": [np.concatenate([arc(0.3, 0.73, 0.25, 0.27, 165, -35), [(0.04, 0), (0.57, 0)]])],
           "3": [np.concatenate([arc(0.28, 0.75, 0.24, 0.25, 155, -90), arc(0.28, 0.25, 0.27, 0.25, 90, -155)])],
           "4": [[(0.43, 0), (0.43, 1), (0.02, 0.29), (0.58, 0.29)]],
           "5": [np.concatenate([[(0.52, 1), (0.13, 1), (0.08, 0.54)], arc(0.28, 0.32, 0.27, 0.32, 128, -150)])],
           "6": [arc(0.30, 0.30, 0.26, 0.30, 0, 360), arc(0.66, 0.34, 0.62, 0.68, 112, 180)],
           "7": [[(0.04, 1), (0.56, 1), (0.22, 0)]], "8": [arc(0.3, 0.76, 0.20, 0.24, 0, 360), arc(0.3, 0.26, 0.26, 0.26, 0, 360)],
           "9": [arc(0.30, 0.70, 0.26, 0.30, 0, 360), arc(-0.06, 0.66, 0.62, 0.68, 292, 360)]}


def penned(shape, lines, wide):
    """How dark each pixel is under strokes, given as points in pixels. It repeats
    from side to side."""
    h, w = shape
    y, x = np.mgrid[0:h, 0:w] + 0.5
    ink = np.zeros(shape)
    for line in lines:
        line = np.asarray(line, float)
        for a, b in zip(line, line[1:]):
            d, l = b - a, max(1e-9, (b - a) @ (b - a))
            px, py = (x - a[0] + w / 2) % w - w / 2, y - a[1]
            t = np.clip((px * d[0] + py * d[1]) / l, 0, 1)
            ink = np.maximum(ink, np.clip(wide / 2 + 0.5 - np.hypot(px - t * d[0], py - t * d[1]), 0, 1))
    return ink


def cut(high, floor=63):
    """Relief in pixels as a normal map."""
    n = np.stack([(np.roll(high, 1, 1) - np.roll(high, -1, 1)) / 2, (np.roll(high, 1, 0) - np.roll(high, -1, 0)) / 2, np.ones_like(high)], -1)
    n = unit(n) * 0.5 + 0.5
    return np.concatenate([np.round(n[..., :2] * floor) / floor, np.ones(high.shape + (1,))], -1)


def engraved():
    """A quarter of a ring. Its lower half is a scale from 0 to 90, its upper half an
    ornament, and the seams between them are bare brass."""
    h, w = 128, 1024
    y, x = np.mgrid[0:h, 0:w] + 0.5
    line = lambda at, wide: np.clip(wide / 2 + 0.5 - np.abs(y - at), 0, 1)
    near = np.round(x / w * 90)
    away = np.abs(x / w * 90 - near) * w / 90
    long = np.where(near % 10 == 0, 17, np.where(near % 5 == 0, 13, 9))
    ticks = np.clip(np.where(near % 5 == 0, 0.8, 0.6) + 0.5 - away, 0, 1) * np.clip(9 + long - y + 0.5, 0, 1) * (y > 8)
    lines, tall = [], 17
    for k in range(1, 10):
        for i, c in enumerate(str(k * 10)):
            lines += [np.asarray(p) * tall + np.array([k * w / 9 - 11.5 + 13 * i, 33]) for p in FIGURES[c]]
    ink = np.maximum.reduce([ticks, line(8, 1.4), line(27.5, 1.0), line(55, 1.4), penned((h, w), lines, 2.0)])
    five = (x / w * 9 + 0.5) % 1 - 0.5
    five = np.minimum(np.abs(x / w * 9 % 1 - 0.5), 1) * w / 9
    ink = np.maximum(ink, np.clip(4.5 - five - np.abs(y - 41.5), 0, 1))
    # Two waves that cross, with a dot in each eye.
    t = x / w * 16 * math.pi
    for way in (1, -1):
        mid, slope = 96 + way * 13 * np.sin(t), 13 * 16 * math.pi / w * np.cos(t)
        ink = np.maximum(ink, np.clip(1.6 + 0.5 - np.abs(y - mid) / np.hypot(1, slope), 0, 1))
    eye = (x / w * 16 % 1 - 0.5) * w / 16
    ink = np.maximum.reduce([ink, np.clip(4.2 - np.hypot(eye, y - 96), 0, 1), line(72, 1.4), line(120, 1.4), line(76, 0.8), line(116, 0.8)])
    pillow = -0.17 * ((y % 64 - 32) / 32) ** 2 * 32
    worn = 0.5 + 0.5 * grain((h, w), (2, 16), 3, 5)
    c = mix(mix(W(0xe6b768), W(0xffdc98), worn[..., None]), W(0x24160a), (ink * 0.9)[..., None])
    return picture("Engraved", np.round(printed(c) * 21) / 21), picture("Engraved relief", cut(pillow - 1.5 * ink, 41), False)


def moons():
    """Half of the band of moons, from new to full, in gold on blue enamel."""
    h, w = 64, 1024
    y, x = np.mgrid[0:h, 0:w] + 0.5
    rng = np.random.default_rng(12)
    lit, rim = np.zeros((h, w)), np.zeros((h, w))
    for k in range(7):
        a, b = (x - k * w / 6) / 13.5, (y - h / 2) / 18.0
        r = np.hypot(a, b)
        edge = np.cos(math.pi * k / 6) * np.sqrt(np.maximum(0, 1 - b * b))
        lit = np.maximum(lit, np.clip((1 - r) * 13, 0, 1) * np.clip((a - edge) * 13 + 0.5, 0, 1))
        rim = np.maximum(rim, np.clip(1.3 - np.abs(r - 1) * 14, 0, 1))
    star = np.zeros((h, w))
    for k in range(6):
        a, b = np.abs(x - (k + 0.5) * w / 6) / 13, np.abs(y - h / 2) / 17
        star = np.maximum(star, np.clip((1 - (a ** 0.62 + b ** 0.62)) * 7, 0, 1))
    for _ in range(110):
        a, b, r = rng.uniform(0, w), rng.uniform(13, h - 13), rng.choice([0.7, 0.9, 1.5], p=[0.5, 0.35, 0.15])
        if abs((a / w * 6 + 0.25) % 0.5 - 0.25) > 0.11:
            star = np.maximum(star, np.clip(r + 0.5 - np.hypot(x - a, (y - b) * 0.75), 0, 1))
    side = np.minimum(y, h - y)
    near = np.abs(x / w * 36 - np.round(x / w * 36)) * w / 36
    ticks = np.clip(1.4 - near, 0, 1) * (side > 6) * (side < 10.5)
    gold = np.maximum.reduce([lit, rim, star, ticks, np.clip(4.5 - side, 0, 1), np.clip(1.1 - np.abs(side - 6.5), 0, 1)])
    blue = mix(W(0x0b1450), W(0x1d3f9a), np.clip(0.45 + 0.5 * grain((h, w), (2, 16), 4, 3), 0, 1)[..., None])
    g = gold[..., None]
    c, rough = mix(blue, W(0xf4c877), g), mix(0.16, 0.30, gold)
    glow = np.maximum(lit, star * 0.8)[..., None]
    return (picture("Moons", np.round(printed(c) * 23) / 23), picture("Moons relief", cut(gold * 1.1, 31), False),
            picture("Moons parts", np.stack([np.ones((h, w)), np.round(rough * 31) / 31, np.round(gold * 7) / 7], -1), False), picture("Moons shine", np.round(glow * W(0xffe2a8) * 15) / 15))


def marble(n=256):
    """Black marble with veins of gold."""
    a, b, c = grain(n, 3, 5, 21, 0.6), grain(n, 5, 5, 22, 0.6), grain(n, 2, 3, 23)
    vein = np.exp(-(np.abs(a) / 0.045) ** 2) * smooth(-0.3, 0.5, c) + 0.5 * np.exp(-(np.abs(b) / 0.03) ** 2) * smooth(0.0, 0.7, -c)
    k = mix(W(0x08080b), W(0x24232b), np.clip(0.5 + 0.6 * b, 0, 1)[..., None])
    k = mix(k, W(0xb98a48), np.clip(vein, 0, 1)[..., None] * 0.85)
    return picture("Marble", np.round(printed(k) * 23) / 23)


def band(inner, outer, low, high, n=48, bevel=0.0035, hoop=False, laps=4, material=0, plain=False, across=None):
    """A flat ring, or with `hoop` a band seen from its side, with soft edges. The scale
    lies on its upper or outer side, the ornament on the other. `across` says instead
    where in a picture the points of that side lie."""
    a, b, c, d, e = inner, outer, low, high, bevel
    sides = [[(a + e, d), (b - e, d)], [(b, d - e), (b, c + e)], [(b - e, c), (a + e, c)], [(a, c + e), (a, d - e)]]
    m = [(0, 1), (1, 0), (0, -1), (-1, 0)]
    if hoop:
        sides, m = [sides[k][::-1] for k in (1, 0, 3, 2)], [m[k] for k in (1, 0, 3, 2)]
    v = [0.02, 0.48, 0.5, 0.5, 0.52, 0.98, 1.0, 1.0]
    if across:
        t = np.linspace(0, 1, len(across))[:, None]
        sides[0] = list(np.array(sides[0][0]) * (1 - t) + np.array(sides[0][1]) * t)
        v = list(across) + [0.99] * 4 + [0.01] * 2
    q, m, w = np.concatenate(sides), np.array([k for k, s in zip(m, sides) for _ in s], float), np.arange(n) / n * TAU
    turn = lambda k: np.stack([k[None, :, 0] * np.cos(w)[:, None], k[None, :, 0] * np.sin(w)[:, None], np.broadcast_to(k[None, :, 1], (n, len(q)))], -1).reshape(-1, 3)
    clay = Clay(turn(q), grid(n, len(q), True, True), material)
    u = np.arange(n) / n
    # Across a mirror there and back, or figures that can be read from outside.
    u = 1 - np.abs(2 * u - 1) if across else (u - 0.5) * laps * (1 if hoop else -1)
    return outward(dress(clay, (0.3, 0.5) if plain else np.stack([np.repeat(u, len(q)), np.tile(v, n)], 1), turn(m)))


def armillary():
    heart, lean = np.array([0, 0, 1.12]), math.radians(23.5)
    pole = np.array([math.sin(lean), 0, math.cos(lean)])
    ENGRAVED, BRASS, ENAMEL, MARBLE, SUN, GEMS = range(6)
    up, tipped = facing((0, 0, 1)), facing(pole, (0, 1, 0))
    front = facing((0, -1, 0))   # a ring that stands upright and is seen from the front
    still, turning = [], []

    def polished(line, n, at=(0, 0, 0), way=None, material=BRASS):
        c = spun(line, n, material, held=False)
        return put(dress(c, (0.3, 0.5), c.nor) if material == BRASS else c, way, at)
    # What does not move: the meridian that carries the axis, and the horizon on its arms.
    still.append(put(band(0.600, 0.668, -0.012, 0.012, 80, 0.004), front, heart))
    still.append(put(band(0.690, 0.800, -0.011, 0.011, 88, 0.004), up, heart))
    axis = filleted([(0.0004, -0.735), (0.012, -0.728), (0.022, -0.705), (0.013, -0.684), (0.028, -0.676), (0.028, -0.664), (0.009, -0.655), (0.009, 0.655), (0.028, 0.664), (0.028, 0.676), (0.013, 0.684),
                     (0.026, 0.712), (0.012, 0.744), (0.007, 0.752), (0.0004, 0.800)], [0, 0.012, 0.016, 0.004, 0.003, 0.003, 0.002, 0.002, 0.003, 0.003, 0.004, 0.02, 0.004, 0.004, 0], 2, 0.14)
    still.append(polished(axis, 14, heart, tipped))
    foot = [(0.0, 0.0), (0.372, 0.0), (0.390, 0.014), (0.390, 0.040), (0.352, 0.058), (0.340, 0.082), (0.316, 0.092)]
    dome = [(0.296, 0.114), (0.262, 0.140), (0.150, 0.160), (0.112, 0.190), (0.100, 0.206)]
    still.append(polished(filleted(foot, [0, 0.004, 0.010, 0.012, 0.03, 0.008, 0], 3, 0.09), 60, material=MARBLE))
    still.append(polished(filleted(dome, [0, 0.03, 0.07, 0.03, 0], 4, 0.06), 60, material=MARBLE))
    still.append(polished(filleted([(0.300, 0.086), (0.322, 0.092), (0.326, 0.104), (0.316, 0.114), (0.288, 0.118)], [0, 0.006, 0.008, 0.006, 0], 3), 60))
    stem = [(0.094, 0.200), (0.114, 0.206), (0.116, 0.220), (0.098, 0.228), (0.056, 0.236), (0.040, 0.256), (0.052, 0.272), (0.086, 0.318), (0.060, 0.362), (0.030, 0.386), (0.026, 0.404), (0.058, 0.412), (0.058, 0.424), (0.036, 0.432),
            (0.030, 0.444), (0.040, 0.462), (0.0004, 0.464)]
    still.append(polished(filleted(stem, [0, 0.006, 0.006, 0.004, 0.02, 0.018, 0.01, 0.045, 0.04, 0.02, 0.008, 0.004, 0.004, 0.004, 0.008, 0.004, 0], 2, 0.04), 32))
    for k in range(4):
        w = TAU * (k + 0.5) / 4
        out = np.array([math.cos(w), math.sin(w), 0])
        path = spline([out * r + np.array([0, 0, z]) for r, z in ((0.030, 0.418), (0.11, 0.400), (0.24, 0.420), (0.42, 0.520), (0.60, 0.720), (0.715, 0.930), (0.745, 1.108))], 26)
        t = np.linspace(0, 1, 26)
        arm = tube(path, 0.0125 + 0.0065 * np.sin(t * math.pi) ** 1.5 + 0.004 * (1 - t) ** 6, 8, True, BRASS)
        still.append(dress(arm, (0.3, 0.5), arm.normals()))
        for r, z, size in ((0.11, 0.400, 0.026), (0.745, 1.092, 0.024)):
            t = np.linspace(-math.pi / 2, math.pi / 2, 8)
            bead = np.stack([np.maximum(np.cos(t), 0.004), np.sin(t)], 1)
            still.append(polished((bead * size, bead, t), 14, out * r + np.array([0, 0, z])))
    # The sun: a ball of light with short and long rays.
    core = ball(0.078, 2, SUN)
    core.glow = 0.86 + 0.14 * fbm(core.points * 26, 2, 4)
    still.append(put(dress(core, 0, unit(core.points)), None, heart))
    ways = ball(1.0, 1).points
    for k, way in enumerate(ways):
        long = 0.092 if k < 12 else 0.052
        ray = spun((np.array([(0.0165, 0.066), (0.0125, 0.082), (0.0004, 0.078 + long)]), np.array([(0.97, 0.25), (0.97, 0.25), (0.98, 0.2)]), np.zeros(3)), 5, SUN, held=False, glow=[0.42, 0.34, 0.05])
        still.append(put(dress(ray, 0, ray.nor), facing(way), heart))

    # What turns: the cage of circles with the band of moons, and two rings with a planet each.
    def turns(speed, *parts):
        turning.extend((put(c, tipped), speed) for c in parts)
    R, wide = 0.548, 0.026
    upright = lambda w: about((0, 0, 1), 0) @ facing((math.cos(w), math.sin(w), 0))
    cage = [put(band(0.516, 0.560, -0.007, 0.007, 48, 0.0028), upright(w)) for w in (0.0, math.pi / 2)]
    cage.append(band(R - 0.006, R + 0.012, -wide, wide, 48, 0.0028, hoop=True))
    for side in (-1, 1):
        for w, h in ((lean, 0.011), (math.pi / 2 - lean, 0.010)):
            r, z = 0.553 * math.cos(w), side * 0.553 * math.sin(w)
            cage.append(band(r - 0.005, r + 0.005, z - h, z + h, 40 if w < 1 else 28, 0.0028, hoop=True, material=BRASS, plain=True))
    cage.append(put(band(0.566, 0.578, -0.043, 0.043, 60, 0.003, hoop=True, material=ENAMEL, across=(0.03, 0.5, 0.97)), about((1, 0, 0), lean)))
    turns(1, *cage)
    for speed, r, w, size, color, way in ((-1, 0.425, 0.35, 0.040, 0xe9eef6, 1.1), (2, 0.300, -0.30, 0.030, 0xc2562f, 0.0)):
        ring_ = put(band(r - 0.024, r + 0.014, -0.0065, 0.0065, 44 if r > 0.4 else 36, 0.0026, laps=3 if r > 0.4 else 2), upright(way))
        gem = ball(size, 2, GEMS)
        gem.color = mix(W(color) * 0.55, W(color), smooth(-0.4, 0.5, fbm(gem.points * np.array([20, 20, 60]), 3, 2))[:, None])
        side = np.array([-math.sin(way), math.cos(way), 0])
        put(dress(gem, 0, unit(gem.points)), None, (side * math.cos(w) + np.array([0, 0, math.sin(w)])) * (r - 0.004))
        turns(speed, ring_, gem)
    still = fuse(still)
    count = 24

    def at(t):
        return np.concatenate([still.points] + [c.points @ about(pole, TAU * speed * t) + heart for c, speed in turning])
    whole = fuse([still] + [put(fuse([c]), None, heart) for c, _ in turning])
    gold, deep = engraved()
    color, relief_, parts, shine = moons()
    mats = [clad(paint("Engraved brass", metal=1, rough=0.33, corners=False), gold, deep),
            paint("Polished brass", 0xf2c574, metal=1, rough=0.22, corners=False),
            clad(paint("Moons", glow=0xffe2a8, strength=0.9, played=1, corners=False), color, relief_, parts, shine),
            clad(paint("Marble", rough=0.16, coat=0.7, corners=False), marble()),
            paint("Sun", 0xe08a2a, metal=1, rough=0.35, glow=0xffb04a, strength=4.2, played=0.75, corners=False),
            paint("Planets", rough=0.22, coat=1)]
    ob = stand("Armillary", whole, mats)
    move(ob, [at(k / count) for k in range(count)], 8)
    lamp = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "POINT"))
    lamp.data.energy, lamp.data.color, lamp.location = 30, light(0xffb45e), heart
    bpy.context.scene.collection.objects.link(lamp)
    return {"title": "Armillary", "poses": count}


models = {f.__name__: f for f in (mirrorball, crystal, speaker, armillary)}
