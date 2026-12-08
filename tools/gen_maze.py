"""Generate every maze ROM file for tile_map.v, from corridor drawings.

Each maze is built from corridor segments on its LEFT half (plus the centre
column for odd widths) and mirrored, so every maze is left/right symmetric.
Segments: (row, col0, col1[, char]) horizontal, (col, row0, row1[, char])
vertical; char defaults to a pellet.

    #  wall -> 1    .  pellet -> 2    o  power pellet -> 3    (space) empty -> 0

Output: pacman_EC311.srcs/sources_1/new/mazes.mem, one ROM for tile_map.v
with 16 slots of 2048 tiles. Line address = {slot[3:0], row[4:0], col[5:0]}
(slot*2048 + row*64 + col), one hex digit per line; unused tiles are 0.
    slot 0  standard 28x28, 4 power-ups        (Normal / Hardcore)
    slot 1  standard + 2 on row 26, 6 total    (Easy)
    slot 2  standard, power-ups -> pellets     (Impossible)
    slot 3  XL 39x28, 6 power-ups              (Normal / Hardcore)
    slot 4  XL + 2 on the centre column, 8     (Easy)
    slot 5  XL, power-ups -> pellets           (Impossible)
    slot 6..9  Mrs. Munch mazes A..D (two tunnel rows each)
    slot 10..15 unused (empty)

Also item_paths.mem: the MRS. MUNCH bonus item's routes (see item_paths()).

Checks per maze: closed border (except tunnel rows), one connected region
(tunnels wrap), no dead ends, the player start tile is open.
Previews: docs/mazes/<name>.png and docs/mazes/overview.png, drawn like
maze_renderer.v, with the start tiles ringed (yellow player, red enemies).

Run:  python tools/gen_maze.py
"""
import os
from collections import deque

from PIL import Image, ImageDraw

ROWS = 28
HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.normpath(os.path.join(HERE, "..", "docs", "mazes"))
MEM_DIR = os.path.normpath(os.path.join(HERE, "..", "pacman_EC311.srcs", "sources_1", "new"))
CODE = {" ": 0, "#": 1, ".": 2, "o": 3}


def carve(grid, segs_h, segs_v):
    for r, c0, c1, *ch in segs_h:
        for c in range(c0, c1 + 1):
            grid[r][c] = ch[0] if ch else "."
    for c, r0, r1, *ch in segs_v:
        for r in range(r0, r1 + 1):
            grid[r][c] = ch[0] if ch else "."


def stamp(grid, r0, c0, block):
    for dr, line in enumerate(block):
        for dc, ch in enumerate(line):
            grid[r0 + dr][c0 + dc] = ch


