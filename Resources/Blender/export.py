"""Turns what is in a Blender file into one model for Cabin Studio.

    blender -b -Y --factory-startup FILE.blend --python export.py -- OUT.prop [name=...] [poses=N] [faces=N] [collection=NAME]

Files of other kinds (.fbx .glb .gltf .obj .stl .ply .usd .usdz .abc .dae) are
imported first: leave the .blend out and give in=FILE instead.

Everything that would show in a render is taken as it looks there, with its
modifiers, instances and geometry nodes. Materials are read from Principled
BSDF nodes. Colors that come from nodes a game engine cannot run are painted
onto the corners of the mesh. If something moves, the motion is kept as a few
poses. These float attributes on a mesh are used when they are there:
    glow   how much of the material's light a point gives off
    along  0 to 1 along a stem, for light that travels
    thin   how much light shines through
Lamps and empties come along as marks with a name, a place and a color.
"""
import json, math, os, struct, sys, tempfile
import bpy
import numpy as np

MAGIC = b"CABINPRP"
argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
out = next((a for a in argv if "=" not in a), "model.prop")
opt = dict(a.split("=", 1) for a in argv if "=" in a)


def stop(why):
    """Ends the import with a reason that the studio shows as it is."""
    print("CABIN stop", why, flush=True)
    sys.exit(3)


def load(path):
    kind = os.path.splitext(path)[1].lower()
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if kind == ".blend":
        bpy.ops.wm.open_mainfile(filepath=path, use_scripts=False)
    elif kind in (".glb", ".gltf"):
        bpy.ops.import_scene.gltf(filepath=path)
    elif kind == ".fbx":
        if hasattr(bpy.ops.wm, "fbx_import"):
            bpy.ops.wm.fbx_import(filepath=path)
        else:
            bpy.ops.import_scene.fbx(filepath=path)
    elif kind == ".obj":
        bpy.ops.wm.obj_import(filepath=path)
    elif kind == ".stl":
        bpy.ops.wm.stl_import(filepath=path)
    elif kind == ".ply":
        bpy.ops.wm.ply_import(filepath=path)
    elif kind in (".usd", ".usda", ".usdc", ".usdz"):
        bpy.ops.wm.usd_import(filepath=path)
    elif kind == ".abc":
        bpy.ops.wm.alembic_import(filepath=path)
    else:
        stop("Cabin Studio cannot read %s files" % kind)


# ---------------------------------------------------------------- materials

def upstream(socket):
    """The node behind a socket, past reroutes and simple color corrections."""
    seen = 0
    while socket is not None and socket.is_linked and seen < 12:
        node = socket.links[0].from_node
        if node.type == "REROUTE":
            socket = node.inputs[0]
        elif node.type in ("HUE_SAT", "GAMMA", "BRIGHTCONTRAST", "INVERT", "CURVE_RGB"):
            socket = node.inputs.get("Color")
        elif node.type in ("SEPARATE_COLOR", "SEPRGB"):
            socket = node.inputs[0]
        elif node.type == "NORMAL_MAP":
            socket = node.inputs.get("Color")
        else:
            return node
        seen += 1
    return None


def shader(material):
    """The surface that matters most: a Principled one if there is any."""
    if material is None or not material.node_tree:
        return None
    outputs = [n for n in material.node_tree.nodes if n.type == "OUTPUT_MATERIAL"]
    active = next((n for n in outputs if n.is_active_output), outputs[0] if outputs else None)
    if active is None or not active.inputs["Surface"].is_linked:
        return None
    todo, found = [active.inputs["Surface"].links[0].from_node], []
    while todo:
        node = todo.pop(0)
        if node.type in ("MIX_SHADER", "ADD_SHADER", "REROUTE", "GROUP"):
            for i in node.inputs:
                if i.type == "SHADER" and i.is_linked:
                    todo.append(i.links[0].from_node)
            if node.type == "GROUP" and node.node_tree:
                found += [n for n in node.node_tree.nodes if n.type == "BSDF_PRINCIPLED"]
        else:
            found.append(node)
    order = ["BSDF_PRINCIPLED", "BSDF_GLASS", "BSDF_REFRACTION", "BSDF_METALLIC", "BSDF_GLOSSY", "SUBSURFACE_SCATTERING", "BSDF_DIFFUSE", "BSDF_TRANSLUCENT", "EMISSION"]
    found.sort(key=lambda n: order.index(n.type) if n.type in order else 99)
    return found[0] if found else None


