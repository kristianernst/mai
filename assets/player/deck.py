"""Plainsong, the record player.

Round where the record is round, square where the arm is. The platter is the
round end of the body, so a hand can take the record by its edge.

Every moving part is its own node with its own pivot. The app poses the same
nodes, so the numbers here are the only place the geometry is described.
"""
import math

import numpy as np

import kit
from kit import bar, circle, extrude, lathe, merge, path, rot, sheet, tube

# ---------------------------------------------------------------- the grid

DECK = 0.390          # Top of the deck
PLATE = 1.045         # Platter radius
ROUND = 1.026         # Body radius at the round end. The platter overhangs a hair.
RIGHT = 1.660
MAT = DECK + 0.104    # What a disc stands on
STEP = 0.24           # Controls sit on this pitch
ROW = -0.815
LAMP, SPEED, VOLUME, START = (1.45 - STEP * k for k in (3, 2, 1, 0))
PIVOT = (VOLUME, 0.70, DECK + 0.262)
REACH = 1.250         # Pivot to stylus. Shorter than pivot to spindle, so a straight arm stays near the tangent.
DROP = 0.105          # Stylus below the arm's axis
HINGE = (0.0, 1.050, DECK + 0.012)


def outline(grow=0.0, corner=0.085, seg=12):
    a = np.linspace(math.pi / 2, 3 * math.pi / 2, 129)
    arc = np.stack([np.cos(a), np.sin(a)], 1)
    h = ROUND + grow
    p, n = path([(0.0, -h), (RIGHT + grow, -h, corner + grow), (RIGHT + grow, h, corner + grow), (0.0, h)], seg)
    return np.vstack([arc * h, p[1:-1]]), np.vstack([arc, n[1:-1]])


def body():
    o, d = outline()
    top = DECK
    feet = extrude("feet", o, d, [(-0.11, 0.0), (-0.11, 0.05)], "rubber", lid=False)
    base = extrude("base", o, d, [(-0.13, 0.042), (-0.010, 0.042, 0.006), (-0.010, 0.074, 0), (-0.016, 0.074)], "paint", lid=False)
    band = extrude("band", o, d, [(-0.016, 0.070 + (top - 0.120) * k / 8) for k in range(9)], "perforated", lid=False)
    # The well under the platter is open, so the gap at its edge is truly dark.
    well = circle(0.97, 192)[0]
    lid = extrude("top", o, d, [(-0.020, top - 0.056), (0.0, top - 0.056, 0.005), (0.0, top, 0.011), (-0.030, top)], "paint", holes=[well], seg=8)
    shaft = lathe("well", [(0.97, top), (0.97, top - 0.04), (0.0, top - 0.04)], 96, "rubber")
    shaft.n[:, :2] *= -1
    return [feet, base, band, lid, shaft]


def fittings():
    """Things fixed to the deck."""
    z = DECK
    x, y, _ = PIVOT
    parts = [
        lathe("plinth", [(0.190, z), (0.190, z + 0.020, 0.007), (0.0, z + 0.020)], 128, "metal").moved(x, y),
        lathe("bezel", [(0.104, z), (0.104, z + 0.006, 0.003), (0.090, z + 0.006, 0.002), (0.090, z)], 96, "metal").moved(START, ROW),
        lathe("skirt", [(0.106, z), (0.106, z + 0.006, 0.003), (0.0, z + 0.006)], 96, "metal").moved(VOLUME, ROW),
    ]
    # A slot for the speed switch, cut into a small plate.
    slot, _ = path([(0.0245, -0.062, 0.0244), (0.0245, 0.062, 0.0244), (-0.0245, 0.062, 0.0244), (-0.0245, -0.062, 0.0244)], 10, closed=True)
    parts.append(sheet("slot", slot, z + 0.0012, "hole").moved(SPEED, ROW))
    # The arm lies in this clip when it is home.
    parts.append(lathe("stalk", [(0.020, z), (0.020, z + 0.158, 0.004), (0.0, z + 0.158)], 40, "metal").moved(x, -0.16))
    cup, _ = path([(-0.040, 0.060, 0.006), (-0.040, 0.0, 0.030), (0.040, 0.0, 0.030), (0.040, 0.060, 0.006),
                   (0.028, 0.060, 0.006), (0.028, 0.012, 0.020), (-0.028, 0.012, 0.020), (-0.028, 0.060, 0.006)][::-1], 6, closed=True)
    _, cd = path([(-0.040, 0.060, 0.006), (-0.040, 0.0, 0.030), (0.040, 0.0, 0.030), (0.040, 0.060, 0.006),
                  (0.028, 0.060, 0.006), (0.028, 0.012, 0.020), (-0.028, 0.012, 0.020), (-0.028, 0.060, 0.006)][::-1], 6, closed=True)
    clip = extrude("clip", cup, -cd, [(-0.002, -0.022), (0.0, -0.020), (0.0, 0.020), (-0.002, 0.022)], "ink", base=True)
    parts.append(clip.turned(rot("x", 90)).moved(x, -0.16, z + 0.150))
    return parts


