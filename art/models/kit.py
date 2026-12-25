"""Tools for building Cabin Studio's own models by script, in Blender.

A shape is a Clay: points, faces and what each point carries (color, glow,
along, thin). Shapes are swept, turned and blown up from curves with numpy,
joined, and handed to Blender as ordinary meshes with ordinary materials, so
every .blend opens and can be edited like any other.
"""
import math, os, sys
import bpy, bmesh
import numpy as np

TAU = math.tau
rng = np.random.default_rng(7)


def light(hexed):
    """A color from the web, in linear light."""
    c = np.array([(hexed >> 16) & 255, (hexed >> 8) & 255, hexed & 255]) / 255
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def mix(a, b, k):
    return a + (b - a) * k


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


# ---------------------------------------------------------------------- noise

def _hash(i):
    p = np.modf(np.abs(i * np.array([0.1031, 0.1030, 0.0973])))[0]
    p = p + (p * (p[..., [1, 0, 2]] + 33.33)).sum(-1, keepdims=True)
    return np.modf((p[..., 0] + p[..., 1]) * p[..., 2])[0]


def noise(p, seed=0.0):
    """Smooth noise from -1 to 1."""
    p = np.asarray(p, float) + 100.5 + seed * 17.13
    i = np.floor(p)
    f = p - i
    f = f * f * f * (f * (f * 6 - 15) + 10)
    n = 0
    for k in range(8):
        o = np.array([k & 1, k >> 1 & 1, k >> 2])
        w = np.prod(np.where(o, f, 1 - f), -1)
        n = n + w * _hash(i + o)
    return n * 2 - 1


def fbm(p, octaves=4, seed=0.0, gain=0.5):
    p, a, s = np.asarray(p, float), 1.0, 0
    for k in range(octaves):
        s = s + a * noise(p, seed + k)
        p, a = p * 2.03, a * gain
    return s


# ---------------------------------------------------------------------- shapes

class Clay:
    def __init__(self, points=None, faces=None, material=0, **carry):
        self.points = np.zeros((0, 3)) if points is None else np.asarray(points, float)
        self.faces = [] if faces is None else [tuple(int(i) for i in f) for f in faces]
        n = len(self.points)
        self.material = [material] * len(self.faces)
        self.color = np.ones((n, 3))
        self.glow, self.along, self.thin = np.zeros(n), np.zeros(n), np.ones(n)
        for k, v in carry.items():
            v = np.asarray(v, float)
            setattr(self, k, np.broadcast_to(v, (n, 3) if k == "color" else (n,)).copy())

    def copy(self):
        c = Clay(self.points.copy(), self.faces)
        c.material = list(self.material)
        c.color, c.glow, c.along, c.thin = self.color.copy(), self.glow.copy(), self.along.copy(), self.thin.copy()
        return c

    def __add__(self, other):
        c, n = self.copy(), len(self.points)
        c.points = np.concatenate([self.points, other.points])
        c.faces = self.faces + [tuple(i + n for i in f) for f in other.faces]
        c.material = self.material + other.material
        for k in ("color", "glow", "along", "thin"):
            setattr(c, k, np.concatenate([getattr(self, k), getattr(other, k)]))
        return c

    def move(self, *v):
        self.points = self.points + np.array(v, float)
        return self

    def scale(self, *v):
        self.points = self.points * (np.array(v, float) if len(v) == 3 else v[0])
        return self

    def turn(self, angle, axis="z", about=(0, 0, 0)):
        c, s = math.cos(angle), math.sin(angle)
        m = {"x": [[1, 0, 0], [0, c, -s], [0, s, c]], "y": [[c, 0, s], [0, 1, 0], [-s, 0, c]], "z": [[c, -s, 0], [s, c, 0], [0, 0, 1]]}[axis]
        self.points = (self.points - np.array(about)) @ np.array(m).T + np.array(about)
        return self

    def normals(self):
        n = np.zeros_like(self.points)
        for size in (3, 4):
            f = np.array([x for x in self.faces if len(x) == size], int)
            if len(f):
                p = self.points[f]
                w = np.cross(p[:, 1] - p[:, 0], p[:, 2] - p[:, 0]) if size == 3 else np.cross(p[:, 2] - p[:, 0], p[:, 3] - p[:, 1])
                for k in range(size):
                    np.add.at(n, f[:, k], w)
        return unit(n)

    def swell(self, amount):
        """Moves every point along its normal."""
        self.points = self.points + self.normals() * np.reshape(amount, (-1, 1) if np.ndim(amount) else (1, 1))
        return self


def join(parts):
    out = Clay()
    sizes = np.cumsum([0] + [len(p.points) for p in parts])
    out.points = np.concatenate([p.points for p in parts])
    for p, n in zip(parts, sizes):
        out.faces += [tuple(i + n for i in f) for f in p.faces]
        out.material += p.material
    for k in ("color", "glow", "along", "thin"):
        setattr(out, k, np.concatenate([getattr(p, k) for p in parts]))
    return out


