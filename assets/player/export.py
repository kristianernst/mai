"""Writes the files the app loads. blender ... --python export.py -- <item> [quick]

Light is baked per lamp, so the app can dim the room, follow a song's colour and
still have the soft shadows Cycles worked out.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import bpy  # noqa: E402
import numpy as np  # noqa: E402

import deck as D  # noqa: E402
import discs  # noqa: E402
import kit  # noqa: E402
import pack  # noqa: E402
import still  # noqa: E402
import studio as S  # noqa: E402

OUT = os.path.join(HERE, "..", "..", "Mai", "Resources", "Player")
LAMPS = ["key", "sheen", "fill", "side"]


def bake_target(ob, name, size):
    image = bpy.data.images.new(name, size[0], size[1], float_buffer=True, alpha=False)
    image.colorspace_settings.name = "Non-Color"
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (1, 1, 1, 1)
    b.inputs["Specular IOR Level"].default_value = 0
    b.inputs["Roughness"].default_value = 1
    n = tree.nodes.new("ShaderNodeTexImage")
    n.image = image
    tree.nodes.active = n
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    return image


def pick(objects):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in objects:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]


def pixels(image):
    w, h = image.size
    data = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(data)
    return data.reshape(h, w, 4)[..., :3]


def bake_surfaces(surfaces, samples):
    """For each (object, size): what every lamp, the sky and the pilot lamp each add to white paint."""
    scene = bpy.context.scene
    scene.cycles.samples = samples
    scene.cycles.use_denoising = False
    scene.cycles.diffuse_bounces = 2
    scene.cycles.max_bounces = 3
    scene.render.bake.use_pass_color = False
    scene.render.bake.use_pass_direct = True
    scene.render.bake.use_pass_indirect = True
    scene.render.bake.margin = 4
    sky = next(n for n in scene.world.node_tree.nodes if n.type == "BACKGROUND")
    pilot = bpy.data.materials["lamp"].node_tree.nodes["Principled BSDF"].inputs["Emission Strength"]
    images = [bake_target(o, "bake " + o.name, size) for o, size in surfaces]
    result = {o.name: {} for o, _ in surfaces}
    power = {n: bpy.data.objects[n].data.energy for n in LAMPS}
    for name in LAMPS + ["sky", "pilot"]:
        for n in LAMPS:
            bpy.data.objects[n].data.energy = power[n] if n == name else 0
        sky.inputs[0].default_value = (1, 1, 1, 1)
        sky.inputs[1].default_value = 1.0 if name == "sky" else 0.0
        pilot.default_value = 10.0 if name == "pilot" else 0.0
        for o, _ in surfaces:
            pick([o])
            bpy.ops.object.bake(type="DIFFUSE")
        for (o, _), image in zip(surfaces, images):
            result[o.name][name] = pixels(image).mean(-1)
    return result


def bake_occlusion(objects, samples, distance=0.6):
    """How open the space around every vertex is, for parts that move."""
    scene = bpy.context.scene
    scene.cycles.samples = samples
    scene.world.light_settings.distance = distance
    scene.render.bake.target = "VERTEX_COLORS"
    for o in objects:
        layer = o.data.color_attributes.new("ao", "FLOAT_COLOR", "POINT")
        o.data.color_attributes.active_color = layer
        o.data.attributes.active_color = layer
        o.data.color_attributes.render_color_index = 0
    pick(objects)
    bpy.ops.object.bake(type="AO")
    scene.render.bake.target = "IMAGE_TEXTURES"
    out = []
    for o in objects:
        data = np.empty(len(o.data.vertices) * 4, np.float32)
        o.data.color_attributes["ao"].data.foreach_get("color", data)
        out.append(data.reshape(-1, 4)[:, 0])
    return out


def soften(image, radius):
    """A small blur. Everything baked here is the shadow of a large lamp, so nothing sharp is lost."""
    x = np.arange(-radius * 3, radius * 3 + 1)
    k = np.exp(-x * x / (2 * radius * radius))
    k /= k.sum()
    pad = radius * 3
    out = np.pad(image, pad, mode="edge")
    out = np.apply_along_axis(lambda r: np.convolve(r, k, "valid"), 0, out)
    return np.apply_along_axis(lambda r: np.convolve(r, k, "valid"), 1, out)


def quad(name, x0, y0, x1, y1, z):
    v = np.array([[x0, y0, z], [x1, y0, z], [x1, y1, z], [x0, y1, z]], float)
    return kit.Part(name, v, np.tile([0, 0, 1.0], (4, 1)), [(0, 1, 2, 3)], "light", np.array([[0, 0], [1, 0], [1, 1], [0, 1]], float))


def encode(layers, peak=None):
    """Square root keeps the dark end smooth in 8 bits. Rows run from the back edge forward, as textures do."""
    stack = np.stack(layers, -1)[::-1]
    if peak is None:
        peak = np.maximum(np.percentile(stack.reshape(-1, stack.shape[-1]), 99.95, axis=0), 1e-4)
    peak = np.asarray(peak, float)
    return np.round(np.sqrt(np.clip(stack / peak, 0, 1)) * 255).astype(np.uint8), [float(p) for p in peak]


DECKBOX = (0.0, -1.04, 1.68, 1.04)
GROUND = (-2.35, -2.35, 3.05, 2.15)


def player(quick=False):
    S.reset()
    S.rig(False)
    mats = still.materials()
    still.build(progress=0.42, mats=mats, ribs=False)
    for ob in list(bpy.data.objects):
        if ob.name.startswith(("ground", "top")):
            bpy.data.objects.remove(ob)
    arm = [o for o in bpy.data.objects if o.parent and o.parent.name in ("arm", "yoke")]

    groups = [("body", D.body() + D.fittings(), (0, 0, 0)), ("lamp", D.lamp(), (0, 0, 0)), ("platter", D.platter(ribs=False), (0, 0, D.DECK)),
              ("yoke", D.yoke(), D.PIVOT), ("arm", D.arm(), D.PIVOT), ("volume", D.volume(), (D.VOLUME, D.ROW, D.DECK)),
              ("switch", D.switch(), (D.SPEED, D.ROW, D.DECK + 0.001)), ("start", D.start(), (D.START, D.ROW, D.DECK)),
              ("cover", D.cover(), D.HINGE), ("hinges", D.hinges(), (0, 0, 0))]

    # Occlusion with everything in place, the arm included.
    top = S.add(next(p for p in D.body() if p.name == "top"), mats["paint"])
    ground = S.add(quad("ground", -30, -30, 30, 30, 0), S.material("ground", S.PAPER, rough=0.9))
    objects = {}
    for o in bpy.data.objects:
        if o.type == "MESH" and o.parent:
            objects.setdefault((o.parent.name, o.name.split(".")[0]), []).append(o)
    wanted = [(g, p) for g, parts, _ in groups for p in parts if g not in ("cover", "hinges", "lamp") and p.name != "top"]
    chosen, seen = [], {}
    for g, p in wanted:
        same = sorted(objects[(g, p.name)], key=lambda o: o.name)
        k = seen.get((g, p.name), 0)
        chosen.append(same[k])
        seen[(g, p.name)] = k + 1
    with S.gpu():
        for (g, p), ao in zip(wanted, bake_occlusion(chosen, 64 if quick else 384)):
            assert len(ao) == len(p.v), p.name
            if p.name == "band":
                # Its first and last rows are tucked behind the edges. Use what is next to them.
                rows = ao.reshape(-1, 9)
                rows[:, 0], rows[:, 8] = rows[:, 1], rows[:, 7]
            p.ao = ao
        # The arm casts its own shadow in the app, so leave it out of the baked light.
        for o in arm:
            o.hide_render = True
        bpy.data.objects.remove(ground)
        bpy.data.objects.remove(top)
        x0, y0, x1, y1 = DECKBOX
        surface = S.add(quad("deck-light", x0, y0, x1, y1, D.DECK), mats["paint"])
        floor = S.add(quad("floor-light", *GROUND, 0), mats["paint"])
        size = 256 if quick else 1
        sizes = [(256, 320), (256, 224)] if quick else [(512, 640), (448, 384)]
        light = bake_surfaces([(surface, sizes[0]), (floor, sizes[1])], 128 if quick else 1200)
        # The floor is the app's own background. All it needs is how much of each light still arrives.
        for o in list(bpy.data.objects):
            if o.type == "MESH" and o != floor:
                bpy.data.objects.remove(o)
        clear = bake_surfaces([(floor, sizes[1])], 128 if quick else 600)["floor-light"]
        light["floor-light"] = {n: np.clip(v / np.maximum(clear[n], 1e-4), 0, 1) if n != "pilot" else v * 0 for n, v in light["floor-light"].items()}

    p = pack.Pack("plainsong", "player")
    for name, parts, pivot in groups:
        p.node(name, pivot)
        merged = {}
        for part in parts:
            merged.setdefault(part.material, []).append(part)
        for material, list_ in merged.items():
            q = kit.merge(f"{name}-{material}", list_, material)
            q.ao = np.concatenate([x.ao if x.ao is not None else np.ones(len(x.v)) for x in list_])
            p.mesh(name, q)
    boxes = {}
    for line in open(os.path.join(HERE, "textures", "decals.txt")):
        name, *values = line.split()
        x, y, w, h, u0, v0, u1, v1 = map(float, values)
        q = quad("print-" + name, x, y, x + w, y + h, D.DECK + 0.0008)
        q.uv = np.array([[u0, v1], [u1, v1], [u1, v0], [u0, v0]])
        p.mesh("body", q, "print")
        boxes[name] = values
    p.node("floor")
    p.mesh("floor", quad("shadow", *GROUND, 0.0), "shadow")
    for name, key in (("deck-light", "deck"), ("floor-light", "floor")):
        baked = light[name]
        floor_only = key == "floor"
        baked = {n: soften(v, 2 if floor_only else 1) for n, v in baked.items()}
        lamps, peaks = encode([baked[n] for n in LAMPS], [1, 1, 1, 1] if floor_only else None)
        p.raw(key + "Lamps", lamps, "rgba8")
        extra, more = encode([baked["sky"], baked["pilot"]], [1, 1] if floor_only else [1, 0.6])
        p.raw(key + "Sky", extra, "rg8")
        p.head["info"][key] = {"box": list(DECKBOX if key == "deck" else GROUND), "lamps": peaks, "sky": more[0], "pilot": more[1]}
        if os.environ.get("DEBUG"):
            np.save(f"/tmp/mai-player/{key}.npy", np.stack([baked[n] for n in LAMPS + ["sky", "pilot"]], -1))
    p.compressed("print", os.path.join(HERE, "textures", "decals.png"), "5x5")
    p.head["info"]["rig"] = {n: {"at": list(v[0]), "to": list(v[1]), "size": list(v[2]), "light": v[3], "dark": v[4], "color": list(v[5])} for n, v in S.LIGHTS.items()}
    p.head["info"]["arm"] = {"pivot": list(D.PIVOT), "reach": D.REACH, "drop": D.DROP, "mat": D.MAT, "deck": D.DECK, "hinge": list(D.HINGE)}
    finishes(p)
    p.write(os.path.join(OUT, "Turntable", "plainsong.player"))


def finishes(p):
    """Send the material numbers along, so the app and Cycles cannot drift apart."""
    used = {m["material"] for m in p.head["meshes"]} & set(still.FINISHES)
    p.head["info"]["finishes"] = {n: {"shader": f["shader"], "color": [*S.srgb(f["color"])[:3], f["rough"]], "more": list(f.get("more", (0, 0, 0, 0)))}
                                  for n, f in still.FINISHES.items() if n in used}


def disc(name, build, textures=(), tables=None, rider=None, **info):
    """Discs are lit in the app. They only need their own shape and surface."""
    p = pack.Pack(name, "disc", **info)
    for key, file, block, srgb in textures:
        p.compressed(key, os.path.join(HERE, "textures", file + ".png"), block, srgb)
    for key, value in (tables or {}).items():
        p.table(key, value)
    # A rider is something that sits on the disc but moves on its own.
    for node, parts in (("disc", build()), ("rider", rider() if rider else [])):
        if not parts:
            continue
        p.node(node)
        merged = {}
        for part in parts:
            merged.setdefault(part.material, []).append(part)
        for material, list_ in merged.items():
            q = kit.merge(material, list_, material)
            q.ao = np.concatenate([x.ao if x.ao is not None else np.ones(len(x.v)) for x in list_])
            p.mesh(node, q)
    finishes(p)
    p.write(os.path.join(OUT, name + ".disc"))


def board():
    import shelf
    p = pack.Pack("shelf", "player")
    for node, parts in (("tile", shelf.tile()), ("end", shelf.end())):
        p.node(node)
        merged = {}
        for part in parts:
            merged.setdefault(part.material, []).append(part)
        for material, list_ in merged.items():
            q = kit.merge(f"{node}-{material}", list_, material)
            q.ao = np.ones(len(q.v))
            p.mesh(node, q)
    finishes(p)
    p.head["info"]["shelf"] = {"pitch": shelf.PITCH, "scale": shelf.SCALE, "felt": shelf.FELT, "well": shelf.WELL, "depth": shelf.DEPTH, "top": shelf.TOP, "end": shelf.END}
    p.write(os.path.join(OUT, "Turntable", "shelf.player"))


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    item, quick = args[0], "quick" in args
    if item == "plainsong":
        player(quick)
    elif item == "shelf":
        board()
    elif item == "long-player":
        disc("long-player", discs.long_player, surface=0.0195, thickness=0.0225, label=0.0235, average=[0.012, 0.012, 0.014])
    elif item == "margherita":
        disc("margherita", discs.margherita, textures=[("color", "margherita-color", "5x5", True), ("shape", "margherita-shape", "5x5", False)],
             tables={"relief": discs.Relief("margherita").track()}, surface=0.055, thickness=0.13, label=0.082, average=[0.36, 0.12, 0.05])
    elif item == "deep-end":
        disc("deep-end", discs.deep_end, rider=discs.duck, textures=[("caustics", "caustics", "4x4", False)], surface=discs.WATER - 0.004, thickness=0.10, label=0.102, average=[0.10, 0.42, 0.45])
    elif item == "southerly":
        disc("southerly", discs.southerly, textures=[("color", "southerly", "4x4", False)], surface=0.078, thickness=0.14, label=0.042, average=[0.55, 0.60, 0.66])
    elif item == "raked":
        disc("raked", discs.raked, textures=[("shape", "raked", "4x4", False)], surface=discs.SAND - 0.003, thickness=0.086, label=0.086, average=[0.50, 0.44, 0.35],
             stones=[list(map(float, s)) for s in discs.STONES])
    elif item == "brilliant":
        disc("brilliant", discs.brilliant, tables={"relief": discs.crown_track()}, surface=0.12, thickness=0.185, label=0.185, average=[0.42, 0.44, 0.48])
