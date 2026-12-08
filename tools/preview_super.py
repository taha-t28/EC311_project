"""Preview pictures for SUPER SPECIAL's look, to approve before any Verilog.

Reads (never writes) the game's font.mem and sprite_enemy.mem and draws:
  docs/super/wheel_screen.png   the pre-level wheel screen, 640x480, as the
                                VGA output would show it (12-bit colours)
  docs/super/enemy_looks.png    one enemy over the maze, 4x zoom: normal,
                                Max Munch see-through (two ways), Magnetic Ice

Run:  python tools/preview_super.py
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "pacman_EC311.srcs", "sources_1", "new")
OUT = os.path.join(ROOT, "docs", "super")

# 12-bit colours, as in the Verilog
WALL = 0x22D
PELLET = 0xFCA
BLACK = 0x000
WHITE = 0xEEE
YELLOW = 0xFE4
CYAN = 0x4DF
RED_ENEMY = 0xF33
ICE = 0xBEF          # proposed: frozen enemy body, icy light blue
ICE_DETAIL = 0xFFF

# proposed wheel slice colours (12-bit) and names, in wheel order
SLICES = [
    ("NORMAL", 0xFE4),        # yellow
    ("MAX MUNCH", 0xF80),     # orange
    ("MAGNETIC ICE", 0x8EF),  # icy blue
    ("PORTAL", 0xB5F),        # purple
    ("COMBO", 0x3D3),         # green
]


def rgb(c12):
    return ((c12 >> 8) & 15) * 17, ((c12 >> 4) & 15) * 17, (c12 & 15) * 17


def save_png(path, w, h, px):
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw.extend(rgb(px[y][x]))

    def chunk(tag, data):
        return (struct.pack(">I", len(data)) + tag + data +
                struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))

    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
        f.write(chunk(b"IDAT", zlib.compress(bytes(raw), 9)))
        f.write(chunk(b"IEND", b""))
    print("wrote", os.path.relpath(path, ROOT))


def mem_values(name, base):
    vals = []
    for line in open(os.path.join(SRC, name)):
        line = line.split("//")[0].strip()
        if line:
            vals.extend(int(t, base) for t in line.split())
    return vals


FONT = mem_values("font.mem", 2)          # 64 codes x 8 rows
ENEMY = mem_values("sprite_enemy.mem", 16)  # {frightened, frame, row, col}


def char_code(ch):
    if "A" <= ch <= "Z":
        return ord(ch) - ord("A") + 1
    if "0" <= ch <= "9":
        return ord(ch) - ord("0") + 27
    return {">": 37, "!": 38, ":": 39, "-": 40, ".": 41, "/": 42, "*": 43,
            "<": 44, " ": 0}[ch]


def text(px, col, row, s, colour):
    """Draw s at text cell (col, row): 16x16 cells, 8x8 glyphs drawn 2x."""
    for i, ch in enumerate(s):
        code = char_code(ch)
        for gy in range(8):
            bits = FONT[code * 8 + gy]
            for gx in range(8):
                if bits & (0x80 >> gx):
                    for dy in range(2):
                        for dx in range(2):
                            px[row * 16 + gy * 2 + dy][(col + i) * 16 + gx * 2 + dx] = colour


def centre(px, row, s, colour):
    text(px, 20 - len(s) // 2, row, s, colour)


def wheel_screen(result=2):
    w, h = 640, 480
    px = [[BLACK] * w for _ in range(h)]
    centre(px, 1, "SUPER SPECIAL", YELLOW)
    centre(px, 3, "LEVEL 1", CYAN)

    cx, cy, r = 200, 248, 136
    for y in range(cy - r - 2, cy + r + 3):
        for x in range(cx - r - 2, cx + r + 3):
            dx, dy = x - cx, y - cy
            d = math.hypot(dx, dy)
            if d > r + 2:
                continue
            if d > r:
                px[y][x] = WHITE                       # rim
                continue
            # angle clockwise from straight up; slice 0 is centred on the pointer
            a = (math.degrees(math.atan2(dx, -dy)) + 36) % 360
            k = int(a // 72)
            edge = min(a % 72, 72 - a % 72) * math.pi / 180 * d
            if edge < 1.5 and d > 6:
                px[y][x] = BLACK                       # slice border
            elif d < 10:
                px[y][x] = WHITE                       # hub
            else:
                px[y][x] = SLICES[(k + result) % 5][1]
    # pointer: a white triangle above the wheel, pointing down at the result
    for y in range(cy - r - 22, cy - r + 6):
        half = (cy - r + 6 - y) * 0.45
        for x in range(int(cx - half), int(cx + half) + 1):
            px[y][x] = WHITE

    # legend beside the wheel: a colour box and the name
    for i, (name, c) in enumerate(SLICES):
        row = 9 + 2 * i
        for y in range(row * 16 + 2, row * 16 + 14):
            for x in range(23 * 16 + 2, 23 * 16 + 14):
                px[y][x] = c
        text(px, 25, row, name, c)

    # the slice under the pointer, named under the wheel
    centre(px, 26, SLICES[result][0], SLICES[result][1])
    centre(px, 28, "CENTER/SPACE  SPIN", WHITE)
    return px


def enemy_pixel(row, col, frightened=0, frame=0):
    return ENEMY[frightened * 512 + frame * 256 + row * 16 + col]


def enemy_looks():
    """5 panels, each a 3x3-tile patch of maze with an enemy on the middle
    tile (wall row above, pellets below and beside it), zoomed 4x."""
    z, tile = 4, 16
    panel = 3 * tile
    gap = 8
    looks = ["NORMAL", "SEE-THROUGH A", "SEE-THROUGH B", "ICE"]
    w = len(looks) * (panel * z + gap) + gap
    h = panel * z + 2 * gap + 40
    img = [[0x111] * w for _ in range(h)]

    def background(x, y):
        tx, ty = x // tile, y // tile
        ix, iy = x % tile, y % tile
        if ty == 0:
            return WALL
        if (tx, ty) != (1, 1) and 7 <= ix <= 8 and 7 <= iy <= 8:
            return PELLET
        if (tx, ty) == (1, 1) and 7 <= ix <= 8 and 7 <= iy <= 8:
            return PELLET                         # a pellet under the enemy
        return BLACK

    def blend(a, b):
        return (((((a >> 8) & 15) + ((b >> 8) & 15)) // 2) << 8 |
                ((((a >> 4) & 15) + ((b >> 4) & 15)) // 2) << 4 |
                (((a & 15) + (b & 15)) // 2))

    for p, look in enumerate(looks):
        ox = gap + p * (panel * z + gap)
        for y in range(panel):
            for x in range(panel):
                c = background(x, y)
                ex, ey = x - tile + 2, y - tile + 2     # enemy a little off-grid
                ex, ey = x - tile, y - tile
                if 0 <= ex < 16 and 0 <= ey < 16:
                    v = enemy_pixel(ey, ex)
                    if v:
                        body = {1: RED_ENEMY, 2: 0xFFF, 3: 0x000}[v]
                        if look == "NORMAL":
                            c = body
                        elif look == "SEE-THROUGH A":     # 50% colour blend
                            c = blend(body, c)
                        elif look == "SEE-THROUGH B":     # every other pixel
                            if (x + y) % 2 == 0:
                                c = body
                        else:                             # ICE
                            c = {1: ICE, 2: ICE_DETAIL, 3: 0x48A}[v]
                for dy in range(z):
                    for dx in range(z):
                        img[gap + y * z + dy][ox + x * z + dx] = c
        # label under each panel (small, 1x font)
        lx = ox + (panel * z - 8 * len(look)) // 2
        for i, ch in enumerate(look):
            code = char_code(ch)
            for gy in range(8):
                bits = FONT[code * 8 + gy]
                for gx in range(8):
                    if bits & (0x80 >> gx):
                        for dy in range(2):
                            for dx in range(1):
                                img[h - 30 + gy * 2 + dy][lx + i * 8 + gx + dx] = WHITE
    return img, w, h


def main():
    os.makedirs(OUT, exist_ok=True)
    save_png(os.path.join(OUT, "wheel_screen.png"), 640, 480, wheel_screen())
    img, w, h = enemy_looks()
    save_png(os.path.join(OUT, "enemy_looks.png"), w, h, img)


if __name__ == "__main__":
    main()
