"""Four bodies for the same mechanism, to choose a form before refining one.

blender --background --factory-startup -t 8 --python studies.py -- <out dir> <name> [size] [samples]
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402

import kit  # noqa: E402
import studio as S  # noqa: E402
from kit import bar, circle, extrude, lathe, merge, path, rot, tube  # noqa: E402

DECK = 0.40


def slab(outline, out, low=0.045, high=DECK, hole=None):
    """Feet in shadow, a perforated band, then a thin lid with a crisp edge."""
    holes = [] if hole is None else [circle(hole, 160)[0]]
    band = extrude("band", outline, out, [(-0.012, low, 0), (-0.012, high - 0.045, 0)], "perforated", lid=False)
    foot = extrude("foot", outline, out, [(-0.12, 0.0), (-0.12, low)], "rubber", lid=False)
    base = extrude("base", outline, out, [(-0.14, low), (-0.012, low, 0), (-0.012, low + 0.028, 0), (-0.02, low + 0.028)], "paint", lid=False)
    top = extrude("top", outline, out, [(-0.02, high - 0.052), (0, high - 0.052, 0.004), (0, high, 0.012), (-0.03, high)], "paint", holes=holes)
    return [foot, base, band, top]


def platter(z=DECK):
    body = lathe("platter", [(1.00, z - 0.03), (1.045, z - 0.03, 0.004), (1.045, z + 0.082, 0.012), (1.012, z + 0.085, 0.004), (1.012, z + 0.078)], 256, "turned")
    mat = lathe("mat", [(1.012, z + 0.079), (0.0, z + 0.079)][::1], 160, "rubber")
    pin = lathe("pin", [(0.022, z + 0.08), (0.022, z + 0.165, 0.016), (0.0, z + 0.18)], 32, "metal", seg=8)
    return [body, mat, pin]


def record(z=DECK + 0.08):
    disc = lathe("disc", [(0.0, z), (0.992, z, 0.004), (1.0, z + 0.011, 0.008), (0.985, z + 0.024, 0.006), (0.965, z + 0.021, 0.01), (0.0, z + 0.021)], 256, "vinyl")
    label = lathe("label", [(0.40, z + 0.0212), (0.40, z + 0.0235, 0.002), (0.0, z + 0.0235)], 128, "label")
    return [disc, label]


def arm(pivot, z=DECK, r=0.80, length=1.50, rest=False):
    """Swing to a groove of radius `r` and lie on it."""
    px, py = pivot
    d = math.hypot(px, py)
    home = math.degrees(math.atan2(-py, -px))
    bend = math.degrees(math.acos((d * d + length ** 2 - r * r) / (2 * d * length)))
    azimuth = -90 if rest else home + bend
    top = z + 0.27
    low = z + 0.103
    pitch = -math.degrees(math.asin((top - low - 0.093) / length))
    # Built along +x from the pivot, then pitched and turned.
    pipe = tube("pipe", np.stack([np.linspace(-0.20, length - 0.16, 8), np.zeros(8), np.zeros(8)], 1), 0.0235, "satin")
    weight = lathe("weight", [(0.0, -0.085), (0.088, -0.085, 0.01), (0.088, 0.085, 0.01), (0.0, 0.085)], 64, "metal").turned(rot("y", 90)).moved(-0.255)
    shell = bar("shell", 0.052, 0.135, -0.012, 0.012, 0.03, 0.004, "satin").turned(rot("z", -90))
    body = bar("cartridge", 0.043, 0.075, -0.068, -0.012, 0.008, 0.004, "ink").turned(rot("z", -90)).moved(0.045)
    lift = tube("lift", [(0.06, 0.045, 0.0), (0.075, 0.09, 0.002), (0.088, 0.135, 0.014), (0.092, 0.16, 0.026)], 0.008, "accent", 12)
    tip = tube("tip", [(0.085, 0, -0.064), (0.115, 0, -0.093)], [0.006, 0.002], "metal", 10)
    head = [p.turned(rot("z", 21)).moved(length - 0.105, -0.038) for p in (shell, body, lift, tip)]
    parts = [p.turned(rot("z", azimuth) @ rot("y", -pitch)).moved(px, py, top) for p in [pipe, weight] + head]
    ring = lathe("ring", [(0.225, z), (0.225, z + 0.028, 0.006), (0.0, z + 0.028)], 96, "metal").moved(px, py)
    post = lathe("post", [(0.105, z + 0.02), (0.105, z + 0.19, 0.012), (0.0, z + 0.19)], 64, "ink").moved(px, py)
    cheeks = [bar("cheek", 0.05, 0.014, z + 0.18, z + 0.315, 0.01, 0.004, "metal").moved(0, s * 0.052).turned(rot("z", azimuth)).moved(px, py) for s in (-1, 1)]
    return parts + [ring, post] + cheeks


def knob(x, y, r, h, mat="metal", z=DECK):
    body = lathe("knob", [(r, z + 0.004), (r, z + h, 0.012), (r * 0.9, z + h - 0.002, 0.004), (0, z + h - 0.006)], 96, mat).moved(x, y)
    return [body]


def key(x, y, r=0.085, z=DECK):
    ring = lathe("bezel", [(r + 0.016, z), (r + 0.016, z + 0.006, 0.002), (r, z + 0.006)], 64, "metal").moved(x, y)
    cap = lathe("key", [(r, z), (r, z + 0.035, 0.012), (r * 0.6, z + 0.028, 0.03), (0, z + 0.026)], 64, "accent").moved(x, y)
    return [ring, cap]


def pill(x, y, z=DECK, w=0.022, h=0.056):
    return [bar("lamp", w, h, z - 0.002, z + 0.004, w * 0.999, 0.001, "lamp").moved(x, y)]


def d_shape(left=1.17, right=1.70, corner=0.10, seg=10):
    """Round where the record is round, square where the arm is."""
    a = np.linspace(math.pi / 2, 3 * math.pi / 2, 97)
    arc = np.stack([np.cos(a), np.sin(a)], 1)
    p, n = path([(0.0, -left), (right, -left, corner), (right, left, corner), (0.0, left)], seg)
    return np.vstack([arc * left, p[1:-1]]), np.vstack([arc, n[1:-1]])


def rounded(x0, x1, y0, y1, corner=0.10, seg=10):
    return path([(x1, y0, corner), (x1, y1, corner), (x0, y1, corner), (x0, y0, corner)], seg, closed=True)


def bow():
    o, n = d_shape()
    y = -0.96
    return (slab(o, n, hole=1.062) + platter() + record() + arm((1.26, 0.74)) +
            pill(0.72, y) + knob(0.93, y, 0.06, 0.05) + knob(1.18, y, 0.105, 0.09) + key(1.47, y))


def square():
    o, n = rounded(-1.17, 1.72, -1.17, 1.17)
    y = 0.96
    return (slab(o, n, hole=1.062) + platter() + record() + arm((1.32, 0.60)) +
            key(1.50, -0.96) + knob(1.22, -0.96, 0.105, 0.09) + pill(0.98, -0.96) + knob(-1.0, -y, 0.06, 0.05))


def spine():
    """A narrow beam. The record floats past both edges."""
    o, n = rounded(-1.30, 1.72, -0.44, 0.44, 0.10)
    parts = slab(o, n) + [p.moved(0, 0, 0.06) for p in platter() + record()]
    parts += [lathe("hub", [(0.30, DECK), (0.30, DECK + 0.06)], 96, "ink")]
    parts += [p.moved(0, 0, 0.0) for p in arm((1.40, 0.24), z=DECK + 0.06, length=1.40)]
    return parts + key(1.55, -0.26) + knob(1.32, -0.26, 0.085, 0.09) + pill(1.14, -0.26)


def console():
    """Speaker field beside the record."""
    o, n = rounded(-1.17, 2.62, -1.17, 1.17)
    parts = slab(o, n, hole=1.062) + platter() + record() + arm((1.26, 0.74))
    dots = []
    for i in range(10):
        for j in range(24):
            dots.append(lathe("dot", [(0.026, DECK + 0.0006), (0, DECK + 0.0006)], 16, "hole").moved(1.86 + i * 0.066, -0.76 + j * 0.076))
    return parts + [merge("dots", dots, "hole")] + key(2.45, -0.96) + knob(2.18, -0.96, 0.105, 0.09) + pill(1.94, -0.96)


STUDIES = {"bow": (bow, 3.5, 0.25), "square": (square, 3.5, 0.28), "spine": (spine, 3.6, 0.2), "console": (console, 4.4, 0.72)}


def materials(dark=False):
    return {
        "paint": S.material("paint", "#ECE8DE", rough=0.42, noise=0.3),
        "perforated": S.perforated(),
        "rubber": S.material("rubber", "#17181C", rough=0.72),
        "turned": S.material("turned", "#D9DADB", rough=0.24, metal=1, aniso=0.75, turn=0.0),
        "metal": S.material("metal", "#D6D7D9", rough=0.22, metal=1, aniso=0.6, turn=0.0),
        "satin": S.material("satin", "#D3D4D6", rough=0.28, metal=1),
        "ink": S.material("ink", "#1A1C22", rough=0.36),
        "accent": S.material("accent", S.ACCENT, rough=0.34),
        "vinyl": S.vinyl(),
        "label": S.material("label", "#E7B65C", rough=0.55),
        "lamp": S.material("lamp", "#EAF6FF", rough=0.4, emit="#EAF6FF", power=6),
        "hole": S.material("hole", "#0C0D10", rough=0.8),
    }


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    out, name = args[0], args[1]
    size, samples = int(args[2]) if len(args) > 2 else 480, int(args[3]) if len(args) > 3 else 48
    yaw = float(args[4]) if len(args) > 4 else 0
    build, width, middle = STUDIES[name]
    S.reset()
    S.rig()
    mats = materials()
    for part in build():
        S.add(part, mats[part.material])
    S.camera(target=(middle, 0, 0.22), width=width, yaw=yaw)
    S.render(os.path.join(out, f"{name}{'' if yaw == 0 else int(yaw)}.png"), (size, int(size * 0.86)), samples)
