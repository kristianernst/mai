"""Build friends.blend, bake occlusion, and pack the models for the app.

blender --background --factory-startup --python build.py -- [--no-blend]
Writes friends.blend here and build/orb-lab/friends.pack, ready for when they join the yeti.
"""
import json
import math
import os
import struct
import sys
import time

import bpy
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.dirname(HERE)]  # and the shared kit
import kit  # noqa: E402
import models as M  # noqa: E402

OUT = os.path.join(HERE, "..", "..", "..", "build", "orb-lab", "friends.pack")
START = time.time()


def say(*words):
    print(f"[{time.time() - START:5.1f}s]", *words, flush=True)


# ---------------------------------------------------------------- scene

scene = kit.reset()
scene.cycles.samples = 256
scene.render.bake.target = "VERTEX_COLORS"
world = bpy.data.worlds.new("Bake")
scene.world = world
world.light_settings.distance = 0.7


def folder(name):
    c = bpy.data.collections.new(name)
    scene.collection.children.link(c)
    return c


def place(name, p, faces, where, mats, slots):
    ob = kit.mesh(name, p, faces)
    scene.collection.objects.unlink(ob)
    where.objects.link(ob)
    used = sorted(set(int(s) for s in slots))
    for s in used:
        ob.data.materials.append(mats[s])
    face_slot = np.asarray(slots)[np.asarray([f[0] for f in faces])]
    ob.data.polygons.foreach_set("material_index", [used.index(int(s)) for s in face_slot])
    return ob


names = ["Main", "Second", "Trim", "Cream", "Ink", "Lining", "Wax", "Soft"]
swatch = {
    M.MAIN: dict(color="#7DBCE8", rough=0.42, coat=0.25, coat_rough=0.28, sss=0.18),
    M.SECOND: dict(color="#F2603F", rough=0.35, coat=0.6, coat_rough=0.1),
    M.TRIM: dict(color="#E2B25A", rough=0.2, metal=1.0),
    M.CREAM: dict(color="#FFF1DC", rough=0.32, coat=0.8, coat_rough=0.05),
    M.INK: dict(color="#10141C", rough=0.14, coat=1.0),
    M.LINING: dict(color="#FFE3C2", rough=0.45, coat=0.4, coat_rough=0.2),
    M.WAX: dict(color="#1B1C21", rough=0.34, coat=0.25, coat_rough=0.2),
    M.SOFT: dict(color="#7DBCE8", rough=0.5, coat=0.15, coat_rough=0.3),
}
mats = {k: kit.material(names[k], **v) for k, v in swatch.items()}


def bake(objects):
    """Occlusion per vertex, for the listed objects, as they stand together."""
    for ob in bpy.context.view_layer.objects:
        ob.select_set(False)
    out = []
    for ob in objects:
        attr = ob.data.color_attributes.new("AO", "FLOAT_COLOR", "POINT")
        ob.data.color_attributes.active_color = attr
        ob.select_set(True)
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.bake(type="AO")
        ob.select_set(False)
        flat = np.empty(len(ob.data.vertices) * 4, np.float32)
        ob.data.color_attributes["AO"].data.foreach_get("color", flat)
        out.append(flat.reshape(-1, 4)[:, 0].copy())
    return out


# ---------------------------------------------------------------- packing

blob = bytearray()


def append(data):
    while len(blob) % 16:
        blob.append(0)
    at = len(blob)
    blob.extend(data)
    return at


def oct16(n):
    n = n / np.abs(n).sum(-1, keepdims=True)
    xy = n[:, :2].copy()
    under = n[:, 2] < 0
    sign = np.where(xy >= 0, 1.0, -1.0)
    xy[under] = ((1 - np.abs(xy[:, ::-1])) * sign)[under]
    return np.round(np.clip(xy, -1, 1) * 32767).astype("<i2")


def vertices(p, n, ao, slot, u, v):
    """16 bytes each: position, occlusion, slot, normal, two numbers. Y is up, z faces you."""
    p, n = p[:, [0, 2, 1]] * (1, 1, -1), n[:, [0, 2, 1]] * (1, 1, -1)
    scale = float(np.abs(p).max()) * 1.0001
    data = np.zeros(len(p), dtype=[("p", "<i2", 3), ("ao", "u1"), ("slot", "u1"), ("n", "<i2", 2), ("uv", "<i2", 2)])
    data["p"] = np.round(p / scale * 32767)
    data["ao"] = np.round(np.clip(ao, 0, 1) * 255)
    data["slot"] = slot
    data["n"] = oct16(n)
    data["uv"][:, 0] = np.round(np.clip(u, -1, 1) * 32767)
    data["uv"][:, 1] = np.round(np.clip(v, -1, 1) * 32767)
    assert data.itemsize == 16
    return append(data.tobytes()), scale