images, image_at = [], {}


def picture(node):
    """Keeps an image and returns its number."""
    im = getattr(node, "image", None)
    if im is None or im.size[0] == 0:
        return -1
    if im.name in image_at:
        return image_at[im.name]
    copy = im.copy()
    limit = int(opt.get("pixels", 1024))
    w, h = copy.size
    if max(w, h) > limit:
        k = limit / max(w, h)
        copy.scale(max(1, round(w * k)), max(1, round(h * k)))
    path = os.path.join(tempfile.mkdtemp(prefix="cabin"), "map.png")
    copy.filepath_raw, copy.file_format = path, "PNG"
    try:
        copy.save()
        data = open(path, "rb").read()
    except Exception as e:
        print("skipped image", im.name, e)
        return -1
    finally:
        bpy.data.images.remove(copy)
    image_at[im.name] = len(images)
    images.append(data)
    return image_at[im.name]


def describe(material):
    d = dict(name=material.name if material else "Plain", base=[0.8, 0.8, 0.8, 1], metal=0.0, rough=0.5, coat=0.0, kind=0,
             glow=[0, 0, 0], played=0.0, skin=[1, 1, 1], thin=0.0, film=[0, 1], maps=[-1, -1, -1, -1], double=True, paint=False, vertex="")
    if material is None:
        return d
    d["double"] = not material.use_backface_culling
    d["played"] = float(material.get("played", 0.0))
    node = shader(material)
    if node is None:
        d["base"] = list(material.diffuse_color)
        d["metal"], d["rough"] = float(material.metallic), float(material.roughness)
        return d

    def value(name, other=None):
        s = node.inputs.get(name)
        if s is None:
            return other
        v = s.default_value
        return list(v) if hasattr(v, "__len__") else float(v)

    color = "Base Color" if node.type == "BSDF_PRINCIPLED" else "Color"
    base = value(color, [0.8, 0.8, 0.8, 1])
    d["base"] = [base[0], base[1], base[2], 1]
    behind = upstream(node.inputs.get(color)) if node.inputs.get(color) else None
    if behind is not None:
        d["base"] = [1, 1, 1, 1]
        if behind.type == "TEX_IMAGE":
            d["maps"][0] = picture(behind)
        elif behind.type in ("ATTRIBUTE", "VERTEX_COLOR"):
            d["vertex"] = getattr(behind, "attribute_name", "") or getattr(behind, "layer_name", "")
        elif behind.type == "RGB":
            d["base"] = list(behind.outputs[0].default_value)[:3] + [1]
        else:
            d["paint"] = True
    if node.type == "BSDF_PRINCIPLED":
        d["metal"], d["rough"] = value("Metallic", 0.0), value("Roughness", 0.5)
        d["coat"] = min(1.0, value("Coat Weight", 0.0))
        d["base"][3] = value("Alpha", 1.0)
        if value("Transmission Weight", 0.0) > 0.4:
            d["kind"] = 1
        under = value("Subsurface Weight", 0.0)
        if under > 0:
            r = value("Subsurface Radius", [1, 0.2, 0.1])
            top = max(max(r[:3]), 1e-4)
            d["thin"] = min(1.0, under)
            d["skin"] = [min(1.0, base[i] * 0.6 + 0.4 * r[i] / top) for i in range(3)]
        film = value("Thin Film Thickness", 0.0)
        if film > 0:
            d["film"] = [min(1.0, film / 400), 1 + film / 400]
        light, strength = value("Emission Color", [0, 0, 0, 1]), value("Emission Strength", 0.0)
        behind = upstream(node.inputs.get("Emission Color")) if node.inputs.get("Emission Color") else None
        if behind is not None and behind.type == "TEX_IMAGE" and strength > 0:
            d["maps"][3], light = picture(behind), [1, 1, 1]
        d["glow"] = [light[i] * strength for i in range(3)]
        rough, metal = upstream(node.inputs.get("Roughness")), upstream(node.inputs.get("Metallic"))
        part = next((n for n in (rough, metal) if n is not None and n.type == "TEX_IMAGE"), None)
        if part is not None:
            d["maps"][2] = picture(part)
            if rough is not None:
                d["rough"] = 1.0
            if metal is not None:
                d["metal"] = 1.0
        bump = node.inputs.get("Normal")
        if bump is not None and bump.is_linked and bump.links[0].from_node.type == "NORMAL_MAP":
            behind = upstream(bump)
            if behind is not None and behind.type == "TEX_IMAGE":
                d["maps"][1] = picture(behind)
    elif node.type in ("BSDF_GLASS", "BSDF_REFRACTION"):
        d["kind"], d["rough"] = 1, value("Roughness", 0.0)
    elif node.type in ("BSDF_GLOSSY", "BSDF_METALLIC"):
        d["metal"], d["rough"] = 1.0, value("Roughness", 0.2)
    elif node.type == "EMISSION":
        s = value("Strength", 1.0)
        d["glow"], d["base"], d["kind"] = [min(20.0, c * s) for c in base[:3]], [0, 0, 0, 1], 2
    elif node.type in ("SUBSURFACE_SCATTERING", "BSDF_TRANSLUCENT"):
        d["thin"], d["skin"] = 0.8, base[:3]
    return d


