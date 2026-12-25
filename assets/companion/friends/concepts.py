"""Eight directions for Mai on one sheet, each in light and dark.

blender --background --factory-startup --python concepts.py -- <out dir> [names] [size] [samples]
"""
import math
import os
import sys

import numpy as np

sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.dirname(os.path.dirname(os.path.abspath(__file__)))]  # and the shared kit
from kit import *  # noqa: E402,F403
import bpy  # noqa: E402

DIRS, QUADS = cube_sphere(72)
TAU = 2 * math.pi

# ---------------------------------------------------------------- materials


def add(tree, kind, **values):
    node = tree.nodes.new(kind)
    for key, value in values.items():
        if key.startswith("_"):
            setattr(node, key[1:], value)
        else:
            node.inputs[key.replace("_", " ")].default_value = value
    return node


def ramp(tree, stops):
    node = tree.nodes.new("ShaderNodeValToRGB")
    e = node.color_ramp.elements
    while len(e) > 1:
        e.remove(e[-1])
    e[0].position, e[0].color = stops[0][0], srgb(stops[0][1])
    for at, color in stops[1:]:
        s = e.new(at)
        s.color = srgb(color)
    return node


def vinyl(color, name="Vinyl"):
    return material(name, color, rough=0.42, coat=0.25, coat_rough=0.28, sss=0.18)


def lacquer(color, name="Lacquer"):
    return material(name, color, rough=0.35, coat=1.0, coat_rough=0.02, sss=0.05)


def brass(name="Brass", rough=0.2):
    return material(name, "#E2B25A", rough=rough, metal=1.0, coat=0.3, coat_rough=0.1)


def walnut():
    mat = material("Walnut", rough=0.38, coat=0.6, coat_rough=0.1)
    tree, b = nodes_of(mat)
    where = tree.nodes.new("ShaderNodeTexCoord")
    lay = add(tree, "ShaderNodeMapping", Location=(0.75, 1.15, 0.1), Rotation=(0.07, 0.12, 0.0), Scale=(1.0, 1.0, 0.16))
    rings = add(tree, "ShaderNodeTexWave", _wave_type="RINGS", _rings_direction="Z", _wave_profile="SAW",
                Scale=2.6, Distortion=2.6, Detail=2.0, **{"Detail_Scale": 1.1})
    fibre = add(tree, "ShaderNodeTexNoise", Scale=38.0, Detail=2.0)
    tone = ramp(tree, [(0.0, "#A8683A"), (0.45, "#8A4F2A"), (0.85, "#5E3119"), (1.0, "#4A2512")])
    grain = ramp(tree, [(0.35, "#D8D0C8"), (0.65, "#FFFFFF")])
    mix = add(tree, "ShaderNodeMix", _data_type="RGBA", _blend_type="MULTIPLY")
    mix.inputs[0].default_value = 0.8
    tree.links.new(where.outputs["Object"], lay.inputs["Vector"])
    tree.links.new(lay.outputs[0], rings.inputs["Vector"])
    tree.links.new(lay.outputs[0], fibre.inputs["Vector"])
    tree.links.new(rings.outputs["Fac"], tone.inputs[0])
    tree.links.new(fibre.outputs[0], grain.inputs[0])
    tree.links.new(tone.outputs[0], mix.inputs[6])
    tree.links.new(grain.outputs[0], mix.inputs[7])
    tree.links.new(mix.outputs[2], b.inputs["Base Color"])
    return mat


def tortoise():
    mat = material("Tortoise", rough=0.25, coat=1.0, coat_rough=0.03, sss=0.25)
    tree, b = nodes_of(mat)
    where = tree.nodes.new("ShaderNodeTexCoord")
    noise = add(tree, "ShaderNodeTexNoise", Scale=2.3, Detail=2.4, Distortion=1.5)
    tone = ramp(tree, [(0.36, "#2A0D06"), (0.47, "#6E2609"), (0.56, "#C8641A"), (0.68, "#F0A53C")])
    tree.links.new(where.outputs["Object"], noise.inputs["Vector"])
    tree.links.new(noise.outputs[0], tone.inputs[0])
    tree.links.new(tone.outputs[0], b.inputs["Base Color"])
    return mat