def triangles(faces):
    f = np.asarray(faces, int)
    return np.concatenate([f[:, [0, 1, 2]], f[:, [0, 2, 3]]]) if f.shape[1] == 4 else f


def indices(faces, used=None):
    t = triangles(faces)
    if used is not None:  # Drop triangles that collapse to a line at the poles.
        a, b, c = used[t[:, 0]], used[t[:, 1]], used[t[:, 2]]
        t = t[np.linalg.norm(np.cross(b - a, c - a), axis=1) > 1e-10]
    assert t.max() < 65536
    return append(t.astype("<u2").tobytes()), int(t.size)


# ---------------------------------------------------------------- bodies

manifest = {"version": 1, "bodies": [], "parts": {}, "grid": {}}
bodies = folder("Bodies")
faces = M.grid_faces()
floor = kit.mesh("Bake floor", [(-3, -3, 0), (3, -3, 0), (3, 3, 0), (-3, 3, 0)], [(0, 1, 2, 3)])
foot = M.feet().arrays()
fittings = {}

for index, (name, make) in enumerate(M.BODIES):
    b = make()
    p = b["p"]
    n = M.grid_normals(p)
    slot = b.get("slot", np.full(p.shape[:2], M.MAIN))
    band = b.get("band", np.zeros(p.shape[:2]))
    flat = p.reshape(-1, 3)
    ob = place(name, flat, faces, bodies, mats, slot.reshape(-1))
    together = [ob]
    gap, forward, size = b["feet"]
    for s in (-1, 1):
        together.append(place(f"{name} foot", foot["p"] * size + (s * gap, forward, 0), foot["f"], bodies, mats, foot["slot"]))
    fit = None
    if name in M.FITTINGS:
        fit = M.FITTINGS[name]().arrays()
        together.append(place(f"{name} fittings", fit["p"], fit["f"], bodies, mats, fit["slot"]))
    for other in bpy.data.objects:  # Only this body casts occlusion on itself.
        other.hide_render = other not in together and other is not floor
    want = [ob] + ([together[-1]] if fit else [])
    ao = bake(want)
    at, scale = vertices(flat, n.reshape(-1, 3), ao[0], slot.reshape(-1), np.zeros(len(flat)), band.reshape(-1))
    if fit:
        a, s = vertices(fit["p"], fit["n"], ao[1], fit["slot"], fit["u"], fit["v"])
        i, c = indices(fit["f"], fit["p"])
        fittings[name] = [dict(vertex=a, scale=s, index=i, count=c)]

    # How far out the surface is, all the way round, at the height things are tied.
    from mathutils import Vector
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromPolygons([tuple(v) for v in flat], [tuple(map(int, f)) for f in faces])
    ring = []
    for k in range(64):
        a = -math.pi + k * M.TAU / 64  # 0 faces the viewer, turning towards +x.
        d = Vector((math.sin(a), -math.cos(a), 0))
        best = 0.0
        for dz in (-0.035, 0.0, 0.035):
            hit, _, _, dist = tree.ray_cast(Vector((0, 0, b["wrap"] + dz)) + d * 2, -d)
            best = max(best, 2 - dist if hit else 0)
        ring.append(round(best, 4))
    front, normal, _, _ = tree.ray_cast(Vector((0, -2, b["wrap"])), Vector((0, 1, 0)))
    low, top = b.get("fold", (0, 0))
    for x in ob, *together[1:]:
        x.location.x = (index - 3) * 1.35
    manifest["bodies"].append(dict(
        name=name, vertex=at, scale=scale, crown=b["crown"], neck=b["neck"], face=b["face"], ear=b["ear"], feet=b["feet"], floor=b["floor"],
        fold=[low, top], wrap=b["wrap"], ring=ring, chest=[round(-front.y, 4), round(normal.z, 4)], height=float(flat[:, 2].max()),
        move=[b[k] for k in ("belly", "ripple", "pleat", "flex", "swing", "rings")], fittings=fittings.get(name, [])))
    say(name, "occlusion", f"{ao[0].min():.2f}..{ao[0].max():.2f}")

pole = M.bulb()["p"].reshape(-1, 3)
manifest["grid"] = dict(vertices=len(pole), lods=[dict(zip(("index", "count"), indices(M.grid_faces(stride=s), pole))) for s in (1, 2, 4)])

# ---------------------------------------------------------------- parts

