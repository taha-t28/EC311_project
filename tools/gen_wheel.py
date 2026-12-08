"""ROMs for SUPER SPECIAL's wheel and portal swirl (step 8).

Writes into pacman_EC311.srcs/sources_1/new:

  wheel_angle.mem  one quarter of the round wheel, mirrored by wheel.v for the
                   other three. Address ay * 144 + ax, with ax = |x - CX| and
                   ay = |y - CY| (0..138, R + 2). Each entry (19 bits, 5 hex
                   digits) is {region[1:0], thr[7:0], q[8:0]}:
                     q       angle of the pixel, clockwise from straight up, in
                             1/1024 of a turn (0..256 in this quarter)
                     thr     slice-border test: the pixel is on a border between
                             two slices when its angle is less than thr (in
                             1/1024 of a slice) from the border, which makes the
                             border lines 3 px wide; 0 near the centre (no border)
                     region  0 outside, 1 white rim, 2 slice area, 3 white hub
  swirl.mem        the 16 x 16 portal swirl: {in[0], rad[2:0], ang[4:0]}
                   (9 bits, 3 hex digits) per pixel, row-major:
                     in   inside the swirl's disc
                     rad  distance from the tile centre, whole pixels (0..7)
                     ang  angle round the centre in 1/32 of a turn

  docs/super/swirl_frames.png   preview of the swirl over a few frames, drawn
                                with the same rule as sprite_engine.v

Run:  python tools/gen_wheel.py
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "pacman_EC311.srcs", "sources_1", "new")
DOCS = os.path.join(ROOT, "docs", "super")

R = 136          # wheel radius (px); the rim is R+1..R+2
HUB = 10         # white hub radius
STRIDE = 144     # ROM row length (>= R + 3)
BORDER_PX = 1.5  # half the width of the slice border lines
NO_BORDER = 6    # no border lines this close to the centre

# swirl colours and rule (sprite_engine.v uses the same)
SWIRL_ARM = 0xB5F
SWIRL_BG = 0x304


def wheel_rom():
    out = []
    for ay in range(R + 3):
        for ax in range(STRIDE):
            if ax > R + 2:
                out.append(0)
                continue
            d = math.hypot(ax, ay)
            if d > R + 2:
                region = 0
            elif d > R:
                region = 1
            elif d < HUB:
                region = 3
            else:
                region = 2
            q = int(round(math.atan2(ax, ay) * 1024 / (2 * math.pi)))
            if d <= NO_BORDER:
                thr = 0
            else:
                # border when (angle to the border) * d < BORDER_PX, angle in
                # 1/1024 of a 72-degree slice
                thr = min(255, math.ceil(BORDER_PX * 1024 / (math.radians(72) * d)))
            out.append((region << 17) | (thr << 9) | q)
    return out


def swirl_rom():
    out = []
    for y in range(16):
        for x in range(16):
            dx, dy = x - 7.5, y - 7.5
            d = math.hypot(dx, dy)
            inside = 1 if d <= 7.5 else 0
            rad = min(7, int(d))
            ang = int(math.atan2(dx, -dy) % (2 * math.pi) * 32 / (2 * math.pi)) & 31
            out.append((inside << 8) | (rad << 5) | ang)
    return out


def swirl_pixel(entry, phase):
    """Colour of one swirl pixel at frame `phase` (0..), or None (see-through).
    Two spiral arms that turn as phase goes up."""
    if not (entry >> 8) & 1:
        return None
    rad = (entry >> 5) & 7
    ang = entry & 31
    s = (2 * ang + 4 * rad - 4 * phase) & 31
    return SWIRL_ARM if s < 12 else SWIRL_BG


def write_mem(name, vals, digits):
    path = os.path.join(SRC, name)
    with open(path, "w", newline="\n") as f:
        for v in vals:
            f.write(f"{v:0{digits}x}\n")
    print("wrote", os.path.relpath(path, ROOT), len(vals), "entries")


def save_png(path, w, h, px):
    def rgb(c):
        return ((c >> 8) & 15) * 17, ((c >> 4) & 15) * 17, (c & 15) * 17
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


def swirl_preview(rom):
    """Frames 0, 3, 6, 9, 12, 14 of the 15-frame (0.25 s) swirl, each over a
    power-up tile (wall above), zoomed 8x."""
    frames = [0, 3, 6, 9, 12, 14]
    z, gap = 8, 8
    w = len(frames) * (16 * z + gap) + gap
    h = 16 * z + 2 * gap
    img = [[0x111] * w for _ in range(h)]
    for n, ph in enumerate(frames):
        ox = gap + n * (16 * z + gap)
        for y in range(16):
            for x in range(16):
                c = 0x000
                if 5 <= x <= 10 and 5 <= y <= 10:
                    c = 0xFCA                        # the power-up dot under it
                s = swirl_pixel(rom[y * 16 + x], ph)
                if s is not None:
                    c = s
                for dy in range(z):
                    for dx in range(z):
                        img[gap + y * z + dy][ox + x * z + dx] = c
    save_png(os.path.join(DOCS, "swirl_frames.png"), w, h, img)


def main():
    write_mem("wheel_angle.mem", wheel_rom(), 5)
    s = swirl_rom()
    write_mem("swirl.mem", s, 3)
    os.makedirs(DOCS, exist_ok=True)
    swirl_preview(s)


if __name__ == "__main__":
    main()