def pearl(base="#FFF6EA", dark="#D9C4B4"):
    mat = material("Pearl", rough=0.22, metal=0.2, coat=1.0, coat_rough=0.03, film=380)
    tree, b = nodes_of(mat)
    where = tree.nodes.new("ShaderNodeTexCoord")
    warp = add(tree, "ShaderNodeTexNoise", Scale=2.6, Detail=1.5, Distortion=1.2)
    times = add(tree, "ShaderNodeMath", _operation="MULTIPLY")
    times.inputs[1].default_value = 9.0
    part = add(tree, "ShaderNodeMath", _operation="FRACT")
    tone = ramp(tree, [(0.0, dark), (0.35, "#F0DFD2"), (0.8, base), (1.0, "#FFFFFF")])
    tree.links.new(where.outputs["Object"], warp.inputs["Vector"])
    tree.links.new(warp.outputs[0], times.inputs[0])
    tree.links.new(times.outputs[0], part.inputs[0])
    tree.links.new(part.outputs[0], tone.inputs[0])
    tree.links.new(tone.outputs[0], b.inputs["Base Color"])
    return mat


INK = "#10141C"


def eye_ink():
    return material("Eye", INK, rough=0.12, coat=1.0, coat_rough=0.02)


def eye_light(color="#FFF6E2"):
    return material("Eye", color, rough=0.3, emit=color, power=1.6)


# ---------------------------------------------------------------- parts


def solid(name, sdf, mat, center=(0, 0, 0.5)):
    return mesh(name, radial(sdf, DIRS, center), QUADS, mat)


def eyes(sdf, z, mat, gap=0.132, w=0.075, h=0.2, x=0.0, dome=0.014):
    for s in (-1, 1):
        inlay("Eye", sdf, pill(w, h), (x + s * gap, z), mat, dome=dome)


def feet(mat, gap=0.17, y=-0.12, r=(0.115, 0.15, 0.075)):
    for s in (-1, 1):
        v = DIRS * np.array(r)
        v[:, 2] = np.maximum(v[:, 2], -r[2] * 0.55)
        v += (s * gap, y, r[2] * 0.55)
        mesh("Foot", v, QUADS, mat)


def ellipsoid(p, c, r):
    q = p - np.asarray(c, float)
    r = np.asarray(r, float)
    k0 = np.linalg.norm(q / r, axis=-1)
    k1 = np.maximum(np.linalg.norm(q / (r * r), axis=-1), 1e-9)
    return k0 * (k0 - 1) / k1


def capsule(p, a, b, r):
    a, b = np.asarray(a, float), np.asarray(b, float)
    pa, ba = p - a, b - a
    h = np.clip((pa @ ba) / (ba @ ba), 0, 1)
    return np.linalg.norm(pa - h[..., None] * ba, axis=-1) - r


def rounded_box(p, half, r):
    q = np.abs(p) - np.asarray(half, float)
    return np.linalg.norm(np.maximum(q, 0), axis=-1) + np.minimum(q.max(-1), 0) - r


# ---------------------------------------------------------------- directions


def horn(path, mouth, mat_out, mat_in, throat=0.045, petals=8, scallop=0.05, thickness=0.016, flare=3.2):
    """A morning glory horn. Petals grow out of a round throat."""
    n = 90
    path = spline(path, n)
    u = np.linspace(0, 1, n)
    r = throat + (mouth - throat) * (0.10 * u + 0.90 * u ** flare)

    def section(v, a):
        k = step(0.45, 1.0, v)
        return 1 + scallop * k * (np.abs(np.cos(a * petals / 2)) * 2 - 1.1)
    outer = tube("Horn", path, r, mat_out, seg=192, caps=False, section=section)
    inner = tube("Horn inside", path + 0, np.maximum(r - thickness, 0.004), mat_in, seg=192, caps=False,
                 section=lambda v, a: section(v, a) * (1 - 0.018 * step(0.4, 1, v) * (np.abs(np.sin(a * petals / 2)) ** 6)))
    # A rolled lip joins the two skins.
    t, nn, b = frames(path)
    a = np.linspace(0, TAU, 192, endpoint=False)
    k = section(np.array([[1.0]]), a[None])[0]
    lip = path[-1] + nn[-1] * ((r[-1] - thickness / 2) * k * np.cos(a))[:, None] + b[-1] * ((r[-1] - thickness / 2) * k * np.sin(a))[:, None]
    loop = np.vstack([lip, lip[:1]])
    tube("Lip", loop, thickness * 0.95, mat_out, seg=16, caps=False)
    return outer, inner