def grid(nu, nv, wrap_u=False, wrap_v=False, start=0):
    """Faces between rows of points: nu rows of nv points."""
    f = []
    for i in range(nu if wrap_u else nu - 1):
        for j in range(nv if wrap_v else nv - 1):
            a, b = i * nv + j, i * nv + (j + 1) % nv
            c, d = ((i + 1) % nu) * nv + (j + 1) % nv, ((i + 1) % nu) * nv + j
            f.append((a + start, b + start, c + start, d + start))
    return f


def frames(path):
    """Directions along a curve that turn as little as possible."""
    path = np.asarray(path, float)
    t = unit(np.gradient(path, axis=0))
    side = np.cross(t[0], [0, 0, 1] if abs(t[0][2]) < 0.9 else [1, 0, 0])
    side = side / np.linalg.norm(side)
    sides = [side]
    for i in range(1, len(path)):
        s = sides[-1] - t[i] * np.dot(sides[-1], t[i])
        sides.append(s / max(1e-9, np.linalg.norm(s)))
    sides = np.array(sides)
    return t, sides, np.cross(t, sides)


def tube(path, radius, around=10, cap=True, material=0, flat=1.0, star=None, **carry):
    """A round thing along a curve. `star(angle, u)` gives other outlines."""
    path = np.asarray(path, float)
    n = len(path)
    r = np.broadcast_to(np.asarray(radius, float), (n,))
    _, a, b = frames(path)
    w = np.arange(around) / around * TAU
    u = np.linspace(0, 1, n)
    k = np.ones((n, around)) if star is None else np.array([[star(x, y) for x in w] for y in u])
    ring = path[:, None] + (a[:, None] * np.cos(w)[None, :, None] + b[:, None] * np.sin(w)[None, :, None] * flat) * (r[:, None] * k)[..., None]
    points, faces = ring.reshape(-1, 3), grid(n, around, wrap_v=True)
    along = np.repeat(u, around)
    if cap:
        points = np.concatenate([points, path[:1], path[-1:]])
        first, last = n * around, n * around + 1
        faces += [(first, (j + 1) % around, j) for j in range(around)]
        faces += [(last, (n - 1) * around + j, (n - 1) * around + (j + 1) % around) for j in range(around)]
        along = np.concatenate([along, [0, 1]])
    given = {"along": along}
    for key, v in carry.items():
        v = np.asarray(v, float)
        if v.ndim >= 1 and len(v) == n and not (key == "color" and v.ndim == 1):
            v = np.repeat(v, around, 0)
            if cap:
                v = np.concatenate([v, v[:1], v[-1:]])
        given[key] = v
    return Clay(points, faces, material, **given)


def lathe(profile, around=48, material=0, wave=None, **carry):
    """Turns a profile of (radius, height) around the z axis."""
    profile = np.asarray(profile, float)
    n = len(profile)
    w = np.arange(around) / around * TAU
    r, z = np.repeat(profile[:, 0:1], around, 1), np.repeat(profile[:, 1:2], around, 1)
    if wave is not None:
        u = np.repeat(np.linspace(0, 1, n)[:, None], around, 1)
        r, z = wave(r, z, np.repeat(w[None], n, 0), u)
    points = np.stack([r * np.cos(w), r * np.sin(w), z], -1).reshape(-1, 3)
    faces = [tuple(reversed(f)) for f in grid(n, around, wrap_v=True)]
    given = {"along": np.repeat(np.linspace(0, 1, n), around)}
    for key, v in carry.items():
        v = np.asarray(v, float)
        if v.ndim >= 1 and len(v) == n and not (key == "color" and v.ndim == 1):
            v = np.repeat(v, around, 0)
        given[key] = v
    return Clay(points, faces, material, **given)


def sheet(f, nu, nv, material=0, wrap_u=False, wrap_v=False, **carry):
    """A surface from a function of u and v, both 0 to 1, giving points."""
    u = np.arange(nu) / (nu if wrap_u else nu - 1)
    v = np.arange(nv) / (nv if wrap_v else nv - 1)
    uu, vv = np.meshgrid(u, v, indexing="ij")
    points = np.stack(np.broadcast_arrays(*f(uu, vv)), -1).reshape(-1, 3)
    given = {"along": uu.reshape(-1)}
    for key, w in carry.items():
        if callable(w):
            w = w(uu, vv)
            w = np.stack(np.broadcast_arrays(*w), -1).reshape(-1, 3) if key == "color" else np.broadcast_to(w, uu.shape).reshape(-1)
        given[key] = w
    return Clay(points, grid(nu, nv, wrap_u, wrap_v), material, **given)