# ------------------------------------------------------------------- shapes

def shown(dg):
    """Every mesh a render would show, in an order that stays the same."""
    only = opt.get("collection")
    wanted = None
    if only and only in bpy.data.collections:
        wanted = set(o.name for o in bpy.data.collections[only].all_objects)
    for inst in dg.object_instances:
        ob = inst.object
        if ob.type not in ("MESH", "CURVE", "SURFACE", "META", "FONT") or not inst.show_self:
            continue
        origin = ob.original
        top = inst.parent.original if inst.is_instance and inst.parent else origin
        if top.hide_render or (wanted is not None and top.name not in wanted):
            continue
        if origin.display_type in ("BOUNDS", "WIRE") and not inst.is_instance:
            continue
        yield ob, np.array(inst.matrix_world, dtype=np.float64)


def points(mesh, m):
    co = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3).astype(np.float64)
    p = co @ m[:3, :3].T + m[:3, 3]
    return np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1).astype(np.float32)


def upright(n):
    n = np.stack([n[:, 0], n[:, 2], -n[:, 1]], 1)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)


def normals(mesh, m):
    n = np.empty(len(mesh.loops) * 3, np.float32)
    mesh.corner_normals.foreach_get("vector", n)
    turn = np.linalg.inv(m[:3, :3]).T if abs(np.linalg.det(m[:3, :3])) > 1e-12 else m[:3, :3]
    if np.linalg.det(m[:3, :3]) < 0:
        turn = -turn
    return upright(n.reshape(-1, 3).astype(np.float64) @ turn.T).astype(np.float32)


def attribute(mesh, name, wide, vertex, other):
    """A named attribute at every corner, whatever it is stored on."""
    a = mesh.attributes.get(name)
    if a is None or a.domain not in ("POINT", "CORNER", "FACE") or len(a.data) == 0:
        return None
    if a.data_type in ("FLOAT_COLOR", "BYTE_COLOR"):
        v, key = np.empty(len(a.data) * 4, np.float32), "color"
        a.data.foreach_get(key, v)
        v = v.reshape(-1, 4)
    elif a.data_type == "FLOAT_VECTOR":
        v = np.empty(len(a.data) * 3, np.float32)
        a.data.foreach_get("vector", v)
        v = np.concatenate([v.reshape(-1, 3), np.ones((len(a.data), 1), np.float32)], 1)
    elif a.data_type in ("FLOAT", "INT", "BOOLEAN"):
        v = np.empty(len(a.data), np.float32)
        a.data.foreach_get("value", v)
        v = np.repeat(v[:, None], 4, 1)
    else:
        return None
    if a.domain == "POINT":
        v = v[vertex]
    elif a.domain == "FACE":
        total = np.empty(len(mesh.polygons), np.int32)
        mesh.polygons.foreach_get("loop_total", total)
        v = np.repeat(v, total, 0)
    return v[:, :wide]