def bloom(dark):
    """A seed that grew a gramophone horn."""
    skin = vinyl("#7DBCE8" if not dark else "#5FA6DE")
    cream = material("Cream", "#FFE3C2", rough=0.45, coat=0.4, coat_rough=0.2, sss=0.2)

    def sdf(p):
        body = ellipsoid(p, (0, 0, 0.43), (0.50, 0.46, 0.41))
        return smin(body, capsule(p, (0, 0.02, 0.7), (0.0, 0.02, 0.92), 0.05), 0.24)
    solid("Body", sdf, skin, (0, 0, 0.45))
    eyes(sdf, 0.45, eye_ink(), gap=0.14, w=0.08, h=0.21)
    feet(skin)
    horn([(0, 0.02, 0.84), (0.0, 0.03, 0.98), (0.06, 0.05, 1.12), (0.17, 0.0, 1.2), (0.30, -0.14, 1.25)], 0.33, skin, cream)
    lathe("Ferrule", [(0.0, 0.86), (0.066, 0.86), (0.078, 0.875), (0.078, 0.905), (0.066, 0.92), (0.0, 0.92)], brass())


def fortyfive(dark):
    """A plump record with its tone arm swept over like a fringe."""
    wax = material("Wax", "#1B1C21", rough=0.34, coat=0.25, coat_rough=0.2, aniso=0.92)
    tree, b = nodes_of(wax)
    spin = add(tree, "ShaderNodeTangent", _direction_type="RADIAL", _axis="Y")
    tree.links.new(spin.outputs[0], b.inputs["Tangent"])
    mid, big, half, edge = 0.585, 0.50, 0.125, 0.115

    def sdf(p):
        r = np.sqrt(p[..., 0] ** 2 + (p[..., 2] - mid) ** 2)
        q = np.stack([r - (big - edge), np.abs(p[..., 1]) - (half - edge)], -1)
        d = np.minimum(q.max(-1), 0) + np.linalg.norm(np.maximum(q, 0), axis=-1) - edge
        for ring in (0.315, 0.375, 0.435):  # The gaps between songs.
            d = d + 0.006 * np.exp(-((r - ring) / 0.006) ** 2)
        return d
    prof_r = np.linspace(0, 1, 260)
    # Turned on a lathe that points at the viewer, so the grooves stay round.
    a = np.linspace(0, TAU, 256, endpoint=False)
    outline = np.stack([np.cos(a), np.sin(a)], 1)
    rows = []
    for face in (-1, 1):
        rr = np.concatenate([np.linspace(0.0, 0.29, 8), np.linspace(0.295, big - 0.012, 150)])
        y = surface_depth(sdf, rr, np.full(rr.shape, mid), start=-0.6, stop=0.0)
        rows.append(np.stack([rr, y * (1 if face < 0 else -1)], 1))
    round_edge = np.array([[big - edge + edge * math.cos(t), edge * math.sin(t) - 0 + math.copysign(half - edge, math.sin(t))] for t in np.linspace(-1.1, 1.1, 40)])
    prof = np.vstack([rows[0], round_edge, rows[1][::-1]])
    prof = prof[np.r_[True, np.linalg.norm(np.diff(prof, axis=0), axis=1) > 1e-4]]
    v = np.stack([prof[:, 0][:, None] * outline[:, 0], np.broadcast_to(prof[:, 1][:, None], (len(prof), 256)), prof[:, 0][:, None] * outline[:, 1]], -1)
    body = mesh("Record", v.reshape(-1, 3), ring_faces(len(prof), 256, flip=True), wax)
    body.location = (0, 0, mid)
    label = lambda p: sdf(p) - 0.004  # noqa: E731
    inlay("Label", sdf, outline * 0.275, (0, mid), lacquer("#F2603F"), dome=0.007, rings=30)
    eyes(label, mid, eye_ink(), gap=0.1, w=0.066, h=0.176, dome=0.014)
    feet(material("Rubber", "#26272C", rough=0.6), gap=0.13, y=-0.04, r=(0.1, 0.14, 0.075))
    metal = material("Nickel", "#E9E2D4", rough=0.16, metal=1.0)
    arm = spline([(0.36, 0.13, 0.88), (0.42, 0.09, 1.04), (0.33, -0.07, 1.16), (0.12, -0.19, 1.13), (-0.10, -0.215, 1.02)], 90)
    tube("Arm", arm, 0.019, metal)
    solid_at(lambda p: rounded_box(p, (0.022, 0.022, 0.05), 0.032), material("Pivot", "#F7EFE2", rough=0.3, coat=1.0), (0.36, 0.12, 0.89), math.radians(20))
    shell = lambda p: rounded_box(p, (0.055, 0.012, 0.024), 0.017)  # noqa: E731
    solid_at(shell, material("Shell", "#F7EFE2", rough=0.3, coat=1.0), arm[-1] + np.array([-0.045, 0.0, -0.026]), math.radians(-30))
    solid_at(lambda p: rounded_box(p, (0.018, 0.016, 0.012), 0.01), lacquer("#F2603F"), arm[-1] + np.array([-0.07, 0.03, -0.045]), math.radians(-30))


