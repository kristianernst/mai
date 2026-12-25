"""A photograph of the player. blender ... --python still.py -- <out.png> key=value ..."""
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
import studio as S  # noqa: E402


# One table for Cycles and for the app. "shader" names the app's fragment function.
FINISHES = {
    "paint": dict(shader="Paint", color="#EDE9E0", rough=0.42),
    "perforated": dict(shader="Band", color="#E6E2D8", rough=0.5, more=(0.0445, 0.0118, 0.0215, 5)),
    "board": dict(shader="Board", color="#EDE9E0", rough=0.42),
    "dots": dict(shader="Band", color="#E6E2D8", rough=0.5, more=(0.0310, 0.0082, 0.0050, 2)),
    "felt": dict(shader="Felt", color="#3A3D45", rough=0.95),
    "rubber": dict(shader="Plain", color="#17181C", rough=0.7),
    "mat": dict(shader="Mat", color="#1D1F24", rough=0.7),
    "turned": dict(shader="Metal", color="#DCDDDE", rough=0.20, metal=1, more=(0.26, 0, 1, 0)),
    "metal": dict(shader="Metal", color="#D8D9DB", rough=0.18, metal=1, more=(0.20, 0, 0, 0)),
    "satin": dict(shader="Metal", color="#D3D4D6", rough=0.30, metal=1, more=(0, 0, 0, 0)),
    "ink": dict(shader="Plain", color="#1B1D23", rough=0.34),
    "accent": dict(shader="Plain", color=S.ACCENT, rough=0.32),
    "lamp": dict(shader="Lamp", color="#EAF6FF", rough=0.4),
    "hole": dict(shader="Plain", color="#0C0D10", rough=0.8),
    "print": dict(shader="Print", color="#22252E", rough=0.6),
    "acrylic": dict(shader="Glass", color="#F4F8F8", rough=0.0),
    "coping": dict(shader="Coping", color="#EFE8DA", rough=0.42),
    "water": dict(shader="Water", color="#7FD3D6", rough=0.02),
    "duck": dict(shader="Plain", color="#FFC312", rough=0.24),
    "beak": dict(shader="Plain", color="#FF6A13", rough=0.28),
    "gem": dict(shader="Gem", color="#FFFFFF", rough=0.0),
    "sea": dict(shader="Sea", color="#0E3A5C", rough=0.12),
    "cloud": dict(shader="Cloud", color="#FFFFFF", rough=0.9),
    "wood": dict(shader="Wood", color="#4A2A17", rough=0.38),
    "sand": dict(shader="Sand", color="#D9CDB6", rough=0.9),
    "stone": dict(shader="Stone", color="#4A4C4F", rough=0.75),
    "pizza": dict(shader="Pizza", color="#C98A4B", rough=0.4),
    "vinyl": dict(shader="Vinyl", color="#050506", rough=0.3),
    "label": dict(shader="Label", color="#E7B65C", rough=0.55),
}


def materials():
    made = {"perforated": S.perforated(color=FINISHES["perforated"]["color"], pitch=0.0445, hole=0.0118, low=0.0215, high=0.0215 + 0.0445 * 5),
            "vinyl": S.vinyl(), "turned": S.turned(FINISHES["turned"]),
            "lamp": S.material("lamp", "#EAF6FF", rough=0.4, emit="#EAF6FF", power=5),
            "acrylic": S.acrylic(), "print": S.printed(os.path.join(HERE, "textures", "decals.png"), FINISHES["print"]["color"])}
    for name, f in FINISHES.items():
        if name not in made:
            made[name] = S.material(name, f["color"], rough=f["rough"], metal=f.get("metal", 0), noise=0.25 if name == "paint" else 0)
    return made


def prints():
    out = []
    for line in open(os.path.join(HERE, "textures", "decals.txt")):
        name, *values = line.split()
        x, y, w, h, u0, v0, u1, v1 = map(float, values)
        z = D.DECK + 0.0008
        out.append(kit.Part("print-" + name, np.array([[x, y, z], [x + w, y, z], [x + w, y + h, z], [x, y + h, z]]), np.tile([0, 0, 1.0], (4, 1)),
                            [(0, 1, 2, 3)], "print", np.array([[u0, v1], [u1, v1], [u1, v0], [u0, v0]])))
    return out


