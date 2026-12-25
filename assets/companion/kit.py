"""Modelling kit for Mai: signed distance forms, sweeps, lathes, inlays and a photo studio.

Everything is plain numpy plus Blender's own API, so a form is a few numbers that
can be edited and rebuilt. Blender space: x right, y away from the viewer, z up.
"""
import math

import bpy
import numpy as np

# ---------------------------------------------------------------- numbers


def norm(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def smin(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0, 1)
    return b * (1 - h) + a * h - k * h * (1 - h)


def smax(a, b, k):
    return -smin(-a, -b, k)


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def spline(points, count, closed=False):
    """Centripetal Catmull-Rom through `points`, evenly spaced by length."""
    p = np.asarray(points, float)
    if closed:
        p = np.vstack([p[-1], p, p[0], p[1]])
    else:
        p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        p0, p1, p2, p3 = p[i - 1:i + 3]
        t0 = 0.0
        t1 = t0 + max(np.linalg.norm(p1 - p0), 1e-6) ** 0.5
        t2 = t1 + max(np.linalg.norm(p2 - p1), 1e-6) ** 0.5
        t3 = t2 + max(np.linalg.norm(p3 - p2), 1e-6) ** 0.5
        t = np.linspace(t1, t2, 48, endpoint=False)[:, None]
        a1 = (t1 - t) / (t1 - t0) * p0 + (t - t0) / (t1 - t0) * p1
        a2 = (t2 - t) / (t2 - t1) * p1 + (t - t1) / (t2 - t1) * p2
        a3 = (t3 - t) / (t3 - t2) * p2 + (t - t2) / (t3 - t2) * p3
        b1 = (t2 - t) / (t2 - t0) * a1 + (t - t0) / (t2 - t0) * a2
        b2 = (t3 - t) / (t3 - t1) * a2 + (t - t1) / (t3 - t1) * a3
        out.append((t2 - t) / (t2 - t1) * b1 + (t - t1) / (t2 - t1) * b2)
    out.append(p[-2][None])
    fine = np.vstack(out)
    length = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(fine, axis=0), axis=1))])
    want = np.linspace(0, length[-1], count)
    return np.stack([np.interp(want, length, fine[:, k]) for k in range(p.shape[1])], 1)


# ---------------------------------------------------------------- topology