def painted(ob, matrix, number):
    """Colors from node trees no game engine can run, painted at each corner."""
    dg = bpy.context.evaluated_depsgraph_get()
    mesh = bpy.data.meshes.new_from_object(ob, depsgraph=dg)
    copy = bpy.data.objects.new("cabin paint", mesh)
    bpy.context.scene.collection.objects.link(copy)
    copy.matrix_world = [list(r) for r in matrix]
    layer = mesh.color_attributes.new("cabin", "FLOAT_COLOR", "CORNER")
    mesh.color_attributes.active_color = layer
    mesh.color_attributes.render_color_index = list(mesh.color_attributes).index(layer)
    try:
        scene = bpy.context.scene
        scene.render.engine = "CYCLES"
        scene.cycles.samples, scene.cycles.device = 1, "CPU"
        for o in bpy.context.view_layer.objects:
            o.select_set(False)
        copy.select_set(True)
        bpy.context.view_layer.objects.active = copy
        bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, target="VERTEX_COLORS")
        v = np.empty(len(mesh.loops) * 4, np.float32)
        mesh.color_attributes["cabin"].data.foreach_get("color", v)
        return v.reshape(-1, 4)[:, :3]
    except Exception as e:
        print("could not paint", ob.name, e)
        return None
    finally:
        bpy.data.objects.remove(copy)
        bpy.data.meshes.remove(mesh)


def printed(c):
    """Light to sRGB, as the corner colors are stored."""
    c = np.clip(c, 0, 1)
    return np.where(c < 0.0031308, c * 12.92, 1.055 * np.power(np.maximum(c, 1e-9), 1 / 2.4) - 0.055)


def fold(n):
    e = n[:, :2] / np.maximum(np.abs(n).sum(1, keepdims=True), 1e-9)
    low = n[:, 2] < 0
    e[low] = (1 - np.abs(e[low][:, ::-1])) * np.where(e[low] >= 0, 1, -1)
    return e


def gather():
    dg = bpy.context.evaluated_depsgraph_get()
    materials, at, sets = [], {}, []

    def material(m):
        key = m.name if m else ""
        if key not in at:
            at[key] = len(materials)
            materials.append(describe(m))
        return at[key]

    first = 0
    for number, (ob, matrix) in enumerate(list((o, m) for o, m in shown(dg))):
        mesh = ob.to_mesh()
        if mesh is None or len(mesh.polygons) == 0:
            sets.append(None)
            ob.to_mesh_clear()
            continue
        mesh.calc_loop_triangles()
        tri = np.empty(len(mesh.loop_triangles) * 3, np.int32)
        mesh.loop_triangles.foreach_get("loops", tri)
        face = np.empty(len(mesh.loop_triangles), np.int32)
        mesh.loop_triangles.foreach_get("polygon_index", face)
        slot = np.empty(len(mesh.polygons), np.int32)
        mesh.polygons.foreach_get("material_index", slot)
        vertex = np.empty(len(mesh.loops), np.int32)
        mesh.loops.foreach_get("vertex_index", vertex)
        if np.linalg.det(matrix[:3, :3]) < 0:
            tri = tri.reshape(-1, 3)[:, ::-1].reshape(-1)
        slots = [material(m) for m in mesh.materials] or [material(None)]
        kind = np.array(slots, np.int32)[np.clip(slot, 0, len(slots) - 1)][face]
        used = set(kind.tolist())
        color = np.ones((len(mesh.loops), 3), np.float32)
        for k in used:
            if materials[k]["vertex"] or materials[k]["paint"]:
                corner = np.zeros(len(mesh.loops), bool)
                corner[tri.reshape(-1, 3)[kind == k].reshape(-1)] = True
                v = attribute(mesh, materials[k]["vertex"], 3, vertex, 1) if materials[k]["vertex"] else painted(ob, matrix, number)
                if v is not None and len(v) == len(color):
                    color[corner] = v[corner]
        uv = np.zeros((len(mesh.loops), 2), np.float32)
        if mesh.uv_layers.active:
            v = np.empty(len(mesh.loops) * 2, np.float32)
            mesh.uv_layers.active.uv.foreach_get("vector", v)
            uv = v.reshape(-1, 2)
            uv[:, 1] = 1 - uv[:, 1]
        extra = np.zeros((len(mesh.loops), 4), np.float32)
        extra[:, 0] = extra[:, 2] = extra[:, 3] = 1
        for i, name in enumerate(("glow", "along", "thin", "open")):
            v = attribute(mesh, name, 1, vertex, 1)
            if v is not None:
                extra[:, i] = v[:, 0]
        sets.append(dict(number=number, count=len(mesh.vertices), vertex=vertex, tri=tri, kind=kind, position=points(mesh, matrix),
                         normal=normals(mesh, matrix), uv=uv, color=color, extra=extra, baked="open" in mesh.attributes))
        ob.to_mesh_clear()
    return sets, materials