def build(progress=0.35, lid=None, playing=True, ribs=True, height=0.0205, disc=discs.long_player, rest=False, spin=0.0, volume=-40, mats=None):
    mats = mats or materials()

    def group(name, parts, at=(0, 0, 0), parent=None):
        g = S.empty(name, at, parent)
        for p in parts:
            S.add(p, mats[p.material], g)
        return g
    group("body", D.body() + D.fittings() + D.lamp() + prints())
    p = group("platter", D.platter(ribs), (0, 0, D.DECK))
    p.rotation_euler.z = math.radians(-spin)
    if disc:
        q = group("disc", disc(), (0, 0, D.MAT))
        q.rotation_euler.z = math.radians(-spin)
    turn = 0 if rest else -D.swing(D.groove(progress))
    y = group("yoke", D.yoke(), D.PIVOT)
    y.rotation_euler.z = math.radians(turn)
    a = group("arm", D.arm(), (0, 0, 0), y)
    a.rotation_euler.x = math.radians(D.pitch(height + (0.03 if rest else 0)))
    v = group("volume", D.volume(), (D.VOLUME, D.ROW, D.DECK))
    v.rotation_euler.z = math.radians(-volume)
    group("switch", D.switch(), (D.SPEED, D.ROW - 0.031, D.DECK + 0.001))
    group("start", D.start(), (D.START, D.ROW, D.DECK - (0.012 if playing else 0)))
    if lid is not None:
        c = group("cover", D.cover(), D.HINGE)
        c.rotation_euler.x = math.radians(-lid)
        group("hinges", D.hinges())


def app_camera(width, height, lid, elevation=50.0, bleed=0.0):
    """The app's own framing, from PlayerScene.camera, for side by side frames."""
    s, c = math.sin(math.radians(elevation)), math.cos(math.radians(elevation))
    low, high = [-1.10, -1.045 * s], [1.72, 1.03 * s + 0.72 * c]
    if lid:
        a = math.radians(57)
        high[1] = max(high[1], (D.HINGE[1] - 2.15 * math.cos(a) + 0.39 * math.sin(a)) * s + (D.HINGE[2] + 2.15 * math.sin(a) + 0.39 * math.cos(a)) * c)
    low, high = [low[0] - 0.05, low[1] - 0.13], [high[0] + 0.06, high[1] + 0.03]
    scale = min(width / (high[0] - low[0]), height / (high[1] - low[1]))
    x, y = (low[0] + high[0]) / 2, ((low[1] + high[1]) / 2 - 0.3 * c) / s
    S.camera(target=(x, y, 0.3), width=width / scale, elevation=elevation)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    opt = dict(a.split("=") for a in args[1:])
    dark = opt.get("dark") == "1"
    S.reset()
    S.rig(dark)
    build(progress=float(opt.get("progress", 0.35)), lid=float(opt["lid"]) if "lid" in opt else None, rest=opt.get("rest") == "1", playing=opt.get("rest") != "1")
    if "app" in opt:
        w, h = (int(v) for v in opt["app"].split("x"))
        k = float(opt.get("scale", 3))
        app_camera(w, h, "lid" in opt)
        S.render(args[0], (int(w * k), int(h * k)), int(opt.get("samples", 96)), bounces=14)
        sys.exit()
    size = int(opt.get("size", 720))
    aspect = float(opt.get("aspect", 0.8))
    S.camera(target=(float(opt.get("x", 0.30)), float(opt.get("y", 0.0)), 0.30), width=float(opt.get("width", 3.1)),
             yaw=float(opt.get("yaw", 0)), elevation=float(opt.get("el", 50)))
    S.render(args[0], (size, int(size * aspect)), int(opt.get("samples", 64)), bounces=14)