def cube_sphere(n):
    """Unit directions on a cube sphere with shared edges, and its quads."""
    index, dirs, quads = {}, [], []
    grid = np.tan(np.linspace(-math.pi / 4, math.pi / 4, n + 1))
    axes = [((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((-1, 0, 0), (0, 0, 1), (0, 1, 0)),
            ((0, 1, 0), (0, 0, 1), (1, 0, 0)), ((0, -1, 0), (1, 0, 0), (0, 0, 1)),
            ((0, 0, 1), (1, 0, 0), (0, 1, 0)), ((0, 0, -1), (0, 1, 0), (1, 0, 0))]
    for f, u, v in axes:
        f, u, v = map(np.array, (f, u, v))
        ids = np.zeros((n + 1, n + 1), int)
        for i in range(n + 1):
            for j in range(n + 1):
                p = f + u * grid[i] + v * grid[j]
                key = tuple(np.round(p, 6) + 0.0)
                if key not in index:
                    index[key] = len(dirs)
                    dirs.append(p)
                ids[i, j] = index[key]
        for i in range(n):
            for j in range(n):
                quads.append((ids[i, j], ids[i + 1, j], ids[i + 1, j + 1], ids[i, j + 1]))
    return norm(np.array(dirs, float)), np.array(quads, int)


def radial(sdf, dirs, center=(0, 0, 0), reach=1.6):
    """Where each direction leaves the solid. The form must be visible from `center`."""
    c = np.asarray(center, float)
    lo, hi = np.zeros(dirs.shape[:-1]), np.full(dirs.shape[:-1], reach)
    for _ in range(40):
        mid = (lo + hi) / 2
        inside = sdf(c + dirs * mid[..., None]) < 0
        lo, hi = np.where(inside, mid, lo), np.where(inside, hi, mid)
    return c + dirs * ((lo + hi) / 2)[..., None]


# ---------------------------------------------------------------- objects


def mesh(name, verts, faces, mat=None, smooth=True, parent=None):
    data = bpy.data.meshes.new(name)
    data.from_pydata([tuple(map(float, v)) for v in verts], [], [tuple(map(int, f)) for f in faces])
    data.validate()
    data.update()
    if smooth:
        data.polygons.foreach_set("use_smooth", [True] * len(data.polygons))
    ob = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(ob)
    if mat:
        data.materials.append(mat)
    if parent:
        ob.parent = parent
    return ob


def ring_faces(rows, cols, flip=False):
    faces = []
    for i in range(rows - 1):
        for j in range(cols):
            a, b = i * cols + j, i * cols + (j + 1) % cols
            quad = (a, b, b + cols, a + cols)
            faces.append(quad[::-1] if flip else quad)
    return faces


def lathe_points(profile, seg=128):
    prof = np.asarray(profile, float)
    a = np.linspace(0, 2 * math.pi, seg, endpoint=False)
    r, z = prof[:, 0][:, None], prof[:, 1][:, None]
    return np.stack([r * np.cos(a), r * np.sin(a), np.broadcast_to(z, (len(prof), seg))], -1).reshape(-1, 3)


def lathe(name, profile, mat, seg=128, parent=None):
    """Turn a profile of (radius, height) points, listed from bottom to top."""
    return mesh(name, lathe_points(profile, seg), ring_faces(len(profile), seg), mat, parent=parent)


def frames(path):
    """Tangents with a frame that never twists along the path."""
    t = norm(np.gradient(path, axis=0))
    side = np.cross(t[0], (0, 1, 0))
    if np.linalg.norm(side) < 0.05:
        side = np.cross(t[0], (1, 0, 0))
    n = [side / np.linalg.norm(side)]
    for i in range(1, len(path)):
        v = n[-1] - t[i] * np.dot(n[-1], t[i])
        n.append(v / np.linalg.norm(v))
    n = np.array(n)
    return t, n, np.cross(t, n)


def tube(name, path, radius, mat, seg=48, caps=True, parent=None, section=None):
    """Sweep a circle along a path. `section(u, angle)` can reshape it."""
    path = np.asarray(path, float)
    r = np.broadcast_to(np.asarray(radius, float), (len(path),)).copy()
    if caps:  # Round off both ends.
        steps = np.linspace(0, math.pi / 2, 9)
        t, _, _ = frames(path)
        head = [path[0] - t[0] * r[0] * math.cos(a) for a in steps[:-1]]
        tail = [path[-1] + t[-1] * r[-1] * math.sin(a) for a in steps[1:]]
        r = np.concatenate([r[0] * np.sin(steps[:-1]) + 1e-4, r, r[-1] * np.cos(steps[1:]) + 1e-4])
        path = np.vstack([head, path, tail])
        mid_t, _, _ = frames(path[8:-8])
    t, n, b = frames(path)
    a = np.linspace(0, 2 * math.pi, seg, endpoint=False)
    scale = np.ones((len(path), seg)) if section is None else section(np.linspace(0, 1, len(path))[:, None], a[None])
    rr = r[:, None] * scale
    verts = path[:, None] + n[:, None] * (rr * np.cos(a))[..., None] + b[:, None] * (rr * np.sin(a))[..., None]
    return mesh(name, verts.reshape(-1, 3), ring_faces(len(path), seg), mat, parent=parent)


def surface_depth(sdf, x, z, start=-1.4, stop=0.3):
    """The first y, coming from the viewer, where the solid begins."""
    lo, hi = np.full(x.shape, start), np.full(x.shape, stop)
    ys = np.linspace(start, stop, 90)
    hit = np.full(x.shape, stop)
    before = np.full(x.shape, start)
    found = np.zeros(x.shape, bool)
    for a, y in zip(ys[:-1], ys[1:]):
        inside = sdf(np.stack([x, np.full(x.shape, y), z], -1)) < 0
        new = inside & ~found
        hit[new], before[new] = y, a
        found |= inside
    lo, hi = before, hit
    for _ in range(30):
        mid = (lo + hi) / 2
        inside = sdf(np.stack([x, mid, z], -1)) < 0
        hi, lo = np.where(inside, mid, hi), np.where(inside, lo, mid)
    return (lo + hi) / 2


def gradient(sdf, p, e=1e-3):
    g = np.stack([sdf(p + e * np.eye(3)[k]) - sdf(p - e * np.eye(3)[k]) for k in range(3)], -1)
    return norm(g)


def pill(w, h, count=96):
    a = np.linspace(0, 2 * math.pi, count, endpoint=False)
    r = min(w, h) / 2
    c, s = np.cos(a), np.sin(a)
    return np.stack([c * r + np.sign(c) * (w / 2 - r) * (np.abs(c) > 1e-6), s * r + np.sign(s) * (h / 2 - r) * (np.abs(s) > 1e-6)], 1)


def inlay(name, sdf, outline, center, mat, dome=0.012, rings=14, parent=None):
    """A domed bead set into the surface, following its curve."""
    o = np.asarray(outline, float)
    u = np.linspace(0, 1, rings) ** 0.8
    xz = np.asarray(center)[None, None] + o[None] * u[:, None, None]
    x, z = xz[..., 0], xz[..., 1]
    p = np.stack([x, surface_depth(sdf, x, z), z], -1)
    n = gradient(sdf, p)
    height = dome * np.sqrt(np.clip(1 - u ** 3, 0, 1))[:, None, None] - 0.002
    verts = (p + n * height).reshape(-1, 3)
    return mesh(name, verts, ring_faces(rings, len(o), flip=True), mat, parent=parent)


# ---------------------------------------------------------------- materials


def srgb(value):
    """A hex string or an sRGB triple, as linear RGBA."""
    if isinstance(value, str):
        value = [int(value.lstrip("#")[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in value[:3]) + (1.0,)


def nodes_of(mat):
    tree = mat.node_tree
    return tree, next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")


def material(name, color="#ffffff", rough=0.4, metal=0.0, coat=0.0, coat_rough=0.05, sheen=0.0,
             sss=0.0, emit=None, power=0.0, aniso=0.0, transmission=0.0, ior=1.5, film=0.0):
    mat = bpy.data.materials.new(name)
    if mat.node_tree is None:
        mat.use_nodes = True
    _, b = nodes_of(mat)
    b.inputs["Base Color"].default_value = srgb(color)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Coat Weight"].default_value = coat
    b.inputs["Coat Roughness"].default_value = coat_rough
    b.inputs["Sheen Weight"].default_value = sheen
    b.inputs["Sheen Roughness"].default_value = 0.45
    b.inputs["Subsurface Weight"].default_value = sss
    b.inputs["Subsurface Radius"].default_value = (0.12, 0.07, 0.05)
    b.inputs["Anisotropic"].default_value = aniso
    b.inputs["Transmission Weight"].default_value = transmission
    b.inputs["IOR"].default_value = ior
    b.inputs["Thin Film Thickness"].default_value = film
    if emit:
        b.inputs["Emission Color"].default_value = srgb(emit)
        b.inputs["Emission Strength"].default_value = power
    return mat


# ---------------------------------------------------------------- studio


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.preferences.addon_enable(module="cycles")
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "METAL"
    prefs.get_devices()
    for d in prefs.devices:
        d.use = d.type == "METAL"
    scene.cycles.device = "GPU"
    return scene


def softbox(name, position, target, size, power, color=(1, 1, 1)):
    light = bpy.data.lights.new(name, "AREA")
    light.shape = "RECTANGLE"
    light.size, light.size_y = size
    light.energy = power
    light.color = color
    ob = bpy.data.objects.new(name, light)
    ob.location = position
    direction = np.asarray(target, float) - np.asarray(position, float)
    from mathutils import Vector
    ob.rotation_euler = Vector(direction).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(ob)
    return ob


def studio(dark=False, paper="#FBF8F0", ink="#0E131D", haze=None):
    """One large key from the upper left, a cool edge from behind and a warm floor."""
    scene = bpy.context.scene
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    if world.node_tree is None:
        world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = srgb("#2A3448" if dark else paper)
    bg.inputs[1].default_value = 0.22 if dark else 0.66
    middle = (0, 0, 0.6)
    softbox("Key", (-2.7, -2.7, 4.0), middle, (1.9, 1.9), 165 if dark else 200, (1, 0.955, 0.9))
    softbox("Fill", (3.8, -2.4, 1.3), middle, (1.6, 3.0), 16 if dark else 40, (0.84, 0.91, 1))
    softbox("Edge", (2.7, 2.6, 2.6), middle, (0.9, 3.0), 260 if dark else 120, haze or (0.72, 0.84, 1))
    softbox("Hair", (-2.9, 2.4, 2.2), middle, (0.7, 2.6), 150 if dark else 50, (1, 0.88, 0.76))
    # A seamless sweep: floor that curves up behind the subject.
    path = [(-9.0, 0.0), (3.4, 0.0)] + [(3.4 + 2.2 * math.sin(a), 2.2 - 2.2 * math.cos(a)) for a in np.linspace(0, math.pi / 2, 24)] + [(5.6, 12.0)]
    verts, faces = [], []
    for y, z in path:
        verts += [(-14, y, z), (14, y, z)]
    for i in range(len(path) - 1):
        faces.append((2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2))
    mesh("Sweep", verts, faces, material("Sweep", ink if dark else paper, rough=0.8))
    return scene


def camera(target=(0, 0, 0.62), distance=7.5, height=0.8, lens=95, x=0.0):
    from mathutils import Vector
    cam = bpy.data.cameras.new("Camera")
    cam.lens = lens
    ob = bpy.data.objects.new("Camera", cam)
    ob.location = (x, -distance, target[2] + height)
    ob.rotation_euler = (Vector(target) - ob.location).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob
    return ob


def render(path, size=(640, 640), samples=96, transparent=False, exposure=0.0):
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = transparent
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.max_bounces = 8
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.view_settings.exposure = exposure
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