def solid_at(sdf, mat, at, turn=0.0, name="Part"):
    q = radial(sdf, DIRS)
    c, s = math.cos(turn), math.sin(turn)
    rot = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    return mesh(name, q @ rot.T + np.asarray(at, float), QUADS, mat)


def squeeze(dark):
    """A concertina that breathes to talk."""
    cap = lacquer("#FFF1DC")
    fold = material("Folds", "#E23E57", rough=0.5, sheen=0.3, sss=0.06)
    trim = brass()
    low, top, count = 0.10, 0.60, 7

    def sdf(p):
        return ellipsoid(p, (0, 0, top + 0.03), (0.435, 0.405, 0.47))
    v = radial(lambda p: smax(sdf(p), top + 0.02 - p[..., 2], 0.05), DIRS, (0, 0, top + 0.2))
    mesh("Cap", v, QUADS, cap)
    prof = [(0, low)]
    for i in range(count * 18 + 1):
        u = i / (count * 18)
        saw = abs((u * count) % 1 - 0.5) * 2  # 1 at a valley, 0 at a crest
        prof.append((0.445 - 0.085 * step(0, 1, saw) - 0.012 * math.sin(math.pi * u), low + u * (top - low)))
    prof.append((0, top))
    lathe("Bellows", prof, fold, seg=160).scale = (1, 0.93, 1)
    lathe("Base", [(0, 0.045), (0.37, 0.045), (0.425, 0.06), (0.44, 0.085), (0.43, 0.11), (0.39, 0.12), (0, 0.12)], cap).scale = (1, 0.93, 1)
    ring = [(0.41, top - 0.012), (0.440, top - 0.006), (0.447, top + 0.008), (0.440, top + 0.022), (0.41, top + 0.028)]
    lathe("Trim", ring, trim, seg=160).scale = (1, 0.93, 1)
    eyes(sdf, top + 0.215, eye_ink(), gap=0.115, h=0.18, w=0.07)
    feet(trim, gap=0.22, y=-0.2, r=(0.05, 0.05, 0.05))
    for k in range(-1, 2):
        x = k * 0.1
        z = top + 0.03 + 0.47 * math.sqrt(1 - (x / 0.435) ** 2)
        lathe("Button", [(0, -0.02), (0.027, -0.02), (0.03, 0.014), (0.02, 0.026), (0, 0.028)], trim, seg=40).location = (x, 0.0, z)


def tempo(dark):
    """A metronome that keeps its own time."""
    wood = walnut()

    def sdf(p):
        z = p[..., 2]
        k = np.interp(z, [0.0, 0.25, 0.6, 0.95, 1.1], [0.455, 0.415, 0.315, 0.205, 0.16])
        q = np.stack([np.abs(p[..., 0]) / k, np.abs(p[..., 1]) / (k * 0.9)], -1)
        side = ((q ** 3.4).sum(-1) ** (1 / 3.4) - 1) * k * 0.8
        return smax(smax(side, z - 0.98, 0.12), 0.035 - z, 0.09)
    solid("Body", sdf, wood, (0, 0, 0.42))
    eyes(sdf, 0.47, eye_light(), gap=0.105, w=0.066, h=0.18)
    feet(brass(), gap=0.24, y=-0.2, r=(0.07, 0.07, 0.06))
    metal = brass(rough=0.14)
    lean = 0.30
    base, tip = np.array([0, 0, 0.93]), np.array([math.sin(lean) * 0.52, 0, 0.93 + math.cos(lean) * 0.52])
    tube("Rod", np.linspace(base, tip, 12), 0.0145, metal, seg=24)
    q = radial(lambda p: rounded_box(p * np.array([1 + 0.0, 1, 1]), (0.05, 0.022, 0.045), 0.03), DIRS)
    q[:, 0] *= 1 - 1.6 * q[:, 2]
    c, s = math.cos(lean), math.sin(lean)
    rot = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
    mesh("Weight", q @ rot.T + base + (tip - base) * 0.72, QUADS, lacquer("#F3A33C"))
    lathe("Ferrule", [(0, 0.945), (0.052, 0.945), (0.058, 0.965), (0.045, 0.99), (0, 0.995)], metal)


