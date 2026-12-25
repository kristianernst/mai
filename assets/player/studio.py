"""Blender side: parts into the scene, materials, the light rig, camera and render."""
import contextlib
import math
import os
import time
import warnings

import bpy
import numpy as np
from mathutils import Vector

import kit

warnings.filterwarnings("ignore", category=DeprecationWarning)

PAPER, INK = "#FBF8F0", "#12141B"
ACCENT = "#FF4A1C"

# The rig, shared with the app. PlayerStudio.h holds the same table.
# name: position, target, (width, height), light, dark, colour
LIGHTS = {
    "key": ((-4.4, 4.2, 6.6), (0.2, 0.0, 0.4), (3.2, 3.2), 1050, 430, (1.0, 0.955, 0.90)),
    "sheen": ((1.6, 8.2, 3.6), (0.2, 0.0, 0.4), (7.5, 1.1), 330, 420, (0.80, 0.89, 1.0)),
    "fill": ((4.6, -6.2, 3.4), (0.2, 0.0, 0.2), (4.6, 3.0), 150, 60, (0.90, 0.94, 1.0)),
    "side": ((-7.6, -1.6, 2.2), (0.0, 0.0, 0.3), (1.0, 4.6), 120, 200, (1.0, 0.90, 0.80)),
}


LOCK = "/tmp/mai-render.lock"


@contextlib.contextmanager
def gpu(patience=240):
    """This Mac is shared. Hold the lock only while the GPU works."""
    start = time.time()
    while True:
        try:
            os.mkdir(LOCK)
            break
        except FileExistsError:
            with contextlib.suppress(OSError):
                if time.time() - os.stat(LOCK).st_mtime > 900:
                    os.rmdir(LOCK)
                    continue
            if time.time() - start > patience:
                raise SystemExit("render lock is busy")
            time.sleep(1)
    try:
        yield
    finally:
        with contextlib.suppress(OSError):
            os.rmdir(LOCK)


def srgb(value, alpha=1.0):
    h = value.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (alpha,)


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


# ---------------------------------------------------------------- materials

_cache = {}


def material(name, color="#ffffff", rough=0.4, metal=0.0, coat=0.0, coat_rough=0.05, aniso=0.0, turn=None,
             transmission=0.0, ior=1.5, emit=None, power=0.0, sheen=0.0, sss=0.0, abbe=None, noise=0.0, noise_scale=900):
    if name in _cache and _cache[name].name in bpy.data.materials:
        return _cache[name]
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = srgb(color)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Coat Weight"].default_value = coat
    b.inputs["Coat Roughness"].default_value = coat_rough
    b.inputs["Sheen Weight"].default_value = sheen
    b.inputs["Subsurface Weight"].default_value = sss
    b.inputs["Transmission Weight"].default_value = transmission
    b.inputs["IOR"].default_value = ior
    if abbe:
        b.inputs["Transmission Dispersion Scale"].default_value = 1.0
        b.inputs["Transmission Dispersion Abbe Number"].default_value = abbe
    if aniso:
        b.inputs["Anisotropic"].default_value = aniso
        if turn is not None:
            t = tree.nodes.new("ShaderNodeTangent")
            t.direction_type = "RADIAL"
            t.axis = "Z"
            tree.links.new(t.outputs[0], b.inputs["Tangent"])
            b.inputs["Anisotropic Rotation"].default_value = turn
    if emit:
        b.inputs["Emission Color"].default_value = srgb(emit)
        b.inputs["Emission Strength"].default_value = power
    if noise:
        tex = tree.nodes.new("ShaderNodeTexNoise")
        tex.inputs["Scale"].default_value = noise_scale
        tex.inputs["Detail"].default_value = 2
        coord = tree.nodes.new("ShaderNodeTexCoord")
        bump = tree.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = noise
        bump.inputs["Distance"].default_value = 0.0006
        tree.links.new(coord.outputs["Object"], tex.inputs["Vector"])
        tree.links.new(tex.outputs[0], bump.inputs["Height"])
        tree.links.new(bump.outputs[0], b.inputs["Normal"])
    _cache[name] = mat
    return mat


def node(tree, kind, *inputs, op=None, **settings):
    n = tree.nodes.new(kind)
    if op:
        n.operation = op
    for key, value in settings.items():
        setattr(n, key, value)
    for i, value in enumerate(inputs):
        if value is None:
            continue
        if isinstance(value, bpy.types.NodeSocket):
            tree.links.new(value, n.inputs[i])
        else:
            n.inputs[i].default_value = value
    return n


def maths(tree, op, *inputs):
    return node(tree, "ShaderNodeMath", *inputs, op=op).outputs[0]