def moving():
    for ob in bpy.context.scene.objects:
        if ob.animation_data and (ob.animation_data.action or ob.animation_data.drivers):
            return True
        data = getattr(ob, "data", None)
        if data and getattr(data, "shape_keys", None) and data.shape_keys.animation_data:
            return True
    return any(m.type in ("CLOTH", "OCEAN", "WAVE", "SOFT_BODY", "MESH_CACHE", "MESH_SEQUENCE_CACHE") for ob in bpy.context.scene.objects for m in getattr(ob, "modifiers", []))


def marks():
    """Where the file has lamps and empties. A sun has no place, so it is left out."""
    out = []
    for ob in bpy.context.scene.objects:
        if ob.hide_render or ob.type not in ("LIGHT", "EMPTY") or (ob.type == "LIGHT" and ob.data.type == "SUN"):
            continue
        p, color = ob.matrix_world.translation, [0.0, 0.0, 0.0]
        if ob.type == "LIGHT":
            power = ob.data.energy * 2 ** getattr(ob.data, "exposure", 0.0)
            color = [float(c) * power for c in ob.data.color]
        out.append(dict(name=ob.name, at=[p.x, p.z, -p.y], color=color))
    return out[:64]


def lighten(sets):
    """Too many faces to play live: the largest meshes give up some first."""
    limit = int(opt.get("faces", 400000))
    total = sum(len(s["kind"]) for s in sets if s)
    if total <= limit:
        return False
    ratio = limit / total
    print("simplifying", total, "faces to", limit)
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH" and not ob.hide_render and len(ob.data.polygons) > 200:
            m = ob.modifiers.new("cabin", "DECIMATE")
            m.ratio = max(0.02, ratio)
    bpy.context.view_layer.update()
    return True