def plectrum(dark):
    """A guitar pick with cans on."""
    shell = tortoise()
    # Three long arcs, then a generous radius: the shape of a well used pick.
    left, right, tip, soft = np.array([-0.215, 0.80]), np.array([0.215, 0.80]), np.array([0.0, 0.315]), 0.235

    def arc(a, b, bow):
        m, e = (a + b) / 2, b - a
        n = np.array([-e[1], e[0]]) / np.linalg.norm(e)
        if n @ (np.array([0, 0.62]) - m) < 0:
            n = -n
        half = np.linalg.norm(e) / 2
        r = (half * half + bow * bow) / (2 * bow)
        return m + n * (r - bow), r
    arcs = [arc(left, right, 0.045), arc(right, tip, 0.05), arc(tip, left, 0.05)]

    def outline(x, z):
        q = np.stack([x, z], -1)
        d = [np.linalg.norm(q - c, axis=-1) - r for c, r in arcs]
        return smax(smax(d[0], d[1], 0.12), d[2], 0.12) - soft

    def sdf(p):
        d = outline(p[..., 0], p[..., 2])
        deep = np.clip(-d / 0.33, 0, 1)
        half = 0.215 * np.sqrt(np.clip(1 - (1 - deep) ** 2.3, 0, 1))
        return np.maximum(d, np.abs(p[..., 1]) - half)
    solid("Pick", sdf, shell, (0, 0, 0.66))
    eyes(sdf, 0.70, eye_light(), gap=0.13)
    feet(material("Foot", "#2A0D06", rough=0.3, coat=1), gap=0.105, y=-0.05, r=(0.09, 0.13, 0.085))
    cream = lacquer("#FFF1DC")
    pad = material("Pad", "#3A2219", rough=0.7, sheen=0.5)
    band = spline([(-0.475, 0, 0.84), (-0.475, 0, 0.98), (-0.33, 0, 1.13), (0, 0, 1.19), (0.33, 0, 1.13), (0.475, 0, 0.98), (0.475, 0, 0.84)], 90)
    tube("Band", band, 0.026, cream, section=lambda u, a: 1 + 0.9 * np.abs(np.sin(a)) ** 2)
    for s in (-1, 1):
        for name, prof, mat in (("Cushion", [(0, 0), (0.12, 0), (0.145, 0.03), (0.135, 0.065), (0, 0.07)], pad),
                                ("Cup", [(0, 0.06), (0.132, 0.06), (0.14, 0.085), (0.12, 0.125), (0.05, 0.142), (0, 0.144)], cream)):
            ob = lathe(name, prof, mat, seg=96)
            ob.rotation_euler = (0, s * math.pi / 2, 0)
            ob.location = (s * 0.405, 0, 0.82)


def lyre(dark):
    """Horns strung like a lyre, which ring when Mai speaks."""
    skin = lacquer("#1F5B4E" if not dark else "#2C7A68")

    def sdf(p):
        return ellipsoid(p, (0, 0, 0.42), (0.47, 0.44, 0.40))
    solid("Body", sdf, skin, (0, 0, 0.42))
    eyes(sdf, 0.43, eye_light())
    feet(skin)
    metal = brass(rough=0.15)
    for s in (-1, 1):
        arm = spline([(s * 0.22, 0.02, 0.72), (s * 0.40, 0.03, 0.92), (s * 0.43, 0.03, 1.10), (s * 0.30, 0.02, 1.25), (s * 0.33, 0.0, 1.38)], 70)
        tube("Horn", arm, np.linspace(0.062, 0.026, 70), metal)
    tube("Yoke", np.linspace((-0.36, 0.015, 1.27), (0.36, 0.015, 1.27), 12), 0.021, metal)
    string = material("String", "#FFF3D6", rough=0.25, metal=0.6)
    for k in range(5):
        x = (k - 2) * 0.082
        tube("String", np.linspace((x, 0.015, 0.76), (x, 0.015, 1.27), 6), 0.0065, string, seg=12)
    lathe("Bridge", [(0, 0.785), (0.20, 0.785), (0.215, 0.80), (0.20, 0.825), (0, 0.83)], metal).scale = (1.05, 0.35, 1)