def perforated(name="perforated", color="#ECE8DE", pitch=0.05, hole=0.0135, low=0.085, high=0.30):
    """A strict grid of holes on the band. uv is (length along the edge, height)."""
    mat = material(name, color, rough=0.5, noise=0.25)
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"]
    uv = tree.nodes.new("ShaderNodeUVMap")
    parts = node(tree, "ShaderNodeSeparateXYZ", uv.outputs[0])
    x = maths(tree, "SUBTRACT", maths(tree, "FRACT", maths(tree, "DIVIDE", parts.outputs[0], pitch)), 0.5)
    y = maths(tree, "SUBTRACT", maths(tree, "FRACT", maths(tree, "DIVIDE", maths(tree, "SUBTRACT", parts.outputs[1], low), pitch)), 0.5)
    d = maths(tree, "MULTIPLY", maths(tree, "SQRT", maths(tree, "ADD", maths(tree, "MULTIPLY", x, x), maths(tree, "MULTIPLY", y, y))), pitch)
    inside = maths(tree, "LESS_THAN", d, hole)
    band = maths(tree, "MULTIPLY", maths(tree, "GREATER_THAN", parts.outputs[1], low), maths(tree, "LESS_THAN", parts.outputs[1], high))
    mask = maths(tree, "MULTIPLY", inside, band)
    mix = tree.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    tree.links.new(mask, mix.inputs[0])
    mix.inputs[6].default_value = srgb(color)
    mix.inputs[7].default_value = srgb("#0C0D10")
    tree.links.new(mix.outputs[2], b.inputs["Base Color"])
    return mat


def vinyl(name="vinyl"):
    """Grooves stretch every highlight across the radius. Quiet passages and the
    gaps between tracks read as rings."""
    mat = material(name, "#050506", rough=0.32, aniso=0.86, turn=0.25, coat=0.0)
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"]
    coord = tree.nodes.new("ShaderNodeTexCoord")
    parts = node(tree, "ShaderNodeSeparateXYZ", coord.outputs["Object"])
    r = maths(tree, "SQRT", maths(tree, "ADD", maths(tree, "MULTIPLY", parts.outputs[0], parts.outputs[0]),
                                  maths(tree, "MULTIPLY", parts.outputs[1], parts.outputs[1])))
    noise = tree.nodes.new("ShaderNodeTexNoise")
    noise.noise_dimensions = "1D"
    noise.inputs["Scale"].default_value = 60
    noise.inputs["Detail"].default_value = 8
    tree.links.new(r, noise.inputs["W"])
    rough = maths(tree, "ADD", 0.22, maths(tree, "MULTIPLY", noise.outputs[0], 0.22))
    tree.links.new(rough, b.inputs["Roughness"])
    return mat


def turned(finish):
    """The platter's edge, with its two rows of strobe dots."""
    mat = material("turned", finish["color"], rough=0.22, metal=1, aniso=0.7, turn=0.0)
    tree = mat.node_tree
    b = tree.nodes["Principled BSDF"]
    uv = node(tree, "ShaderNodeSeparateXYZ", tree.nodes.new("ShaderNodeUVMap").outputs[0])
    at = node(tree, "ShaderNodeSeparateXYZ", tree.nodes.new("ShaderNodeTexCoord").outputs["Object"])
    normal = node(tree, "ShaderNodeSeparateXYZ", tree.nodes.new("ShaderNodeNewGeometry").outputs["Normal"])
    mask = None
    for count, level in ((216, 0.0375), (160, 0.0660)):
        step = 2 * math.pi * 1.045 / count
        x = maths(tree, "MULTIPLY", maths(tree, "SUBTRACT", maths(tree, "FRACT", maths(tree, "MULTIPLY", uv.outputs[0], count)), 0.5), step)
        y = maths(tree, "SUBTRACT", at.outputs[2], level)
        d = maths(tree, "SQRT", maths(tree, "ADD", maths(tree, "MULTIPLY", x, x), maths(tree, "MULTIPLY", y, y)))
        dot = maths(tree, "LESS_THAN", d, 0.0072)
        mask = dot if mask is None else maths(tree, "MAXIMUM", mask, dot)
    side = maths(tree, "LESS_THAN", maths(tree, "ABSOLUTE", normal.outputs[2]), 0.3)
    mask = maths(tree, "MULTIPLY", mask, side)
    mix = tree.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    tree.links.new(mask, mix.inputs[0])
    mix.inputs[6].default_value, mix.inputs[7].default_value = srgb(finish["color"]), srgb("#0C0D10")
    tree.links.new(mix.outputs[2], b.inputs["Base Color"])
    return mat