def ball(radius=1.0, detail=3, material=0, **carry):
    """An even sphere."""
    g = (1 + 5 ** 0.5) / 2
    p = [(-1, g, 0), (1, g, 0), (-1, -g, 0), (1, -g, 0), (0, -1, g), (0, 1, g), (0, -1, -g), (0, 1, -g), (g, 0, -1), (g, 0, 1), (-g, 0, -1), (-g, 0, 1)]
    p = [np.array(x) / math.hypot(1, g) for x in p]
    f = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
         (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    for _ in range(detail):
        seen, out = {}, []

        def middle(a, b):
            key = (min(a, b), max(a, b))
            if key not in seen:
                m = p[a] + p[b]
                seen[key] = len(p)
                p.append(m / np.linalg.norm(m))
            return seen[key]
        for a, b, c in f:
            x, y, z = middle(a, b), middle(b, c), middle(c, a)
            out += [(a, x, z), (b, y, x), (c, z, y), (x, y, z)]
        f = out
    return Clay(np.array(p) * radius, f, material, **carry)


def spline(points, n, closed=False):
    """A smooth curve through the given points, evenly spaced."""
    p = np.asarray(points, float)
    if closed:
        p = np.concatenate([p[-1:], p, p[:2]])
    else:
        p = np.concatenate([2 * p[:1] - p[1:2], p, 2 * p[-1:] - p[-2:-1]])
    out = []
    for i in range(1, len(p) - 2):
        t = np.linspace(0, 1, 40, endpoint=False)[:, None]
        a, b, c, d = p[i - 1], p[i], p[i + 1], p[i + 2]
        out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t ** 2 + (3 * b - a - 3 * c + d) * t ** 3))
    out = np.concatenate(out + [p[-2:-1]])
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(out, axis=0), axis=1))])
    at = np.linspace(0, s[-1], n)
    return np.stack([np.interp(at, s, out[:, k]) for k in range(out.shape[1])], 1)


# ------------------------------------------------------------------- materials

def paint(name, base=0xffffff, metal=0.0, rough=0.5, coat=0.0, glow=0x000000, strength=0.0, played=0.0, skin=None, thin=0.0,
          film=0.0, glass=False, alpha=1.0, corners=True, closed=False):
    """An ordinary Principled material. With `corners` its color comes from the mesh.
    `closed` shapes are only seen from outside, so their insides are not drawn."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    b.inputs["Coat Weight"].default_value = coat
    b.inputs["Emission Color"].default_value = (*light(glow), 1)
    b.inputs["Emission Strength"].default_value = strength
    b.inputs["Alpha"].default_value = alpha
    if skin is not None:
        b.inputs["Subsurface Weight"].default_value = thin
        b.inputs["Subsurface Radius"].default_value = light(skin)
    if film:
        b.inputs["Thin Film Thickness"].default_value = film
    if glass:
        b.inputs["Transmission Weight"].default_value = 1
    if corners:
        a = m.node_tree.nodes.new("ShaderNodeAttribute")
        a.attribute_name = "Color"
        m.node_tree.links.new(a.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Base Color"].default_value = (*light(base), 1)
    m["played"] = played
    m.use_backface_culling = closed
    return m


def place(name, clay, materials, sharp=None):
    """Makes a Blender object of it."""
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(clay.points.tolist(), [], clay.faces)
    for m in materials:
        mesh.materials.append(m)
    mesh.polygons.foreach_set("material_index", np.array(clay.material, np.int32))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(mesh.polygons), bool))
    c = mesh.attributes.new("Color", "FLOAT_COLOR", "POINT")
    c.data.foreach_set("color", np.concatenate([clay.color, np.ones((len(clay.color), 1))], 1).astype(np.float32).reshape(-1))
    for k in ("glow", "along", "thin"):
        a = mesh.attributes.new(k, "FLOAT", "POINT")
        a.data.foreach_set("value", getattr(clay, k).astype(np.float32))
    if any(m.use_backface_culling for m in materials):
        # Closed shapes have to know their outside.
        b = bmesh.new()
        b.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(b, faces=[f for f in b.faces if materials[f.material_index].use_backface_culling])
        b.to_mesh(mesh)
        b.free()
    if sharp is not None:
        mesh.set_sharp_from_angle(angle=math.radians(sharp))
    mesh.validate()
    mesh.update()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def move(ob, poses, seconds=2.0):
    """Gives an object a shape key for each pose, played one after another."""
    ob.shape_key_add(name="Basis")
    n = len(poses)
    scene = bpy.context.scene
    scene.frame_start, scene.frame_end = 1, n
    scene.render.fps = max(1, round(n / seconds))
    for i, p in enumerate(poses):
        key = ob.shape_key_add(name="Pose %d" % (i + 1))
        key.data.foreach_set("co", np.asarray(p, np.float32).reshape(-1))
        for f, v in ((i, 0), (i + 1, 1), (i + 2, 0)):
            key.value = v
            key.keyframe_insert("value", frame=f)
    action = ob.data.shape_keys.animation_data.action
    curves = action.fcurves if hasattr(action, "fcurves") else [c for l in action.layers for s in l.strips for b in s.channelbags for c in b.fcurves]
    for c in curves:
        for k in c.keyframe_points:
            k.interpolation = "LINEAR"


def fresh():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.engine = "CYCLES"
