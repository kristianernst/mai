"""Renders a made-up dancer in a made-up room from the joints of ScriptedDancer.
Everything here is modelled from scratch. Run:
blender -b --factory-startup --python mannequin.py -- joints.json out_folder [first last step] [--size 540x720]"""
import bpy, json, math, sys, os
from mathutils import Vector, Matrix

args = sys.argv[sys.argv.index("--") + 1:]
size = (540, 720)
if "--size" in args:
    i = args.index("--size"); size = tuple(int(v) for v in args[i + 1].split("x")); del args[i:i + 2]
data, out = json.load(open(args[0])), args[1]
frames, H = data["frames"], data["height"]
first, last, step = (int(args[2]), int(args[3]), int(args[4])) if len(args) > 4 else (0, len(frames), 1)
os.makedirs(out, exist_ok=True)

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
collection = scene.collection

def world(p): return Vector((-p[0], -p[2], p[1]))

def material(name, color, rough=0.75, emit=0):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1); b.inputs["Roughness"].default_value = rough
    if emit: b.inputs["Emission Color"].default_value = (*color, 1); b.inputs["Emission Strength"].default_value = emit
    return m

skin = material("skin", (0.56, 0.31, 0.20), 0.55); hoodie = material("hoodie", (0.94, 0.62, 0.16), 0.9)
denim = material("denim", (0.07, 0.13, 0.27), 0.9); shoe = material("shoe", (0.86, 0.85, 0.82), 0.5)
hair = material("hair", (0.035, 0.018, 0.014), 0.6); white = material("white", (0.9, 0.9, 0.9), 0.3)
dark = material("dark", (0.02, 0.015, 0.015), 0.25); lips = material("lips", (0.42, 0.13, 0.12), 0.5)

def add(mesh_op, **kw):
    mesh_op(**kw); return bpy.context.object

def cone(a, b, ra, rb):
    """A limb: two balls and what lies between them."""
    a, b = Vector(a), Vector(b); d = b - a; parts = []
    for p, r in ((a, ra), (b, rb)):
        parts.append(add(bpy.ops.mesh.primitive_uv_sphere_add, segments=24, ring_count=14, radius=r, location=p))
    o = add(bpy.ops.mesh.primitive_cone_add, vertices=24, radius1=ra, radius2=rb, depth=d.length, location=(a + b) / 2)
    o.rotation_mode = "QUATERNION"; o.rotation_quaternion = d.to_track_quat("Z", "Y"); parts.append(o)
    return parts

def ball(p, r):
    o = add(bpy.ops.mesh.primitive_uv_sphere_add, segments=32, ring_count=20, radius=1, location=p)
    o.scale = r; return [o]

def merge(name, parts, mat, voxel=0.012, smooth=6):
    bpy.ops.object.select_all(action="DESELECT")
    for o in parts: o.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(parts) > 1: bpy.ops.object.join()
    o = bpy.context.object; o.name = name
    if voxel:
        m = o.modifiers.new("r", "REMESH"); m.mode = "VOXEL"; m.voxel_size = voxel
        s = o.modifiers.new("s", "SMOOTH"); s.iterations = smooth; s.factor = 0.6
        for mod in list(o.modifiers): bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.object.shade_smooth(); o.data.materials.clear(); o.data.materials.append(mat)
    return o

# A relaxed A-pose, sized like the skeleton in Swift.
h = H; thigh, shin, ankle, torso, arm = .245*h, .235*h, .045*h, .29*h, .165*h
stand = thigh + shin + ankle - 0.012*h
rest = {"root": (0, stand, 0), "neck": (0, stand + torso, 0), "head": (0, stand + torso + .105*h, .05*h)}
for name, s in (("left", -1), ("right", 1)):
    sh = (s*.105*h, stand + torso - .02*h, 0); e = (sh[0] + s*arm*.62, sh[1] - arm*.785, 0)
    rest |= {name+"Shoulder": sh, name+"Elbow": e, name+"Wrist": (e[0] + s*arm*.62, e[1] - arm*.785, .02),
             name+"Hip": (s*.055*h, stand, 0), name+"Knee": (s*.066*h, ankle + shin, .015), name+"Ankle": (s*.075*h, ankle, 0)}