def main():
    if "in" in opt:
        load(opt["in"])
    scene = bpy.context.scene
    if "frame" in opt:
        scene.frame_set(int(opt["frame"]))
    sets, materials = gather()
    if lighten(sets):
        sets, materials = gather()
    kept = [s for s in sets if s]
    if not kept:
        stop("There is nothing to see in this file. Is everything hidden from renders?")
    offsets, total = [], 0
    for s in kept:
        offsets.append(total)
        total += len(s["vertex"])
    join = lambda key: np.concatenate([s[key] for s in kept])
    corner_point = np.concatenate([s["vertex"] + sum(len(x["position"]) for x in kept[:i]) for i, s in enumerate(kept)])
    position, normal, uv, color, extra = join("position"), join("normal"), join("uv"), join("color"), join("extra")
    tri = np.concatenate([s["tri"] + o for s, o in zip(kept, offsets)])
    kind = join("kind")
    # A corner belongs to a material, so it is stored once for each it touches.
    corner_kind = np.zeros(total, np.int32)
    corner_kind[tri] = np.repeat(kind, 3)

    poses = []
    frames = int(opt.get("poses", 24 if moving() else 0))
    if frames > 1:
        a, b = scene.frame_start, scene.frame_end
        frames = min(frames, max(2, b - a + 1))
        for i in range(frames):
            f = a + (b + 1 - a) * i / frames
            scene.frame_set(int(f), subframe=f - int(f))
            dg = bpy.context.evaluated_depsgraph_get()
            p, n, good = [], [], True
            for number, (ob, matrix) in enumerate(shown(dg)):
                s = sets[number] if number < len(sets) else None
                if s is None:
                    continue
                mesh = ob.to_mesh()
                if len(mesh.vertices) != s["count"] or len(mesh.loops) != len(s["vertex"]):
                    good = False
                else:
                    p.append(points(mesh, matrix))
                    n.append(normals(mesh, matrix))
                ob.to_mesh_clear()
                if not good:
                    break
            if not good or sum(len(x) for x in p) != len(position):
                print("the shape changes its number of points, so its motion is left out")
                poses = []
                break
            poses.append((np.concatenate(p), np.concatenate(n)))
        if poses and max(np.abs(p - poses[0][0]).max() for p, _ in poses) < 1e-5:
            poses = []

    every = np.concatenate([position] + [p for p, _ in poses]) if poses else position
    low, high = every.min(0), every.max(0)
    center, extent = (low + high) / 2, np.maximum((high - low) / 2, 1e-6)

    def packed(p):
        return np.clip(np.round((p - center) / extent * 32767), -32767, 32767).astype("<i2")

    at = packed(position)[corner_point]
    way = np.round(fold(normal.astype(np.float64)) * 32767).astype("<i2")
    paint = np.round(printed(color) * 255).astype(np.uint8)
    traits = np.round(np.clip(extra, 0, 1) * 255).astype(np.uint8)
    soft = np.round(uv * 2048).astype(np.int32)
    # Corners that say the same thing become one.
    rows = np.concatenate([at.astype(np.int32), (way // 64).astype(np.int32), paint.astype(np.int32), traits.astype(np.int32), soft, corner_kind[:, None]], 1)
    if poses:
        rows = np.concatenate([rows, corner_point[:, None].astype(np.int32)], 1)
    rows = np.ascontiguousarray(rows).view([("", rows.dtype)] * rows.shape[1]).ravel()
    _, chosen, where = np.unique(rows, return_index=True, return_inverse=True)
    where = where.reshape(-1)
    index = where[tri].reshape(-1, 3)
    good = (index[:, 0] != index[:, 1]) & (index[:, 1] != index[:, 2]) & (index[:, 2] != index[:, 0])
    index, kind = index[good], kind[good]
    # One run of triangles for each material, solid ones first. Points follow the
    # order they are used in, which the graphics processor's cache likes.
    order = np.argsort(kind, kind="stable")
    index, kind = index[order], kind[order]
    flat = index.reshape(-1)
    used, seen_at = np.unique(flat, return_index=True)
    rank = used[np.argsort(seen_at)]
    number = np.full(len(chosen), -1, np.int64)
    number[rank] = np.arange(len(rank))
    flat, chosen = number[flat].astype("<u4"), chosen[rank]

    count = len(chosen)
    corners = np.zeros(count, np.dtype([("at", "<i2", 4), ("normal", "<i2", 2), ("color", "u1", 4), ("extra", "u1", 4), ("uv", "<f2", 2)]))
    corners["at"][:, :3] = at[chosen]
    corners["normal"] = way[chosen]
    corners["color"][:, :3] = paint[chosen]
    corners["color"][:, 3] = traits[chosen][:, 3]
    corners["extra"][:, :3] = traits[chosen][:, :3]
    corners["extra"][:, 3] = np.clip(corner_kind[chosen], 0, 255)
    corners["uv"] = uv[chosen]
    motion = b""
    for p, n in poses:
        row = np.zeros((count, 4), "<i2")
        row[:, :3] = packed(p)[corner_point[chosen]]
        e = np.clip(np.round((fold(n[chosen].astype(np.float64)) + 1) * 127.5), 0, 255).astype(np.uint16)
        row[:, 3] = (e[:, 0] | (e[:, 1] << 8)).astype("<u2").view("<i2")
        motion += row.tobytes()

    parts = []
    for k in sorted(set(kind.tolist())):
        where = np.nonzero(kind == k)[0]
        parts.append(dict(material=int(k), start=int(where[0] * 3), count=int(len(where) * 3)))
    for m in materials:
        m.pop("vertex"), m.pop("paint")
        m["base"], m["glow"], m["skin"] = [float(x) for x in m["base"]], [float(x) for x in m["glow"]], [float(x) for x in m["skin"]]
    head = dict(version=1, name=opt.get("name") or os.path.splitext(os.path.basename(opt.get("in") or bpy.data.filepath or out))[0],
                center=[float(x) for x in center], extent=[float(x) for x in extent], corners=count, indices=len(flat), poses=len(poses),
                baked=all(s["baked"] for s in kept), seconds=(scene.frame_end + 1 - scene.frame_start) / max(1, scene.render.fps) if poses else 0,
                parts=parts, materials=materials, images=[len(i) for i in images], marks=marks())
    text = json.dumps(head, separators=(",", ":")).encode()
    text += b" " * (-(len(MAGIC) + 4 + len(text)) % 16)
    with open(out, "wb") as f:
        f.write(MAGIC + struct.pack("<I", len(text)) + text)
        f.write(corners.tobytes() + flat.tobytes() + motion + b"".join(images))
    print("CABIN wrote", out, count, "points", len(flat) // 3, "faces", len(poses), "poses", len(materials), "materials", len(images), "images", os.path.getsize(out) // 1024, "KB")


main()