def mirror(half, width):
    """half holds cols 0..ceil(width/2)-1; for odd width the last is the centre."""
    rows = []
    for line in half:
        s = "".join(line)
        rows.append(s + s[: width // 2][::-1])
    return rows


def put(rows, cells, ch):
    rows = [list(r) for r in rows]
    for r, c in cells:
        assert rows[r][c] in ".o", f"power-up spot {(r, c)} is not on a corridor"
        rows[r][c] = ch
    return ["".join(r) for r in rows]


def check(name, rows, tunnels, start):
    h, w = len(rows), len(rows[0])
    assert h == ROWS
    for c in range(w):
        assert rows[0][c] == rows[h - 1][c] == "#", f"{name}: top/bottom border open at col {c}"
    for r in range(h):
        if r in tunnels:
            assert rows[r][0] == rows[r][w - 1] == " ", f"{name}: tunnel row {r} not open at both ends"
        else:
            assert rows[r][0] == rows[r][w - 1] == "#", f"{name}: side border open at row {r}"
    opn = {(r, c) for r in range(h) for c in range(w) if rows[r][c] != "#"}
    assert start in opn, f"{name}: player start {start} is a wall"

    def nbrs(r, c):
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (r + dr, (c + dc) % w)
            if n in opn:
                yield n

    seen, q = {start}, deque([start])
    while q:
        for n in nbrs(*q.popleft()):
            if n not in seen:
                seen.add(n)
                q.append(n)
    assert opn == seen, f"{name}: unreachable tiles {sorted(opn - seen)[:10]}"
    dead = [t for t in opn if len(list(nbrs(*t))) < 2]
    assert not dead, f"{name}: dead ends at {sorted(dead)}"


def render(name, rows, door, start, pen_starts):
    t = 16
    h, w = len(rows), len(rows[0])
    img = Image.new("RGB", (w * t, h * t), (0, 0, 0))
    d = ImageDraw.Draw(img)
    for r in range(h):
        for c in range(w):
            x, y = c * t, r * t
            ch = rows[r][c]
            if ch == "#":
                d.rectangle([x, y, x + t - 1, y + t - 1], fill=(0x22, 0x22, 0xDD))
            elif ch == ".":
                d.rectangle([x + 7, y + 7, x + 8, y + 8], fill=(0xFF, 0xCC, 0xAA))
            elif ch == "o":
                d.ellipse([x + 4, y + 4, x + 11, y + 11], fill=(0xFF, 0xCC, 0xAA))
    for r, c in door:
        d.rectangle([c * t, r * t + 7, c * t + t - 1, r * t + 8], fill=(0xFF, 0x88, 0xCC))
    # player start (yellow ring) and enemy start tiles (red rings), for reference
    r, c = start
    d.ellipse([c * t + 2, r * t + 2, c * t + 13, r * t + 13], outline=(0xFF, 0xAA, 0x00), width=2)
    for r, c in pen_starts:
        d.ellipse([c * t + 2, r * t + 2, c * t + 13, r * t + 13], outline=(0xFF, 0x33, 0x33), width=2)
    img = img.resize((w * t * 2, h * t * 2), Image.NEAREST)
    os.makedirs(OUT_DIR, exist_ok=True)
    img.save(os.path.join(OUT_DIR, f"{name}.png"))


SLOT_BITS, ROW_BITS, COL_BITS = 4, 5, 6


def slot_lines(rows):
    lines = []
    for r in range(1 << ROW_BITS):
        for c in range(1 << COL_BITS):
            ch = rows[r][c] if r < len(rows) and c < len(rows[0]) else " "
            lines.append(f"{CODE[ch]:x}")
    return lines


def no_power(rows):
    return [r.replace("o", ".") for r in rows]


def report(name, rows, tunnels):
    pel = sum(r.count(".") for r in rows)
    pw = sum(r.count("o") for r in rows)
    pspots = [(r, c) for r in range(len(rows)) for c in range(len(rows[0])) if rows[r][c] == "o"]
    print(f"== {name}  {len(rows[0])}x{len(rows)}  pellets={pel} power={pw} tunnels={sorted(tunnels)}")
    print(f"   power-ups at (row, col): {pspots}")
    for i, r in enumerate(rows):
        print(f"   {i:2d} {r}")


# ---------------------------------------------------------------------------
# Standard 28x28 maze (unchanged) + the 2 extra Easy power-ups
# ---------------------------------------------------------------------------
STD_HALF = [
    "##############", "#.............", "#.####.#####.#", "#o####.#####.#", "#.####.#####.#",
    "#.............", "#.####.##.####", "#.####.##.####", "#......##.....", "######.#####.#",
    "######.       ", "######.# #### ", "######.# #    ", "      .# #    ", "######.# #####",
    "######.       ", "######.#.#####", "#.............", "#.####.#####.#", "#o..##.......#",
    "###.##.##.####", "#......##.....", "#.##########.#", "#.##########.#", "#.............",
    "#.####.##.####", "#.............", "##############",
]
STD_DOOR = [(11, 13), (11, 14)]
STD_START = (21, 13)
STD_PEN = [(10, 13), (12, 13), (12, 11), (12, 16)]
EASY_STD_EXTRA = [(26, 6), (26, 21)]

# ---------------------------------------------------------------------------
# Mrs. Munch: 28x28, same pen, start tiles and door as the standard maze, so
# the enemy and player logic is unchanged; two tunnel rows each.
# ---------------------------------------------------------------------------
PEN28 = [            # cols 7..13 of rows 10..15 (left half)
    "       ",
    "# #### ",
    "# #    ",
    "# #    ",
    "# #####",
    "       ",
]


def mrs(h, v, tunnels):
    g = [["#"] * 14 for _ in range(ROWS)]
    carve(g, h, v)
    for r in tunnels:                       # tunnel mouths carry no pellets
        c = 0
        while g[r][c] != "." or c == 0:
            g[r][c] = " "
            c += 1
            if c > 13:
                break
    carve(g, [], [(6, 9, 16)])              # corridor beside the pen
    stamp(g, 10, 7, PEN28)
    return mirror(g, 28)


MRS = {
    # A: tunnels high and low, long outer loops
    "mrs_a": dict(
        tunnels={3, 23},
        h=[(1, 1, 6), (1, 9, 13), (5, 1, 13), (8, 1, 6), (8, 9, 12), (17, 1, 13), (21, 1, 13),
           (24, 1, 6), (24, 9, 13), (26, 1, 13), (3, 0, 0, " "), (23, 0, 0, " ")],
        v=[(1, 1, 8), (6, 1, 26), (9, 1, 5), (12, 5, 9), (9, 8, 9), (1, 17, 26),
           (12, 15, 17), (9, 17, 21), (9, 21, 24), (12, 24, 26)],
        power=[(1, 1), (1, 26), (26, 1), (26, 26)],
    ),
    # B: tunnels just above and below the pen, inner zig-zags
    "mrs_b": dict(
        tunnels={8, 18},
        h=[(1, 1, 9), (4, 1, 13), (8, 0, 9), (18, 0, 13), (21, 1, 6),
           (21, 9, 13), (24, 1, 13), (26, 1, 4), (26, 9, 13)],
        v=[(1, 1, 4), (9, 1, 4), (4, 4, 8), (9, 4, 8), (12, 4, 9), (6, 8, 21), (12, 15, 18),
           (9, 18, 21), (1, 18, 26), (6, 21, 24), (4, 24, 26), (9, 24, 26)],
        power=[(4, 1), (4, 26), (24, 1), (24, 26)],
    ),
    # C: one tunnel at the top, one in the lower third; wide central hall
    "mrs_c": dict(
        tunnels={2, 19},
        h=[(1, 2, 13), (2, 0, 2), (5, 2, 13), (8, 6, 9), (16, 9, 12), (19, 0, 9), (21, 1, 13),
           (26, 1, 13), (24, 6, 9)],
        v=[(2, 1, 5), (6, 1, 26), (10, 1, 5), (9, 5, 8), (12, 5, 9), (9, 16, 19),
           (12, 15, 16), (1, 21, 26), (9, 21, 24), (12, 21, 26)],
        power=[(2, 2), (2, 25), (22, 1), (22, 26)],
    ),
    # D: tunnels in the upper and lower middle, boxy rooms
    "mrs_d": dict(
        tunnels={6, 20},
        h=[(1, 1, 13), (6, 0, 13), (9, 1, 6), (17, 1, 13), (20, 0, 6), (23, 1, 13),
           (26, 1, 13), (3, 1, 4), (3, 9, 13), (21, 9, 13)],
        v=[(1, 1, 9), (4, 1, 6), (9, 1, 6), (12, 6, 9), (1, 17, 20), (6, 17, 26),
           (12, 15, 17), (9, 17, 23), (1, 23, 26), (12, 23, 26)],
        power=[(3, 1), (3, 26), (26, 1), (26, 26)],
    ),
}

# ---------------------------------------------------------------------------
# XL: 39 cols x 28 rows. Left half = cols 0..18, centre col 19, mirrored.
# Pen: walls at cols 15..23, rows 11..14; inside cols 16..22, rows 12..13;
# door at row 11, col 19; lane round it (row 10, row 15, cols 14 / 24).
# ---------------------------------------------------------------------------
PEN39 = [            # cols 13..19 of rows 10..15 (left half + centre)
    "       ",
    "# #### ",
    "# #    ",
    "# #    ",
    "# #####",
    "       ",
]
XL_H = [(1, 1, 19), (5, 1, 19), (8, 1, 6), (8, 10, 16), (17, 1, 19), (21, 1, 6), (21, 10, 19),
        (24, 1, 16), (26, 1, 19), (13, 0, 5, " ")]
XL_V = [(1, 1, 8), (6, 1, 26), (10, 1, 8), (16, 1, 10), (19, 1, 5), (12, 8, 17), (1, 17, 21),
        (10, 17, 24), (16, 17, 21), (19, 21, 26), (1, 24, 26), (16, 24, 26)]
XL_POWER = [(3, 1), (3, 37), (19, 1), (19, 37), (26, 6), (26, 32)]
XL_EASY_EXTRA = [(1, 19), (26, 19)]
XL_DOOR = [(11, 19)]
XL_START = (21, 19)
XL_PEN = [(10, 19), (12, 19), (12, 17), (12, 21), (13, 19)]


def xl():
    g = [["#"] * 20 for _ in range(ROWS)]
    carve(g, XL_H, XL_V)
    stamp(g, 10, 13, PEN39)
    for c in range(12, 14):                 # join corridor col 12 to the pen lanes
        g[10][c] = g[15][c] = " " if c == 13 else "."
    return mirror(g, 39)


# ---------------------------------------------------------------------------
# Bonus item routes (Mrs. Munch mazes), for bonus_item.v: item_paths.mem.
# For every maze and every target tile, the direction (0 up, 1 right, 2 down,
# 3 left) to step from each tile to get there by a shortest path. Paths stay
# inside the maze (no wrap through a tunnel) and never use the pen door.
# Targets: 0..3 corners of the lane round the pen (TL, BL, BR, TR: one lap is
# 0 -> 1 -> 2 -> 3), 4..7 tunnel mouths {row tun_a / tun_b, left / right}.
# Line address = {maze[1:0], target[2:0], row[4:0], col[4:0]}; 32768 lines.
# ---------------------------------------------------------------------------
RING = [(10, 8), (15, 8), (15, 19), (10, 19)]


def item_paths(rows, tunnels, door):
    h, w = len(rows), len(rows[0])
    t_a, t_b = sorted(tunnels)
    targets = RING + [(t_a, 0), (t_a, w - 1), (t_b, 0), (t_b, w - 1)]
    opn = {(r, c) for r in range(h) for c in range(w) if rows[r][c] != "#" and (r, c) not in door}
    pen_inside = {(r, c) for r in range(11, 15) for c in range(9, 19)}
    steps = ((-1, 0, 0), (0, 1, 1), (1, 0, 2), (0, -1, 3))
    fields = []
    for tgt in targets:
        assert tgt in opn, f"item target {tgt} is a wall"
        dist, q = {tgt: 0}, deque([tgt])
        while q:
            r, c = q.popleft()
            for dr, dc, _ in steps:
                n = (r + dr, c + dc)
                if n in opn and n not in dist:
                    dist[n] = dist[(r, c)] + 1
                    q.append(n)
        missing = opn - pen_inside - set(dist)
        assert not missing, f"item target {tgt} unreachable from {sorted(missing)[:5]}"
        field = {}
        for (r, c), d in dist.items():
            for dr, dc, code in steps:
                if dist.get((r + dr, c + dc), 1 << 30) == d - 1:
                    field[(r, c)] = code
                    break
        fields.append(field)
    return fields


def main():
    jobs = []      # (preview name, slot, rows, tunnels, start, door, pen)
    std = mirror([list(r) for r in STD_HALF], 28)
    for n, slot, rows in (("standard", 0, std),
                          ("standard_easy", 1, put(std, EASY_STD_EXTRA, "o")),
                          ("standard_imp", 2, no_power(std))):
        jobs.append((n, slot, rows, {13}, STD_START, STD_DOOR, STD_PEN))
    xlm = put(xl(), XL_POWER, "o")
    for n, slot, rows in (("xl", 3, xlm),
                          ("xl_easy", 4, put(xlm, XL_EASY_EXTRA, "o")),
                          ("xl_imp", 5, no_power(xlm))):
        jobs.append((n, slot, rows, {13}, XL_START, XL_DOOR, XL_PEN))
    for k, (name, m) in enumerate(MRS.items()):
        rows = put(mrs(m["h"], m["v"], m["tunnels"]), m["power"], "o")
        jobs.append((name, 6 + k, rows, m["tunnels"], STD_START, STD_DOOR, STD_PEN))

    slots = [["0"] * (1 << (ROW_BITS + COL_BITS)) for _ in range(1 << SLOT_BITS)]
    for name, slot, rows, tunnels, start, door, pen in jobs:
        check(name, rows, tunnels, start)
        render(name, rows, door, start, pen)
        slots[slot] = slot_lines(rows)
        report(name, rows, tunnels)
        print(f"   slot {slot}")
    out = os.path.join(MEM_DIR, "mazes.mem")
    with open(out, "w", newline="\n") as f:
        f.write("\n".join(x for sl in slots for x in sl) + "\n")
    print(f"wrote {out}")

    paths = ["0"] * (1 << 15)
    for name, slot, rows, tunnels, start, door, pen in jobs:
        if not name.startswith("mrs_"):
            continue
        for t, field in enumerate(item_paths(rows, tunnels, door)):
            for (r, c), code in field.items():
                paths[((slot - 6) << 13) | (t << 10) | (r << 5) | c] = f"{code:x}"
    out = os.path.join(MEM_DIR, "item_paths.mem")
    with open(out, "w", newline="\n") as f:
        f.write("\n".join(paths) + "\n")
    print(f"wrote {out}")
    overview()
    print(f"previews in {OUT_DIR}")


def overview():
    """All previews on one sheet, labelled, at 1x scale."""
    names = ["standard", "standard_easy", "xl", "xl_easy", "mrs_a", "mrs_b", "mrs_c", "mrs_d"]
    imgs = []
    for n in names:
        im = Image.open(os.path.join(OUT_DIR, f"{n}.png"))
        imgs.append(im.resize((im.width // 2, im.height // 2), Image.NEAREST))
    pad, lab = 16, 24
    cols = [[imgs[0], imgs[1]], [imgs[2], imgs[3]], [imgs[4], imgs[5]], [imgs[6], imgs[7]]]
    row_h = [max(i.height for i in r) + lab + pad for r in cols]
    w = max(sum(i.width for i in r) + pad * (len(r) + 1) for r in cols)
    sheet = Image.new("RGB", (w, sum(row_h) + pad), (24, 24, 24))
    d = ImageDraw.Draw(sheet)
    y, k = pad, 0
    for r, rh in zip(cols, row_h):
        x = pad
        for im in r:
            d.text((x, y), names[k], fill=(255, 255, 255))
            sheet.paste(im, (x, y + lab))
            x += im.width + pad
            k += 1
        y += rh
    sheet.save(os.path.join(OUT_DIR, "overview.png"))


if __name__ == "__main__":
    main()
