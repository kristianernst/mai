"""What is printed on the deck, drawn with the system font. Run with python3 (needs Pillow).

Two quads share one atlas: the control row on top, the arm's scale below.
"""
import math
import os
import re

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
source = open(os.path.join(HERE, "deck.py")).read()


def number(name):
    return float(re.search(rf"^{name}\s*=\s*([-0-9.]+)", source, re.M).group(1))


STEP, ROW, ROUND, REACH = number("STEP"), number("ROW"), number("ROUND"), number("REACH")
SPEED, VOLUME = 1.45 - 2 * STEP, 1.45 - STEP
PIVOT = (VOLUME, 0.70)
SIZE = 1024
# (left, bottom, width, height) on the deck, and the matching box in the atlas.
ROWBOX = (0.86, ROW - 0.17, 0.50, 0.34)
ARMBOX = (PIVOT[0] - 0.27, PIVOT[1] - 0.27, 0.30, 0.27)
SS = 4


def draw(path):
    image = Image.new("L", (SIZE * SS, SIZE * SS), 0)
    d = ImageDraw.Draw(image)

    def place(box, top, scale):
        def at(x, y):
            return ((x - box[0]) * scale * SS, (top + (box[1] + box[3] - y) * scale) * SS)
        return at

    def tick(at, scale, x0, y0, x1, y1, width):
        a, b = at(x0, y0), at(x1, y1)
        w = width * scale * SS
        d.line([a, b], fill=255, width=max(1, round(w)))
        for p in (a, b):
            d.ellipse([p[0] - w / 2, p[1] - w / 2, p[0] + w / 2, p[1] + w / 2], fill=255)

    s1 = SIZE / ROWBOX[2]
    row = place(ROWBOX, 0, s1)
    font = ImageFont.truetype("/System/Library/Fonts/SFNS.ttf", round(0.047 * s1 * SS))
    font.set_variation_by_axes([100, 28, 400, 560])
    for text, y in (("45", ROW + 0.098), ("33", ROW - 0.098)):
        x0, y0, x1, y1 = d.textbbox((0, 0), text, font=font)
        cx, cy = row(SPEED, y)
        d.text((cx - (x0 + x1) / 2, cy - (y0 + y1) / 2), text, font=font, fill=255)
    for k in range(11):
        a = math.radians(-135 + 27 * k)
        long = 0.146 if k in (0, 10) else 0.137
        s, c = math.sin(a), math.cos(a)
        tick(row, s1, VOLUME + s * 0.124, ROW + c * 0.124, VOLUME + s * long, ROW + c * long, 0.0042)

    top = round(ROWBOX[3] * s1) + 8
    s2 = min((SIZE - top) / ARMBOX[3], SIZE / ARMBOX[2])
    arm = place(ARMBOX, top, s2)
    dist, toward = math.hypot(*PIVOT), math.atan2(PIVOT[0], PIVOT[1])
    for k in range(11):
        r = 0.945 + (0.465 - 0.945) * k / 10
        a = toward - math.acos((dist * dist + REACH ** 2 - r * r) / (2 * dist * REACH))
        far = 0.236 if k in (0, 5, 10) else 0.224
        s, c = -math.sin(a), -math.cos(a)
        tick(arm, s2, PIVOT[0] + s * 0.206, PIVOT[1] + c * 0.206, PIVOT[0] + s * far, PIVOT[1] + c * far, 0.0034)
    image.resize((SIZE, SIZE), Image.LANCZOS).save(path)
    boxes = {"row": (*ROWBOX, 0, 0, 1, ROWBOX[3] * s1 / SIZE), "arm": (*ARMBOX, 0, top / SIZE, ARMBOX[2] * s2 / SIZE, (top + ARMBOX[3] * s2) / SIZE)}
    with open(os.path.splitext(path)[0] + ".txt", "w") as f:
        for name, box in boxes.items():
            f.write(name + " " + " ".join(f"{v:.6f}" for v in box) + "\n")


if __name__ == "__main__":
    draw(os.path.join(HERE, "textures", "decals.png"))
