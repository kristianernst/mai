"""Distance fields, even meshes and a short pile for the Blender studies."""
import bpy
import numpy as np
import openvdb

import kit


def block(p, c, r, n):
    """A superellipsoid: an egg that remembers it was a crate."""
    q = np.abs(p - np.asarray(c, float)) / np.asarray(r, float) + 1e-6
    k = (q ** n).sum(-1) ** (1 / n)
    slope = np.linalg.norm(k[..., None] ** (1 - n) * q ** (n - 1) / np.asarray(r, float), axis=-1)
    return (k - 1) / np.maximum(slope, 1e-3)


def cone(p, a, b, ra, rb):
    """A capsule whose radius runs from ra to rb."""
    a, b = np.asarray(a, float), np.asarray(b, float)
    pa, ba = p - a, b - a
    h = np.clip((pa @ ba) / max(ba @ ba, 1e-9), 0, 1)
    return np.linalg.norm(pa - h[..., None] * ba, axis=-1) - (ra + (rb - ra) * h)


def polygonise(sdf, low, high, voxel):
    """An even quad mesh of a distance field, with exact normals."""
    low, high = np.asarray(low, float), np.asarray(high, float)
    n = np.ceil((high - low) / voxel).astype(int) + 1
    axes = [low[k] + np.arange(n[k]) * voxel for k in range(3)]
    d = np.empty(n)
    for i, x in enumerate(axes[0]):  # A slice at a time keeps memory low.
        yy, zz = np.meshgrid(axes[1], axes[2], indexing="ij")
        d[i] = sdf(np.stack([np.full_like(yy, x), yy, zz], -1))
    grid = openvdb.FloatGrid(voxel * 4)
    grid.copyFromArray(np.clip(d, -voxel * 4, voxel * 4).astype(np.float32))
    pts, tris, quads = grid.convertToPolygons(isovalue=0.0, adaptivity=0.0)
    p = pts * voxel + low
    # Settle onto the surface, relaxing the grid a little each time.
    faces = quads.astype(int)
    for _ in range(3):
        total, count = np.zeros_like(p), np.zeros(len(p))
        for a in range(4):
            for b in (1, 3):
                np.add.at(total, faces[:, a], p[faces[:, (a + b) % 4]])
                np.add.at(count, faces[:, a], 1)
        smooth = total / np.maximum(count, 1)[:, None]
        g = kit.gradient(sdf, p)
        slide = smooth - p
        p = p + (slide - g * (slide * g).sum(1, keepdims=True)) * 0.5
        p = p - g * sdf(p)[:, None] * 0.9
    n = kit.gradient(sdf, p)
    a, b, c = p[faces[:, 0]], p[faces[:, 1]], p[faces[:, 2]]
    if (np.cross(b - a, c - a) * n[faces[:, 0]]).sum(1).mean() < 0:
        faces = faces[:, ::-1]
    return p, n, faces, tris.astype(int)


def scatter(p, faces, weight, count, seed=3):
    """Points spread evenly by area times weight: face corners and barycentric weights."""
    t = np.concatenate([faces[:, [0, 1, 2]], faces[:, [0, 2, 3]]])
    a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    area = np.linalg.norm(np.cross(b - a, c - a), axis=1) * weight[t].mean(1)
    total = np.cumsum(area)
    rng = np.random.default_rng(seed)
    # Stratified, so there are no bald spots.
    pick = np.searchsorted(total, (np.arange(count) + rng.random(count)) / count * total[-1])
    r1, r2 = np.sqrt(rng.random(count)), rng.random(count)
    w = np.stack([1 - r1, r1 * (1 - r2), r1 * r2], 1)
    return t[np.minimum(pick, len(t) - 1)], w


def fur_material(name, tip="#FFFDF8", root="#DCE6F4", rough=0.34, radial=0.42, coat=0.0, vary=0.06):
    mat = bpy.data.materials.new(name)
    tree = mat.node_tree
    if tree is None:
        mat.use_nodes = True
        tree = mat.node_tree
    tree.nodes.clear()
    out = tree.nodes.new("ShaderNodeOutputMaterial")
    hair = tree.nodes.new("ShaderNodeBsdfHairPrincipled")
    hair.model = "CHIANG"
    hair.parametrization = "COLOR"
    hair.inputs["Roughness"].default_value = rough
    hair.inputs["Radial Roughness"].default_value = radial
    hair.inputs["Coat"].default_value = coat
    hair.inputs["Random Roughness"].default_value = 0.2
    info = tree.nodes.new("ShaderNodeHairInfo")
    ramp = tree.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].color = kit.srgb(root)
    ramp.color_ramp.elements[0].position = 0.05
    ramp.color_ramp.elements[1].color = kit.srgb(tip)
    ramp.color_ramp.elements[1].position = 0.42
    tree.links.new(info.outputs["Intercept"], ramp.inputs[0])
    hsv = tree.nodes.new("ShaderNodeHueSaturation")
    scale = tree.nodes.new("ShaderNodeMapRange")
    scale.inputs["To Min"].default_value = 1 - vary
    scale.inputs["To Max"].default_value = 1.0
    tree.links.new(info.outputs["Random"], scale.inputs["Value"])
    tree.links.new(scale.outputs[0], hsv.inputs["Value"])
    tree.links.new(ramp.outputs[0], hsv.inputs["Color"])
    tree.links.new(hsv.outputs[0], hair.inputs["Color"])
    tree.links.new(hair.outputs[0], out.inputs[0])
    return mat


def hair(name, pts, mat, thick=0.0011, taper=0.15):
    """A curves object. `thick` is the diameter at the root."""
    m, count = pts.shape[:2]
    data = bpy.data.hair_curves.new(name)
    data.add_curves([count] * m)
    data.points.foreach_set("position", pts.astype(np.float32).reshape(-1))
    t = np.linspace(0, 1, count)
    radius = np.broadcast_to(thick / 2 * (1 - (1 - taper) * t ** 1.8), (m, count)).astype(np.float32)
    attr = data.attributes.get("radius") or data.attributes.new("radius", "FLOAT", "POINT")
    attr.data.foreach_set("value", radius.reshape(-1))
    data.materials.append(mat)
    ob = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(ob)
    return ob
