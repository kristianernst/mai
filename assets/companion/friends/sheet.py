"""Tile the concept renders with names, one line each, and a 28 pt silhouette test."""
import sys

from PIL import Image, ImageDraw, ImageFont

src, out = sys.argv[1], sys.argv[2]
ideas = [("bloom", "Bloom", "A seed that grew a\ngramophone horn"), ("fortyfive", "Forty-Five", "A plump record, tone arm\nswept over like a fringe"),
         ("squeeze", "Squeeze", "A concertina that\nbreathes to talk"), ("tempo", "Tempo", "A metronome that keeps\nits own time"),
         ("plectrum", "Plectrum", "A well used guitar pick\nwith cans on"), ("lyre", "Lyre", "Strings that ring when\nit speaks"),
         ("stack", "Stack", "A song turned on a lathe,\none ring per band"), ("chime", "Chime", "A pearl bell with feet\nfor a clapper")]
cell, gap, head = 440, 0, 150
rounded = "/System/Library/Fonts/SFNSRounded.ttf"


def font(size, weight="Regular"):
    f = ImageFont.truetype(rounded, size)
    try:
        f.set_variation_by_name(weight)
    except Exception:
        pass
    return f


W = cell * 8
sheet = Image.new("RGB", (W, head + cell * 2 + 330), "#FBF8F0")
d = ImageDraw.Draw(sheet)
d.text((56, 44), "Mai, eight directions", font=font(58, "Bold"), fill="#111827")
d.text((56 + 640, 66), "Same face, same light. Rendered in Blender from scripts.", font=font(30), fill="#6B7280")
for i, (key, name, idea) in enumerate(ideas):
    x = i * cell
    for row, mode in enumerate(("light", "dark")):
        sheet.paste(Image.open(f"{src}/{key}-{mode}.png").convert("RGB").resize((cell, cell), Image.LANCZOS), (x, head + row * cell))
    y = head + 2 * cell + 26
    d.text((x + 40, y), name, font=font(36, "Bold"), fill="#111827")
    d.multiline_text((x + 40, y + 48), idea, font=font(24), fill="#4B5563", spacing=6)
    # 28 pt at 3x, plus the same shape as a one colour silhouette.
    face = Image.open(f"{src}/{key}-mask.png").convert("RGBA")
    box = face.getchannel("A").point(lambda a: 255 if a > 20 else 0).getbbox()
    side = max(box[2] - box[0], box[3] - box[1])
    cx, cy = (box[0] + box[2]) / 2, (box[1] + box[3]) / 2
    crop = face.crop((int(cx - side / 2), int(cy - side / 2), int(cx + side / 2), int(cy + side / 2))).resize((84, 84), Image.LANCZOS)
    sheet.paste(crop, (x + 40, y + 140), crop)
    ink = Image.new("RGBA", crop.size, "#111827")
    sheet.paste(ink, (x + 164, y + 140), crop.getchannel("A"))
d.text((40, head + 2 * cell + 26 + 240), "Bottom row: 28 pt at 3x, in colour and as a silhouette", font=font(22), fill="#9CA3AF")
sheet.save(out)
print(out, sheet.size)