for title, group in (("Fittings", [("foot", M.feet)]), ("Toppers", M.TOPPERS), ("Wear", M.WEAR)):
    where = folder(title)
    for index, (name, make) in enumerate(group):
        levels = []
        for detail in (1.0, 0.34):
            M.DETAIL = detail
            a = make().arrays()
            ob = place(name if detail == 1 else f"{name} small", a["p"], a["f"], where, mats, a["slot"])
            for other in bpy.data.objects:
                other.hide_render = other is not ob
            flat_space = name in ("headphones", "cable")  # Wrapped later, so only its cups can occlude.
            ao = np.ones(len(a["p"])) if name == "cable" else bake([ob])[0]
            if name == "headphones":
                ao[a["v"] == 0] = 1
            at, scale = vertices(a["p"], a["n"], ao, a["slot"], a["u"], a["v"])
            i, c = indices(a["f"], a["p"])
            levels.append(dict(vertex=at, scale=scale, index=i, count=c))
            if detail == 1:
                ob.location = ((index - len(group) / 2 + 0.5) * 1.35, 0, 1.6 if title == "Toppers" else 2.6)
            else:
                bpy.data.objects.remove(ob)
        manifest["parts"][name] = levels
        say(name, [l["count"] // 3 for l in levels], "triangles")

# ---------------------------------------------------------------- patterns


def tile_noise(size, cells, seed):
    """Gradient noise that repeats at the edges."""
    rng = np.random.default_rng(seed)
    g = kit.norm(rng.normal(size=(cells, cells, cells, 3)))
    x = np.arange(size) / size * cells
    i, f = np.floor(x).astype(int), x - np.floor(x)
    w = f * f * f * (f * (f * 6 - 15) + 10)
    out = np.zeros((size, size, size))
    for cx in (0, 1):
        for cy in (0, 1):
            for cz in (0, 1):
                gg = g[np.ix_((i + cx) % cells, (i + cy) % cells, (i + cz) % cells)]
                dx, dy, dz = f[:, None, None] - cx, f[None, :, None] - cy, f[None, None, :] - cz
                dot = gg[..., 0] * dx + gg[..., 1] * dy + gg[..., 2] * dz
                wx = (w if cx else 1 - w)[:, None, None]
                wy = (w if cy else 1 - w)[None, :, None]
                wz = (w if cz else 1 - w)[None, None, :]
                out += dot * wx * wy * wz
    return out


def tile_cells(size, cells, seed):
    """Distance to the nearest of a repeating scatter of points, and that point's number."""
    rng = np.random.default_rng(seed)
    jitter = rng.random((cells, cells, cells, 3))
    name = rng.random((cells, cells, cells))
    x = np.arange(size) / size * cells
    grid = np.stack(np.meshgrid(x, x, x, indexing="ij"), -1)
    base = np.floor(grid).astype(int)
    best, who = np.full((size,) * 3, 9.0), np.zeros((size,) * 3)
    for dx in (-1, 0, 1):
        for dy in (-1, 0, 1):
            for dz in (-1, 0, 1):
                c = base + (dx, dy, dz)
                w = tuple(np.moveaxis(c % cells, -1, 0))
                d = np.linalg.norm(c + jitter[w] - grid, axis=-1)
                who = np.where(d < best, name[w], who)
                best = np.minimum(best, d)
    return best, who


SIZE = 64
slow = tile_noise(SIZE, 4, 1) + 0.5 * tile_noise(SIZE, 8, 2) + 0.25 * tile_noise(SIZE, 16, 3)
fine = tile_noise(SIZE, 16, 4) + 0.6 * tile_noise(SIZE, 32, 5)
dist, who = tile_cells(SIZE, 8, 6)
channels = [slow / (2.6 * slow.std()), fine / (2.6 * fine.std()), dist * 2 - 1, who * 2 - 1]
noise = np.stack([np.round(np.clip(c * 0.5 + 0.5, 0, 1) * 255) for c in channels], -1).astype("u1")
manifest["noise"] = dict(offset=append(noise.tobytes()), size=SIZE)

head = json.dumps(manifest, separators=(",", ":")).encode()
head += b" " * (-(len(head) + 12) % 16)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT, "wb") as f:
    f.write(struct.pack("<4sII", b"MAI3", 1, len(head)) + head + bytes(blob))
say("packed", f"{os.path.getsize(OUT) / 1e6:.2f} MB")

if "--no-blend" not in sys.argv:
    for ob in bpy.data.objects:
        ob.hide_render = False
    bpy.data.objects.remove(floor)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "friends.blend"), compress=True)
    say("saved", f"{os.path.getsize(os.path.join(HERE, 'friends.blend')) / 1e6:.2f} MB blend")
