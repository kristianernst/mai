"""Export Stereo and Chirp. Y up, +Z faces the viewer. Coordinates in model units."""
import struct
import sys
from pathlib import Path

import bpy
import numpy as np

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from studies import K, forms, study, velvet

def vertex(xyz, normals, light, attribute):
    def up(v):
        return v[:, [0, 2, 1]] * (1, 1, -1)
    return np.column_stack((up(xyz), light, up(normals), attribute)).astype("<f2")

def tri(q):
    return np.concatenate([q[:, [0, 1, 2]], q[:, [0, 2, 3]]])

def occlusion(name, v, normal):
    sdf = forms[name][0]
    # Short probes catch the two arches and the notch. The pad casts a soft shadow.
    blocked = np.zeros(len(v))
    for distance in (.05, .115, .225):
        probe = v + distance * normal
        blocked += np.clip(1 - sdf(probe) / distance, 0, 1)
    if name == "chirp":
        q = (v - [0, -.463, .529]) / (.157, .14, .078)
        return np.clip(1 - .13 * blocked - .41 * np.exp(-np.sum(q*q, axis=1)), .37, 1)
    x, y, z, r = forms[name][5]
    q = np.column_stack((abs(v[:, 0]) - x, v[:, 1] - y, v[:, 2] - z))
    pad = np.exp(-np.sum((q / (.167, .195, r * 1.24)) ** 2, axis=1))
    return np.clip(1 - .13 * blocked - .52 * pad, .37, 1)

TRUNK = (0, -.107, -.046)


def trunk_weight(p):
    # Same falloff as shape() in Companion.metal, before import into Y-up space.
    y = p[:, 2] - .395
    r2 = (p[:, 0] / .126)**2 + (y / np.where(y < 0, .133, .150))**2
    return np.maximum(1 - r2, 0)**4 * (1 + 3.4*r2) * (p[:, 1] < -.16)


def bind_nap(roots, trunk):
    """Move each whole curve with its root when posing Stereo in Blender."""
    nap = bpy.data.objects["Nap"]
    weights = nap.data.attributes.new("trunk_weight", "FLOAT", "CURVE")
    weights.data.foreach_set("value", trunk_weight(roots).astype(np.float32))
    graph = bpy.data.node_groups.new("Coat follows cheeks", 'GeometryNodeTree')
    graph.interface.new_socket(name="Geometry", in_out='INPUT', socket_type='NodeSocketGeometry')
    graph.interface.new_socket(name="Geometry", in_out='OUTPUT', socket_type='NodeSocketGeometry')
    def node(kind, x, y):
        item = graph.nodes.new(kind)
        item.location = x, y
        return item
    start = node("NodeGroupInput", -460, 180)
    weight = node("GeometryNodeInputNamedAttribute", -740, -70)
    weight.data_type = 'FLOAT'
    weight.inputs["Name"].default_value = "trunk_weight"
    value = node("ShaderNodeMath", -450, -70)
    value.operation = 'MULTIPLY'
    driver = value.inputs[1].driver_add("default_value").driver
    driver.type = 'AVERAGE'
    var = driver.variables.new()
    var.type = 'SINGLE_PROP'
    target = var.targets[0]
    target.id_type = 'KEY'
    target.id = trunk.id_data
    target.data_path = trunk.path_from_id("value")
    delta = node("ShaderNodeVectorMath", -230, -70)
    delta.operation = 'SCALE'
    delta.inputs[0].default_value = TRUNK
    move = node("GeometryNodeSetPosition", 10, 180)
    end = node("NodeGroupOutput", 240, 180)
    graph.links.new(start.outputs[0], move.inputs["Geometry"])
    graph.links.new(weight.outputs["Attribute"], value.inputs[0])
    graph.links.new(value.outputs[0], delta.inputs["Scale"])
    graph.links.new(delta.outputs[0], move.inputs["Offset"])
    graph.links.new(move.outputs[0], end.inputs[0])
    nap.modifiers.new("Follow trunk", 'NODES').node_group = graph


args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
folder = Path(args[0]) if args else HERE.parents[2] / "Mai/Resources/Companion"
folder.mkdir(parents=True, exist_ok=True)

for name in ("stereo", "chirp"):
    sdf, color, *_, height, span = forms[name]
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    K.studio(paper="#B2AEBB")
    sc.world.node_tree.nodes.get("Background").inputs[1].default_value = .25
    for light, energy in {"Key": 280, "Fill": 34, "Hair": 155, "Edge": 330}.items():
        bpy.data.objects[light].data.energy = energy
    K.camera(target=(0, 0, height), distance=7.5, height=.60, lens=270 / span, x=1.28)
    sc.cycles_curves.shape = "RIBBONS"
    sc.view_settings.view_transform = "AgX"
    sc.view_settings.look = "AgX - Medium High Contrast"
    sc.view_settings.exposure = .14 if name == "stereo" else .45
    sc.render.resolution_x = sc.render.resolution_y = 1400
    sc.cycles.samples = 128
    sc.cycles.use_denoising = True
    p, n, quads = study(name, voxel=.010 if name == "stereo" else .016)
    if name == "stereo":
        # The blue pose pulls the same cheek vertices forwards. The live
        # renderer adds the small lateral beat motion along the same falloff.
        body = bpy.data.objects["Body"]
        body.shape_key_add(name="Basis")
        trunk = body.shape_key_add(name="Trunk")
        trunk.value = 0.0
        target = p + trunk_weight(p)[:, None] * TRUNK
        trunk.data.foreach_set("co", target.astype(np.float32).reshape(-1))
    parts = {"Ear": 1, "Step": 2, "Bill": 3}
    pads = [ob for ob in sc.objects if ob.name.split(".")[0] in parts]
    assert len(pads) == (2 if name == "stereo" else 3)
    ao = occlusion(name, p, n)
    vertices = [vertex(p, n, ao, np.zeros(len(p)))]
    indices = [tri(quads)]
    for pad in pads:
        geom = pad.data
        xyz = np.array([v.co[:] for v in geom.vertices])
        normal = np.array([v.normal[:] for v in geom.vertices])
        indices.append(tri(np.array([f.vertices[:] for f in geom.polygons])) + sum(map(len, vertices)))
        vertices.append(vertex(xyz, normal, .72 + .28 * K.step(-.01, .06, sdf(xyz)), np.full(len(xyz), parts[pad.name.split(".")[0]])))
    mesh = np.vstack(vertices)
    ix = np.vstack(indices).reshape(-1)
    assert len(mesh) < 65536 and max(ix) < len(mesh)

    # Shuffle once so a short prefix still covers the entire coat.
    roots, normals, lean, exposure, corners, w = velvet(
        p, n, quads, color, 260_000, plush=True, draw="--mesh-only" not in args)
    if name == "stereo" and "--mesh-only" not in args:
        bind_nap(roots, trunk)
    light = np.sum(ao[corners] * w, axis=1) * exposure
    pile = vertex(roots, normals, light, lean)
    np.random.default_rng(591).shuffle(pile)

    with (folder / f"{name}.pack").open("wb") as stream:
        stream.write(struct.pack("<4sIII", b"MAI4", len(mesh), len(ix), len(pile)))
        stream.write(mesh.tobytes())
        stream.write(pile.tobytes())
        stream.write(ix.astype("<u2").tobytes())
    print(f"{len(mesh)} vertices | {len(ix)//3} triangles | {len(pile)} fibres")
    if "--mesh-only" not in args:
        bpy.ops.wm.save_as_mainfile(filepath=str(HERE / f"{name}.blend"), compress=True)