def stack(dark):
    """A song turned on a lathe. Every ring is one band of the sound."""
    radii = [0.34, 0.46, 0.50, 0.45, 0.385, 0.27, 0.17]
    tones = ["#F2B84B", "#F08A4B", "#E8604C", "#D9486A", "#A64B8C", "#6B5AA8", "#4C78C2"]
    z = 0.05
    centers = []
    for i, (r, tone) in enumerate(zip(radii, tones)):
        h = [0.135, 0.15, 0.30, 0.15, 0.135, 0.12, 0.105][i]
        e = h / 2
        prof = [(0, z)] + [(max(0, r - e) + e * math.cos(a), z + e + e * math.sin(a)) for a in np.linspace(-math.pi / 2, math.pi / 2, 28)] + [(0, z + h)]
        lathe("Ring", prof, vinyl(tone, "Ring"), seg=160)
        centers.append((z + e, r, e))
        z += h * 0.965
    cz, r, e = centers[2]

    def sdf(p):
        d = np.sqrt(p[..., 0] ** 2 + p[..., 1] ** 2) - (r - e)
        return np.sqrt(np.maximum(d, 0) ** 2 + (p[..., 2] - cz) ** 2) - e
    eyes(sdf, cz, eye_ink(), gap=0.13, w=0.078, h=0.185)
    lathe("Spindle", [(0, z), (0.028, z), (0.028, z + 0.05), (0.018, z + 0.075), (0, z + 0.08)], brass())


def chime(dark):
    """A bell with feet for a clapper."""
    skin = pearl()
    prof = spline([(0.50, 0.10), (0.485, 0.135), (0.415, 0.25), (0.375, 0.42), (0.36, 0.60), (0.30, 0.76), (0.17, 0.855), (0.0, 0.88)], 90)
    inner = [(max(0, r - 0.035), z - 0.012) for r, z in prof][::-1]
    lathe("Bell", list(inner) + [(0.485, 0.092)] + [tuple(p) for p in prof], skin, seg=192)

    def sdf(p):
        r = np.sqrt(p[..., 0] ** 2 + p[..., 1] ** 2)
        k = np.interp(p[..., 2], prof[:, 1], prof[:, 0])
        return (r - k) * 0.8
    eyes(sdf, 0.50, eye_ink(), gap=0.115, w=0.068, h=0.18)
    feet(material("Foot", "#C6503A", rough=0.4, coat=0.5), gap=0.15, y=-0.14, r=(0.1, 0.14, 0.09))
    metal = brass(rough=0.14)
    for zz, rr in ((0.235, 0.428), (0.262, 0.418)):
        a = np.linspace(0, TAU, 161)
        tube("Band", np.stack([np.cos(a) * rr, np.sin(a) * rr, np.full(161, zz)], 1), 0.0085, metal, seg=12, caps=False)
    a = np.linspace(0, TAU, 97)
    tube("Loop", np.stack([np.cos(a) * 0.085, a * 0, 0.965 + np.sin(a) * 0.085], 1), 0.024, metal, seg=24, caps=False)


CONCEPTS = [("bloom", bloom), ("fortyfive", fortyfive), ("squeeze", squeeze), ("tempo", tempo),
            ("plectrum", plectrum), ("lyre", lyre), ("stack", stack), ("chime", chime)]

if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    out = args[0]
    names = args[1].split(",") if len(args) > 1 and args[1] != "all" else [n for n, _ in CONCEPTS]
    size = int(args[2]) if len(args) > 2 else 360
    samples = int(args[3]) if len(args) > 3 else 48
    modes = args[4].split(",") if len(args) > 4 else ["light", "dark"]
    for name, build in CONCEPTS:
        if name not in names:
            continue
        for mode in modes:
            reset()
            studio(mode == "dark")
            build(mode == "dark")
            camera(target=(0.02, 0, 0.70), distance=7.5, height=0.95, lens=136)
            if mode == "mask":
                bpy.data.objects["Sweep"].hide_render = True
                render(os.path.join(out, f"{name}-mask.png"), (252, 252), 8, transparent=True)
            else:
                render(os.path.join(out, f"{name}-{mode}.png"), (size, size), samples)