def extra(j, yaw, nod=0):
    """Bones that Vision doesn't know: fingers, toes, the crown and the shoulders' root."""
    turn = Matrix.Rotation(yaw, 3, "Y"); j = {k: Vector(v) for k, v in j.items()}
    spine = (j["neck"] - j["root"]).normalized()
    j["crown"] = j["neck"] + Matrix.Rotation(nod, 3, turn @ Vector((1, 0, 0))) @ spine * .19*h; j["chest"] = j["root"] + (j["neck"] - j["root"]) * .62
    for n in ("left", "right"):
        j[n+"Hand"] = j[n+"Wrist"] + (j[n+"Wrist"] - j[n+"Elbow"]).normalized() * .075*h
        j[n+"Toe"] = j[n+"Ankle"] + turn @ Vector((0, -.03*h, .10*h))
    return j

R = {k: world(v) for k, v in extra(rest, 0).items()}
def at(name, x=0, y=0, z=0): return R[name] + Vector((-x*h, -z*h, y*h))

body = []
top = cone(R["root"] + Vector((0, 0, .012*h)), R["chest"], .086*h, .094*h) + ball(at("root", y=-.012), (.094*h, .076*h, .036*h)) + ball(at("chest", y=.02), (.108*h, .075*h, .10*h)) + ball(at("neck", y=-.025), (.088*h, .055*h, .04*h))
for s in ("left", "right"):
    top += cone(R[s+"Shoulder"] + Vector((0, 0, -.012*h)), R[s+"Elbow"], .042*h, .035*h) + cone(R[s+"Elbow"], R[s+"Wrist"], .037*h, .027*h)
body.append(merge("hoodie", top, hoodie))
legs = ball(at("root", y=.005), (.092*h, .072*h, .062*h))
for s in ("left", "right"):
    legs += cone(R[s+"Hip"], R[s+"Knee"], .060*h, .042*h) + cone(R[s+"Knee"], R[s+"Ankle"] + Vector((0, 0, .015*h)), .042*h, .030*h)
body.append(merge("jeans", legs, denim))
for s in ("left", "right"):
    hand = ball((R[s+"Wrist"] + R[s+"Hand"]) / 2, (.024*h, .017*h, .024*h)) + cone(R[s+"Wrist"], R[s+"Hand"], .018*h, .014*h)
    side = Vector((0, -.022*h, .004*h)); hand += cone(R[s+"Wrist"] + side*.4, (R[s+"Wrist"] + R[s+"Hand"])/2 + side*1.4, .010*h, .008*h)
    body.append(merge(s+"hand", hand, skin, .006, 4))
    a = R[s+"Ankle"]; body.append(merge(s+"shoe", cone(a + Vector((0, .018*h, -.018*h)), a + Vector((0, -.085*h, -.024*h)), .030*h, .024*h), shoe, .008, 4))
c = at("neck", y=.112, z=.018)
body.append(merge("head", cone(at("neck", y=-.02), at("neck", y=.06), .036*h, .034*h) + ball(c, (.050*h, .058*h, .068*h)) + ball(c + Vector((0, -.012*h, -.034*h)), (.036*h, .040*h, .034*h)), skin, .006, 5))
face = []
for s in (-1, 1):
    face.append(merge("eye", ball(c + Vector((s*.0185*h, -.0535*h, .006*h)), (.0082*h, .005*h, .0062*h)), white, 0))
    face.append(merge("iris", ball(c + Vector((s*.0185*h, -.0578*h, .006*h)), (.0045*h, .003*h, .0048*h)), dark, 0))
    face.append(merge("brow", ball(c + Vector((s*.0195*h, -.0545*h, .0205*h)), (.0115*h, .004*h, .0026*h)), hair, 0))
    face.append(merge("ear", ball(c + Vector((s*.051*h, .004*h, 0)), (.007*h, .012*h, .017*h)), skin, 0))
face.append(merge("nose", cone(c + Vector((0, -.055*h, .006*h)), c + Vector((0, -.064*h, -.012*h)), .0045*h, .0085*h), skin, .003, 3))
face.append(merge("mouth", ball(c + Vector((0, -.0500*h, -.031*h)), (.0165*h, .004*h, .0048*h)), lips, 0))
face.append(merge("hair", ball(c + Vector((0, .012*h, .022*h)), (.058*h, .060*h, .060*h)) + ball(c + Vector((0, .044*h, -.006*h)), (.046*h, .034*h, .050*h)) + ball(c + Vector((0, .040*h, .078*h)), (.030*h, .030*h, .028*h)), hair, .008, 4))

