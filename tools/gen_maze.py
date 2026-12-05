"""Generate maze.mem for tile_map.v from an ASCII drawing.

Edit LEFT_HALF below (14 columns per row, 28 rows); the right half is the
mirror image, so the maze is always left/right symmetric.

    #  wall          -> code 1
    .  pellet        -> code 2
    o  power pellet  -> code 3
    (space) empty    -> code 0

Output: maze.mem, 1024 lines, one hex digit per line, address = {row[4:0], col[4:0]}
(row * 32 + col). Rows/cols 28..31 are filled with 0 (empty).

Run:  python tools/gen_maze.py
"""
import os
from collections import deque

LEFT_HALF = [
    "##############",  # 0
    "#.............",  # 1
    "#.####.#####.#",  # 2
    "#o####.#####.#",  # 3
    "#.####.#####.#",  # 4
    "#.............",  # 5
    "#.####.##.####",  # 6
    "#.####.##.####",  # 7
    "#......##.....",  # 8
    "######.#####.#",  # 9
    "######.       ",  # 10  empty lane around the enemy pen
    "######.# #### ",  # 11  pen top wall, door at cols 13-14
    "######.# #    ",  # 12  pen interior
    "      .# #    ",  # 13  pen interior; cols 0-5 open = side tunnel (wraps to the other side)
    "######.# #####",  # 14  pen bottom wall
    "######.       ",  # 15  empty lane
    "######.#.#####",  # 16
    "#.............",  # 17
    "#.####.#####.#",  # 18
    "#o..##.......#",  # 19
    "###.##.##.####",  # 20
    "#......##.....",  # 21
    "#.##########.#",  # 22
    "#.##########.#",  # 23
    "#.............",  # 24
    "#.####.##.####",  # 25
    "#.............",  # 26
    "##############",  # 27
]

CODE = {" ": 0, "#": 1, ".": 2, "o": 3}
N = 28
TUNNEL_ROWS = {13}   # rows whose left and right edges are open: entities wrap side to side


def build():
    assert len(LEFT_HALF) == N, f"need {N} rows, got {len(LEFT_HALF)}"
    rows = []
    for r, half in enumerate(LEFT_HALF):
        assert len(half) == N // 2, f"row {r} has {len(half)} chars, need {N // 2}"
        assert set(half) <= set(CODE), f"row {r} has an unknown character"
        rows.append(half + half[::-1])
    return rows


def check(rows):
    # Border must be solid wall, except both ends of each tunnel row.
    for i in range(N):
        assert rows[0][i] == rows[N - 1][i] == "#", f"top/bottom border open at col {i}"
        if i in TUNNEL_ROWS:
            assert rows[i][0] == rows[i][N - 1] == " ", f"tunnel row {i} must be empty at both ends"
        else:
            assert rows[i][0] == rows[i][N - 1] == "#", f"side border open at row {i}"
    # Every non-wall tile must be reachable from every other (one connected region).
    open_tiles = {(r, c) for r in range(N) for c in range(N) if rows[r][c] != "#"}
    start = next(iter(open_tiles))
    seen, q = {start}, deque([start])
    while q:
        r, c = q.popleft()
        for dr, dc in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            n = (r + dr, (c + dc) % N)   # % N: the tunnel wraps side to side
            if n in open_tiles and n not in seen:
                seen.add(n)
                q.append(n)
    unreachable = open_tiles - seen
    assert not unreachable, f"unreachable tiles: {sorted(unreachable)}"


def main():
    rows = build()
    check(rows)
    lines = []
    for r in range(32):
        for c in range(32):
            ch = rows[r][c] if r < N and c < N else " "
            lines.append(f"{CODE[ch]:x}")
    out = os.path.join(os.path.dirname(__file__), "..",
                       "pacman_EC311.srcs", "sources_1", "new", "maze.mem")
    out = os.path.normpath(out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    pellets = sum(row.count(".") for row in rows)
    power = sum(row.count("o") for row in rows)
    print("\n".join(rows))
    print(f"wrote {out}")
    print(f"pellets={pellets} power={power} total pellets_left at load={pellets + power}")


if __name__ == "__main__":
    main()
