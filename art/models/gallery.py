"""The gallery: pieces that stand well by themselves, for the Exhibit."""
import math
import bpy
import numpy as np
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
    return ob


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


models = {f.__name__: f for f in (mirrorball,)}
