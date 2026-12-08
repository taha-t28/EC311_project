"""Render the Mrs. Munch and bonus-item sprites to PNGs for review.

    python tools/preview_sprites.py

Reads sprite_mrs.mem / sprite_item.mem (made by tools/gen_assets.tcl) and
writes docs/sprites/mrs_munch.png (4 directions x 2 frames) and
docs/sprites/items.png (the 7 bonus items, with their points), drawn with the
colours sprite_engine.v uses, 8x size on a dark background.
"""
import os

from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.normpath(os.path.join(HERE, "..", "pacman_EC311.srcs", "sources_1", "new"))
OUT = os.path.normpath(os.path.join(HERE, "..", "docs", "sprites"))
S = 8

# keep in step with sprite_engine.v
MRS_PAL = {1: 0xF7C, 2: 0xFFF, 3: 0x000, 4: 0xF22}
ITEM_PAL = [(0x93E, 0x3B3, 0xFFF), (0xF4A, 0xFFF, 0xDB8), (0xF9C, 0xDA5, 0xB22),
            (0xDA6, 0xF6B, 0xFFF), (0xF33, 0x2A2, 0x000), (0x7FC, 0xDA5, 0xF48),
            (0x4DF, 0xFFF, 0x26F)]
ITEM_NAMES = ["grapes 100", "lollipop 200", "cupcake 500", "donut 700",
              "melon 1000", "ice cream 2000", "diamond 5000"]


def rgb(c):
    return ((c >> 8) * 17, ((c >> 4) & 15) * 17, (c & 15) * 17)


def load(name):
    vals = []
    with open(os.path.join(SRC, name)) as f:
        for line in f:
            line = line.split("//")[0].strip()
            vals += [int(v, 16) for v in line.split()]
    return vals


def draw(sheet, vals, base, pal, x0, y0):
    for r in range(16):
        for c in range(16):
            v = vals[base + r * 16 + c]
            if v:
                d = ImageDraw.Draw(sheet)
                d.rectangle([x0 + c * S, y0 + r * S, x0 + c * S + S - 1, y0 + r * S + S - 1],
                            fill=rgb(pal[v]))


def main():
    os.makedirs(OUT, exist_ok=True)
    cell, pad, lab = 16 * S, 12, 16
    mrs = load("sprite_mrs.mem")
    sheet = Image.new("RGB", (pad + 4 * (cell + pad), pad + 2 * (cell + pad + lab)), (0, 0, 40))
    d = ImageDraw.Draw(sheet)
    for f in range(2):
        for k, name in enumerate(["up", "right", "down", "left"]):
            x, y = pad + k * (cell + pad), pad + f * (cell + pad + lab)
            d.text((x, y), f"{name}, frame {f}", fill=(255, 255, 255))
            draw(sheet, mrs, (k * 2 + f) * 256, MRS_PAL, x, y + lab)
    sheet.save(os.path.join(OUT, "mrs_munch.png"))

    items = load("sprite_item.mem")
    sheet = Image.new("RGB", (pad + 7 * (cell + pad), pad + cell + lab + pad), (0, 0, 40))
    d = ImageDraw.Draw(sheet)
    for k in range(7):
        x = pad + k * (cell + pad)
        d.text((x, pad), ITEM_NAMES[k], fill=(255, 255, 255))
        draw(sheet, items, k * 256, {1: ITEM_PAL[k][0], 2: ITEM_PAL[k][1], 3: ITEM_PAL[k][2]},
             x, pad + lab)
    sheet.save(os.path.join(OUT, "items.png"))
    print(f"previews in {OUT}")


if __name__ == "__main__":
    main()
