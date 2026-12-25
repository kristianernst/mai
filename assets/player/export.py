"""Writes the files the app loads. blender ... --python export.py -- <disc> ...

The shapes are plain numpy. Blender is here for its Python, which has OpenVDB.
"""
import os
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np  # noqa: E402

import discs  # noqa: E402
import kit  # noqa: E402
import pack  # noqa: E402

OUT = os.path.join(HERE, "..", "..", "Mai", "Resources", "Player")

# The app's materials: the fragment function that draws one, its colour and how rough it is.
FINISHES = {
    "ink": dict(shader="Plain", color="#1B1D23", rough=0.34),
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


def linear(color):
    c = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def disc(name, build, textures=(), rider=None, **info):
    p = pack.Pack(name, **info)
    for key, file, block, srgb in textures:
        p.compressed(key, os.path.join(HERE, "textures", file + ".png"), block, srgb)
    # A rider is something that sits on the disc but moves on its own.
    for node, parts in (("disc", build()), ("rider", rider() if rider else [])):
        merged = {}
        for part in parts:
            merged.setdefault(part.material, []).append(part)
        for material, list_ in merged.items():
            q = kit.merge(material, list_, material)
            q.ao = np.concatenate([x.ao if x.ao is not None else np.ones(len(x.v)) for x in list_])
            p.mesh(node, q)
    used = {m["material"] for m in p.head["meshes"]}
    p.head["info"]["finishes"] = {n: {"shader": f["shader"], "color": [*linear(f["color"]), f["rough"]]} for n, f in FINISHES.items() if n in used}
    p.write(os.path.join(OUT, name + ".disc"))


DISCS = {
    "long-player": dict(build=discs.long_player),
    "margherita": dict(build=discs.margherita, textures=[("color", "margherita-color", "5x5", True), ("shape", "margherita-shape", "5x5", False)]),
    "deep-end": dict(build=discs.deep_end, rider=discs.duck, textures=[("caustics", "caustics", "4x4", False)]),
    "southerly": dict(build=discs.southerly, textures=[("color", "southerly", "4x4", False)]),
    "raked": dict(build=discs.raked, textures=[("shape", "raked", "4x4", False)], stones=[list(map(float, s)) for s in discs.STONES]),
    "brilliant": dict(build=discs.brilliant),
}

if __name__ == "__main__":
    for name in sys.argv[sys.argv.index("--") + 1:]:
        disc(name, **DISCS[name])