# One bone per limb, each pulled along by the joints at its two ends.
bones = {"hips": ("root", "chest"), "ribs": ("chest", "neck"), "head": ("neck", "crown")}
for s in ("left", "right"):
    bones |= {s+"clav": ("neck", s+"Shoulder"), s+"upper": (s+"Shoulder", s+"Elbow"), s+"lower": (s+"Elbow", s+"Wrist"), s+"palm": (s+"Wrist", s+"Hand"),
              s+"pelvis": ("root", s+"Hip"), s+"thigh": (s+"Hip", s+"Knee"), s+"shin": (s+"Knee", s+"Ankle"), s+"foot": (s+"Ankle", s+"Toe")}
rig = bpy.data.objects.new("rig", bpy.data.armatures.new("rig")); collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig; bpy.ops.object.mode_set(mode="EDIT")
for name, (a, b) in bones.items():
    e = rig.data.edit_bones.new(name); e.head, e.tail = R[a], R[b]
bpy.ops.object.mode_set(mode="OBJECT")
pins = {}
for name in R:
    pins[name] = bpy.data.objects.new("pin-"+name, None); pins[name].location = R[name]; collection.objects.link(pins[name])
for name, (a, b) in bones.items():
    p = rig.pose.bones[name]
    k = p.constraints.new("COPY_LOCATION"); k.target = pins[a]
    k = p.constraints.new("STRETCH_TO"); k.target = pins[b]; k.rest_length = (R[b] - R[a]).length; k.volume = "NO_VOLUME"
allow = {"hoodie": ("hips", "ribs", "clav", "upper", "lower"), "jeans": ("hips", "pelvis", "thigh", "shin")}
def segment(p, a, b):
    d = b - a; t = max(0, min(1, (p - a).dot(d) / d.length_squared)); return (p - a - d*t).length
for o in body + face:
    only = [n for n in bones if o.name in allow and any(n.endswith(k) for k in allow[o.name])]
    if not only: only = [o.name[:-4] + "palm"] if o.name.endswith("hand") else [o.name[:-4] + "foot"] if o.name.endswith("shoe") else ["head"]
    groups = {n: o.vertex_groups.new(name=n) for n in only}
    for v in o.data.vertices:
        near = sorted((segment(v.co, R[bones[n][0]], R[bones[n][1]]), n) for n in only)[:4]
        w = [(1 / max(.004, d) ** 5, n) for d, n in near]; total = sum(x for x, _ in w)
        for x, n in w:
            if x / total > .01: groups[n].add([v.index], x / total, "REPLACE")
    m = o.modifiers.new("rig", "ARMATURE"); m.object = rig; o.parent = rig
    s = o.modifiers.new("smooth", "SMOOTH"); s.iterations = 2 if o.name in allow else 0; s.factor = .5

def box(p, s, m, bevel=.01):
    o = add(bpy.ops.mesh.primitive_cube_add, size=1, location=p); o.scale = s
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    b = o.modifiers.new("b", "BEVEL"); b.width = bevel; b.segments = 3; o.data.materials.append(m); bpy.ops.object.shade_smooth(); return o