def acrylic():
    """Clear, and light passes through it, which Cycles needs to be told."""
    mat = material("acrylic", "#F4F8F8", rough=0.0, transmission=1.0, ior=1.49)
    tree = mat.node_tree
    out = next(n for n in tree.nodes if n.type == "OUTPUT_MATERIAL")
    path = tree.nodes.new("ShaderNodeLightPath")
    clear = tree.nodes.new("ShaderNodeBsdfTransparent")
    clear.inputs[0].default_value = (0.96, 0.97, 0.97, 1)
    mix = tree.nodes.new("ShaderNodeMixShader")
    tree.links.new(path.outputs["Is Shadow Ray"], mix.inputs[0])
    tree.links.new(tree.nodes["Principled BSDF"].outputs[0], mix.inputs[1])
    tree.links.new(clear.outputs[0], mix.inputs[2])
    tree.links.new(mix.outputs[0], out.inputs[0])
    return mat


def printed(path, color):
    mat = material("print", color, rough=0.6)
    tree = mat.node_tree
    image = tree.nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(path)
    image.image.colorspace_settings.name = "Non-Color"
    uv = tree.nodes.new("ShaderNodeUVMap")
    flip = tree.nodes.new("ShaderNodeVectorMath")
    flip.operation = "MULTIPLY_ADD"
    flip.inputs[1].default_value, flip.inputs[2].default_value = (1, -1, 1), (0, 1, 0)
    tree.links.new(uv.outputs[0], flip.inputs[0])
    tree.links.new(flip.outputs[0], image.inputs[0])
    tree.links.new(image.outputs[0], tree.nodes["Principled BSDF"].inputs["Alpha"])
    return mat


# ---------------------------------------------------------------- scene


def add(part, mat, parent=None):
    mesh = bpy.data.meshes.new(part.name)
    mesh.from_pydata([tuple(p) for p in part.v], [], [list(f) for f in part.f])
    if part.uv is not None:
        layer = mesh.uv_layers.new(name="uv")
        index = np.empty(len(mesh.loops), int)
        mesh.loops.foreach_get("vertex_index", index)
        layer.data.foreach_set("uv", part.uv[index].astype(np.float32).ravel())
    mesh.shade_smooth()
    mesh.normals_split_custom_set_from_vertices([tuple(p) for p in part.n])
    mesh.materials.append(mat)
    ob = bpy.data.objects.new(part.name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    if parent:
        ob.parent = parent
    return ob


def empty(name, at=(0, 0, 0), parent=None):
    ob = bpy.data.objects.new(name, None)
    ob.location = at
    bpy.context.scene.collection.objects.link(ob)
    if parent:
        ob.parent = parent
    return ob


def rig(dark=False, paper=PAPER, ground=True, strength=1.0, only=None):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    bg = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    bg.inputs[0].default_value = srgb("#28324A" if dark else paper)
    bg.inputs[1].default_value = 0.14 if dark else 0.42
    for name, (at, to, size, light, night, color) in LIGHTS.items():
        if only and name not in only:
            continue
        lamp = bpy.data.lights.new(name, "AREA")
        lamp.shape = "RECTANGLE"
        lamp.size, lamp.size_y = size
        lamp.energy = (night if dark else light) * strength
        lamp.color = color
        ob = bpy.data.objects.new(name, lamp)
        ob.location = at
        ob.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
        scene.collection.objects.link(ob)
    if ground:
        plane = kit.Part("ground", np.array([[-30, -30, 0], [30, -30, 0], [30, 30, 0], [-30, 30, 0]], float),
                         np.tile([0, 0, 1.0], (4, 1)), [(0, 1, 2, 3)])
        add(plane, material("ground", "#10151F" if dark else paper, rough=0.9))
    return scene


def camera(target=(0.25, 0.0, 0.25), distance=14.0, elevation=50.0, yaw=0.0, width=3.4, aspect=1.0):
    """A long lens. `width` is how much of the scene fits across the frame."""
    cam = bpy.data.cameras.new("Camera")
    cam.sensor_fit = "HORIZONTAL"
    cam.angle = 2 * math.atan(width / 2 / distance)
    ob = bpy.data.objects.new("Camera", cam)
    e, a = math.radians(elevation), math.radians(yaw)
    d = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
    ob.location = Vector(target) + d * distance
    ob.rotation_euler = (-d).to_track_quat("-Z", "Y").to_euler()
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob
    return ob


def render(path, size=(640, 640), samples=96, transparent=False, exposure=0.0, bounces=8):
    scene = bpy.context.scene
    scene.render.resolution_x, scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = transparent
    scene.cycles.samples = samples
    scene.cycles.use_denoising = True
    scene.cycles.denoiser = "OPENIMAGEDENOISE"
    scene.cycles.max_bounces = bounces
    scene.cycles.transmission_bounces = max(8, bounces)
    scene.cycles.caustics_reflective = False
    scene.cycles.caustics_refractive = False
    scene.view_settings.view_transform = "Khronos PBR Neutral"
    scene.view_settings.exposure = exposure
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    scene.render.filepath = path
    with gpu():
        bpy.ops.render.render(write_still=True)