def lamp():
    w, h = 0.0245, 0.062
    glass = bar("lamp", w, h, DECK - 0.004, DECK + 0.007, w * 0.996, 0.004, "lamp", seg=14)
    return [glass.moved(LAMP, ROW)]


def platter(ribs=True):
    """Origin on the spindle at deck height. The app draws the mat's ribs in its shader."""
    rim = lathe("platter", [(0.95, 0.012), (PLATE, 0.012, 0.005), (PLATE, 0.100, 0.014), (1.014, 0.103, 0.004), (1.012, 0.096)], 288, "turned", seg=8)
    line = [(1.012, 0.098)]
    for k in range(46 if ribs else 0):
        r = 0.985 - k * 0.0125
        line += [(r + 0.0040, 0.1035, 0.0015), (r - 0.0040, 0.1035, 0.0015), (r - 0.0062, 0.1005)]
    line += [(0.40, 0.1005), (0.0, 0.1005)] if ribs else [(1.004, 0.1035, 0.002), (0.0, 0.1035)]
    mat = lathe("mat", line, 192 if ribs else 128, "mat", seg=2)
    pin = lathe("pin", [(0.0215, 0.099), (0.0215, 0.214, 0.019), (0.0, 0.228)], 48, "metal", seg=10)
    return [rim, mat, pin]


def yoke():
    """Turns with the arm. A round post, slotted for the tube to pass through."""
    lift = PIVOT[2] - DECK
    foot = lathe("post", [(0.092, 0.020), (0.092, 0.160, 0.0), (0.0, 0.160)], 96, "ink").moved(0, 0, -lift)
    cheeks = []
    r, gap = 0.092, 0.036
    for s in (-1, 1):
        a = math.acos(gap / r)
        arc = np.linspace(-a, a, 40)
        o = np.stack([np.cos(arc) * r, np.sin(arc) * r], 1)
        d = np.stack([np.cos(arc), np.sin(arc)], 1)
        o = np.vstack([o, [[gap, o[-1, 1]], [gap, o[0, 1]]]])
        d = np.vstack([d, [[-1, 0], [-1, 0]]])
        # Doubled corners keep the flat inside face flat.
        o = np.vstack([o[:40], o[39:40], o[41:42] * 0 + [gap, o[0, 1]]])
        d = np.vstack([d[:40], [[-1, 0]], [[-1, 0]]])
        cheek = extrude("cheek", o, d, [(0, 0.160 - lift), (0, 0.034, 0.008), (-0.010, 0.034)], "ink", seg=4)
        # Along the arm the slot is open. The arm runs along +y here.
        cheeks.append(cheek if s > 0 else cheek.turned(rot("z", 180)))
    axle = lathe("axle", [(0.022, 0.0), (0.022, 0.008, 0.003), (0.0, 0.008)], 40, "metal")
    pins = [axle.turned(rot("y", 90)).moved(0.088), axle.turned(rot("y", -90)).moved(-0.088)]
    return [foot] + cheeks + pins


def arm():
    """Origin at the pivot, stylus toward -y at (0, -REACH, -DROP)."""
    end = -REACH
    pipe = tube("pipe", np.stack([np.zeros(10), np.linspace(0.20, end + 0.235, 10), np.zeros(10)], 1), 0.0225, "satin", 32)
    collar = lathe("collar", [(0.0, -0.035), (0.034, -0.035, 0.006), (0.034, 0.035, 0.006), (0.0, 0.035)], 48, "metal").turned(rot("x", 90))
    weight = lathe("weight", [(0.0, -0.070), (0.0855, -0.070, 0.010), (0.0855, 0.032, 0.0), (0.080, 0.034), (0.080, 0.044), (0.0855, 0.046, 0.0), (0.0855, 0.070, 0.010), (0.0, 0.070)],
                   96, "metal").turned(rot("x", 90)).moved(0, 0.250)
    # The tube flattens into a blade that carries the cartridge.
    neck = lathe("neck", [(0.0, -0.055), (0.0225, -0.055), (0.0265, -0.040, 0.004), (0.0265, 0.030, 0.006), (0.0, 0.030)], 40, "metal").turned(rot("x", 90)).moved(0, end + 0.240)
    blade = bar("blade", 0.0465, 0.128, -0.011, 0.011, 0.018, 0.004, "satin", seg=8).moved(0, end + 0.095)
    block = bar("cartridge", 0.0385, 0.066, -0.072, -0.011, 0.007, 0.004, "ink").moved(0, end + 0.062)
    nose = bar("nose", 0.0385, 0.012, -0.072, -0.034, 0.005, 0.003, "accent").moved(0, end + 0.004)
    # A finger lift. Orange marks what a hand may touch.
    curve = [(0.040, 0.0, 0.0), (0.075, -0.002, 0.001), (0.108, -0.006, 0.007), (0.134, -0.012, 0.022), (0.146, -0.016, 0.040)]
    lift = tube("lift", _smooth(curve, 18), np.linspace(0.0068, 0.0080, 18), "accent", 16).moved(0, end + 0.052)
    stylus = tube("stylus", _smooth([(0, 0.030, -0.066), (0, 0.010, -0.080), (0, 0.0, -DROP + 0.010), (0, 0.0, -DROP)], 14),
                  np.concatenate([np.full(9, 0.0050), np.linspace(0.0048, 0.0012, 5)]), "metal", 12)
    return [pipe, collar, weight, neck, blade, block, nose, lift, stylus]