wall = material("wall", (0.70, 0.60, 0.51), .95); trim = material("trim", (.86, .82, .76)); rug = material("rug", (.52, .20, .16), 1)
wood = material("wood", (.36, .20, .11), .45); green = material("green", (.09, .24, .10), .6); pot = material("pot", (.75, .72, .68)); glow = material("glow", (1, .72, .42), emit=9)
sofa = material("sofa", (.20, .29, .30), .95); art = material("art", (.88, .43, .26)); art2 = material("art2", (.16, .27, .42))
n = wood.node_tree; tex = n.nodes.new("ShaderNodeTexWave"); tex.inputs["Scale"].default_value = 1.4; tex.inputs["Distortion"].default_value = 7; tex.inputs["Detail"].default_value = 3
mix = n.nodes.new("ShaderNodeMix"); mix.data_type = "RGBA"; mix.inputs[6].default_value = (.32, .17, .09, 1); mix.inputs[7].default_value = (.44, .26, .15, 1)
n.links.new(tex.outputs["Fac"], mix.inputs[0]); n.links.new(mix.outputs[2], n.nodes["Principled BSDF"].inputs["Base Color"])
box((0, 0, -.05), (9, 9, .1), wood); box((0, 2.0, 2.5), (12, .1, 5.4), wall); box((0, 1.94, .06), (9, .03, .12), trim)
o = add(bpy.ops.mesh.primitive_cylinder_add, vertices=96, radius=1.35, depth=.02, location=(0, .1, .01)); o.data.materials.append(rug)
box((1.75, 1.45, .28), (1.7, .8, .34), sofa, .1); box((1.75, 1.78, .60), (1.7, .24, .62), sofa, .1); box((.95, 1.45, .45), (.2, .8, .36), sofa, .08)
box((.95, 1.93, 1.95), (.62, .03, .82), trim, .005); box((.95, 1.91, 1.95), (.5, .03, .7), art, .003); box((.95, 1.90, 1.82), (.3, .03, .3), art2, .1)
o = add(bpy.ops.mesh.primitive_cone_add, vertices=48, radius1=.13, radius2=.18, depth=.34, location=(-1.35, 1.5, .17)); o.data.materials.append(pot)
for i in range(16):
    a = i * 2.4; tip = Vector((-1.35 + math.cos(a)*(.16 + .02*i), 1.5 + math.sin(a)*.25, 1.35 - .045*i))
    merge("stem", cone((-1.35, 1.5, .3), tip, .008, .005), green, 0)
    leaf = ball(tip, (.13, .02, .06)); leaf[0].rotation_euler = (a*.3, .5*math.sin(a), a); merge("leaf", leaf, green, 0)
merge("lamp", cone((-.72, 1.7, 0), (-.72, 1.7, 1.55), .012, .012), dark, 0); o = add(bpy.ops.mesh.primitive_cone_add, vertices=48, radius1=.19, radius2=.12, depth=.26, location=(-.72, 1.7, 1.62)); o.data.materials.append(glow)

def light(kind, p, power, color, size=1, to=(0, 0, 1)):
    l = bpy.data.lights.new("l", kind); l.energy, l.color = power, color
    if kind == "AREA": l.size = size
    else: l.shadow_soft_size = size
    o = bpy.data.objects.new("l", l); o.location = p; o.rotation_euler = (Vector(to) - Vector(p)).to_track_quat("-Z", "Y").to_euler(); collection.objects.link(o)
light("AREA", (-2.6, -1.6, 2.5), 150, (1, .93, .84), 1.8); light("AREA", (2.4, -2.4, 2.2), 45, (.72, .83, 1), 2); light("POINT", (-.72, 1.55, 1.62), 26, (1, .66, .36), .12)
w = bpy.data.worlds.new("w"); scene.world = w; w.use_nodes = True; w.node_tree.nodes["Background"].inputs[0].default_value = (.55, .5, .47, 1); w.node_tree.nodes["Background"].inputs[1].default_value = .35

cam = bpy.data.cameras.new("cam"); cam.sensor_fit = "VERTICAL"; cam.angle = data["view"]
co = bpy.data.objects.new("cam", cam); co.location = (0, -data["distance"], .92); co.rotation_euler = (math.pi/2, 0, 0); collection.objects.link(co); scene.camera = co
scene.render.engine = "BLENDER_EEVEE"; scene.eevee.taa_render_samples = 8
scene.render.resolution_x, scene.render.resolution_y = size
scene.render.image_settings.file_format = "JPEG"; scene.render.image_settings.quality = 94
scene.view_settings.view_transform = "AgX"; scene.render.use_motion_blur = False

todo = set(json.load(open(os.environ["TODO"]))) if "TODO" in os.environ else None
for i in range(first, last, step):
    if todo is not None and (i not in todo or os.path.exists(os.path.join(out, f"{i:05d}.jpg"))): continue
    f = dict(frames[i]); yaw = f.pop("yaw"); nod = f.pop("nod", 0); j = extra(f, yaw, nod)
    for name, p in j.items(): pins[name].location = world(p)
    spot = world(j["root"])
    rig.matrix_world = Matrix.Translation(spot) @ Matrix.Rotation(-yaw, 4, "Z") @ Matrix.Translation(-R["root"])
    scene.render.filepath = os.path.join(out, f"{i:05d}.jpg")
    bpy.ops.render.render(write_still=True)