def _smooth(points, count):
    p = np.asarray(points, float)
    t = np.linspace(0, 1, len(p))
    fine = np.linspace(0, 1, count)
    out = []
    for k in range(3):
        c = np.polyfit(t, p[:, k], min(3, len(p) - 1))
        out.append(np.polyval(c, fine))
    q = np.stack(out, 1)
    q += (p[0] - q[0])[None] * (1 - fine[:, None]) + (p[-1] - q[-1])[None] * fine[:, None]
    return q


def volume():
    """Origin on its axis at deck height. The line points at +y."""
    cap = lathe("volume", [(0.090, 0.007), (0.090, 0.098, 0.009), (0.076, 0.099, 0.004), (0.030, 0.0935, 0.10), (0.0, 0.0925)], 128, "metal", seg=8)
    line = bar("index", 0.0042, 0.024, 0.0, 0.0012, 0.003, 0.0004, "ink").moved(0, 0.050, 0.0962)
    return [cap, line]


def switch():
    """Slides along y. Origin at the middle of the slot."""
    nub = bar("switch", 0.0205, 0.0290, 0.0, 0.030, 0.0203, 0.007, "satin", seg=12)
    return [nub]


def start():
    cap = lathe("start", [(0.087, -0.03), (0.087, 0.036, 0.010), (0.070, 0.037, 0.006), (0.030, 0.0300, 0.12), (0.0, 0.0288)], 128, "accent", seg=8)
    return [cap]


def cover():
    """The lid. Origin on the hinge line."""
    hx, hy, hz = HINGE
    o, d = outline(grow=0.052)
    high = 0.418
    shell = extrude("cover", o, d, [(-0.021, 0.0), (0.0, 0.0, 0.004), (0.0, high, 0.030), (-0.05, high)], "acrylic", seg=8)
    inner = extrude("cover-in", o, d, [(-0.021, 0.0), (-0.021, high - 0.021, 0.012), (-0.05, high - 0.021)], "acrylic", seg=6)
    inner.n *= -1
    inner.f = [tuple(reversed(q)) for q in inner.f]
    glass = merge("cover", [shell, inner], "acrylic").moved(-hx, -hy, DECK - 0.028 - hz)
    return [glass]


def hinges():
    parts = []
    for x in (0.36, 1.30):
        barrel = lathe("barrel", [(0.0, -0.075), (0.021, -0.075, 0.004), (0.021, 0.075, 0.004), (0.0, 0.075)], 32, "metal").turned(rot("y", 90))
        parts.append(barrel.moved(x, HINGE[1] + 0.012, HINGE[2] - 0.006))
    return parts


# ---------------------------------------------------------------- where the arm goes


def swing(radius):
    """Degrees the arm turns from home to put the stylus at `radius`."""
    d = math.hypot(PIVOT[0], PIVOT[1])
    toward = math.degrees(math.atan2(PIVOT[0], PIVOT[1]))
    c = (d * d + REACH ** 2 - radius * radius) / (2 * d * REACH)
    return toward - math.degrees(math.acos(max(-1, min(1, c))))


def pitch(height):
    """Degrees to lower the stylus onto a surface `height` above the mat."""
    want = PIVOT[2] - (MAT + height)
    reach = math.hypot(REACH, DROP)
    return math.degrees(math.asin(want / reach) - math.asin(DROP / reach))


OUTER, INNER = 0.945, 0.465


def groove(progress):
    return OUTER + (INNER - OUTER) * progress
