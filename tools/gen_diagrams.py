"""Block diagrams for the demo video (1920 x 1080 PNGs).

Usage:  python tools/gen_diagrams.py
Writes docs/diagrams/NN_name.png, rendered with headless Microsoft Edge.
Pass diagram names (e.g. 01_system) to redraw only those. Colours follow the team roles:
Role 1 blue, Role 2 purple, Role 3 green, Role 4 red, Role 5 yellow,
grey = board pins and devices.
"""
import os
import subprocess
import sys
import tempfile
from html import escape

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, ".."))
OUT = os.path.join(ROOT, "docs", "diagrams")
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

W, H = 1920, 1080
BG, PANEL = "#0d1220", "#141b2d"
TXT, DIM, LINE = "#eef1f7", "#9ba6bc", "#c9d1e1"
ROLE = {
    1: ("#4da3ff", "Role 1  VGA + maze"),
    2: ("#b984ff", "Role 2  sprites + screen"),
    3: ("#4cd07d", "Role 3  player + input"),
    4: ("#ff6b6b", "Role 4  enemies"),
    5: ("#ffc94d", "Role 5  game engine"),
    0: ("#8a94a6", "board pins / devices"),
}
SANS = "Segoe UI, Arial, sans-serif"
MONO = "Consolas, monospace"


def file_uri(rel):
    return "file:///" + os.path.join(ROOT, rel).replace("\\", "/")


class D:
    def __init__(self, title, subtitle, roles):
        self.title, self.subtitle, self.roles = title, subtitle, roles
        self.el = []
        self.markers = set()

    # ---- primitives ----
    def text(self, x, y, s, size=18, color=TXT, anchor="start", weight="normal",
             font=SANS, bg=False, italic=False):
        if bg:
            w = len(s) * size * (0.56 if font == SANS else 0.58) + 12
            x0 = x - (w / 2 if anchor == "middle" else w - 6 if anchor == "end" else 6)
            self.el.append(f'<rect x="{x0:.0f}" y="{y - size * 0.95:.0f}" width="{w:.0f}" '
                           f'height="{size * 1.35:.0f}" rx="4" fill="{BG}" opacity="0.92"/>')
        st = ' font-style="italic"' if italic else ""
        self.el.append(f'<text x="{x}" y="{y}" font-family="{font}" font-size="{size}" '
                       f'fill="{color}" text-anchor="{anchor}" font-weight="{weight}"{st}>'
                       f'{escape(s)}</text>')

    def box(self, x, y, w, h, role, title, lines=(), mono=True, tsize=24, lsize=17,
            dashed=False, fill_op=0.16, title_color=None):
        c = ROLE[role][0]
        da = ' stroke-dasharray="8 6"' if dashed else ""
        self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="10" fill="{c}" '
                       f'fill-opacity="{fill_op}" stroke="{c}" stroke-width="2.5"{da}/>')
        lines = list(lines)
        total = tsize * 1.15 + len(lines) * lsize * 1.35
        ty = y + (h - total) / 2 + tsize * 0.95
        if title:
            self.text(x + w / 2, ty, title, tsize, title_color or TXT, "middle", "bold",
                      MONO if mono else SANS)
        for i, s in enumerate(lines):
            self.text(x + w / 2, ty + tsize * 0.35 + (i + 1) * lsize * 1.35, s, lsize, DIM, "middle")

    def group(self, x, y, w, h, label=None):
        self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="14" fill="none" '
                       f'stroke="{DIM}" stroke-width="1.5" stroke-dasharray="6 6"/>')
        if label:
            self.text(x + 14, y + h + 24, label, 16, DIM, italic=True)

    def _marker(self, color):
        mid = "m" + color.strip("#")
        self.markers.add((mid, color))
        return mid

    def arrow(self, pts, color=LINE, width=2.5, dashed=False, start=False, end=True, hops=()):
        """Polyline; hops = [(x, y)] points on a horizontal segment to jump over."""
        mid = self._marker(color)
        d = f"M {pts[0][0]} {pts[0][1]}"
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            on = [hx for hx, hy in hops if y0 == y1 == hy and min(x0, x1) < hx < max(x0, x1)]
            for hx in sorted(on, reverse=(x1 < x0)):
                s = 1 if x1 > x0 else -1
                d += f" L {hx - 9 * s} {y0} a 9 9 0 0 {1 if s > 0 else 0} {18 * s} 0"
            d += f" L {x1} {y1}"
        da = ' stroke-dasharray="10 7"' if dashed else ""
        ms = f' marker-start="url(#{mid}s)"' if start else ""
        me = f' marker-end="url(#{mid})"' if end else ""
        self.el.append(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}" '
                       f'stroke-linejoin="round"{da}{ms}{me}/>')

    def pill(self, x, y, s, color, size=18):
        w = len(s) * size * 0.6 + 26
        self.el.append(f'<rect x="{x - w / 2:.0f}" y="{y - 17}" width="{w:.0f}" height="34" rx="17" '
                       f'fill="{BG}" stroke="{color}" stroke-width="2"/>')
        self.text(x, y + 6, s, size, color, "middle", "bold", MONO)

    def image(self, x, y, w, h, rel, border=None):
        self.el.append(f'<image x="{x}" y="{y}" width="{w}" height="{h}" href="{file_uri(rel)}" '
                       f'preserveAspectRatio="xMidYMid meet"/>')
        if border:
            self.el.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="none" '
                           f'stroke="{border}" stroke-width="2"/>')

    def raw(self, s):
        self.el.append(s)

    # ---- page ----
    def svg(self):
        defs = []
        for mid, c in sorted(self.markers):
            defs.append(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
                        f'markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 z" '
                        f'fill="{c}"/></marker>')
            defs.append(f'<marker id="{mid}s" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
                        f'markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 z" '
                        f'fill="{c}"/></marker>')
        head = [f'<rect width="{W}" height="{H}" fill="{BG}"/>',
                f'<text x="60" y="78" font-family="{SANS}" font-size="44" font-weight="600" '
                f'fill="{TXT}">{escape(self.title)}</text>',
                f'<text x="62" y="116" font-family="{SANS}" font-size="22" fill="{DIM}">'
                f'{escape(self.subtitle)}</text>',
                f'<line x1="60" y1="138" x2="{W - 60}" y2="138" stroke="#2a3450" stroke-width="2"/>']
        # legend
        lx = 60
        for r in self.roles:
            c, name = ROLE[r]
            head.append(f'<rect x="{lx}" y="1032" width="18" height="18" rx="4" fill="{c}"/>')
            head.append(f'<text x="{lx + 28}" y="1047" font-family="{SANS}" font-size="18" '
                        f'fill="{DIM}">{escape(name)}</text>')
            lx += 28 + len(name) * 10 + 46
        head.append(f'<text x="{W - 60}" y="1047" font-family="{SANS}" font-size="18" fill="#5d6884" '
                    f'text-anchor="end">Maze Muncher  ·  EC 311</text>')
        return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" '
                f'viewBox="0 0 {W} {H}"><defs>{"".join(defs)}</defs>{"".join(head)}'
                f'{"".join(self.el)}</svg>')


# =============================================================================
def d_system():
    d = D("System block diagram", "top.v wires every block together  ·  one 100 MHz clock  ·  colour = team role",
          [1, 2, 3, 4, 5, 0])
    C1, C2, C3, C4, C5 = (ROLE[i][0] for i in range(1, 6))
    # inputs
    d.box(40, 180, 220, 80, 0, "5 push buttons", ["BTNC U D L R"], mono=False, tsize=22)
    d.box(40, 300, 220, 80, 0, "USB keyboard", ["PS/2 from USB host chip"], mono=False, tsize=22)
    d.box(40, 820, 220, 80, 0, "100 MHz clock", ["CLK100MHZ"], mono=False, tsize=22)
    d.box(320, 180, 240, 80, 3, "debounce", ["sync + ~10.5 ms filter"])
    d.box(320, 300, 240, 80, 3, "ps2_rx > kbd_keys", ["bytes > held keys"], tsize=21)
    d.arrow([(260, 220), (320, 220)])
    d.arrow([(260, 340), (320, 340)])
    d.arrow([(560, 220), (600, 220), (600, 470)], end=False)
    d.arrow([(560, 340), (600, 340)], end=False)
    d.arrow([(600, 255), (660, 255)])
    d.arrow([(600, 470), (660, 470)], hops=[(622, 470)])
    d.pill(600, 400, "OR", C3, 16)
    # game engine and movers
    d.box(660, 170, 320, 200, 5, "game_fsm",
          ["8-state FSM", "menus · modes · rules", "collisions · score", "lives · levels · timers"])
    d.group(645, 432, 330, 315, "movers: each steps once per frame_tick")
    d.box(660, 445, 300, 80, 3, "player_ctrl", ["6-state FSM · buffered turns"])
    d.box(660, 550, 300, 80, 4, "enemy_ai + lfsr", ["one FSM moves all 5"])
    d.box(660, 655, 300, 75, 4, "bonus_item", ["Mrs. Munch item"])
    d.arrow([(810, 372), (810, 430)], start=True)
    d.text(826, 395, "up: positions, eat", 15, DIM)
    d.text(826, 418, "down: freeze, respawn, mode", 15, DIM)
    # tile map
    d.box(1080, 440, 260, 280, 1, "tile_map",
          ["2048 x 2-bit LUT RAM", "3 async read ports", "1 write port", "pellets_left counter"])
    d.arrow([(960, 485), (1080, 485)], start=True)
    d.text(1020, 474, "read p · write", 14, DIM, "middle")
    d.arrow([(960, 590), (1080, 590)], start=True)
    d.text(1020, 579, "read e · write", 14, DIM, "middle")
    d.arrow([(980, 250), (1210, 250), (1210, 440)], start=True)
    d.text(1224, 330, "load_level, maze_sel  (down)", 15, DIM)
    d.text(1224, 354, "pellets_left  (up)", 15, DIM)
    # 7-seg / audio
    d.arrow([(820, 170), (820, 125), (1380, 125), (1380, 305), (1420, 305)])
    d.arrow([(1380, 205), (1420, 205)])
    d.text(1100, 115, "score · lives · level · sound", 15, DIM, "middle")
    d.box(1420, 170, 240, 70, 5, "seven_seg", ["+ bin2bcd · digit scan"], tsize=22, lsize=15)
    d.box(1420, 270, 240, 70, 5, "audio_pwm", ["7 sound effects"], tsize=22, lsize=15)
    d.box(1720, 170, 170, 70, 0, "7-segment", ["8 digits"], mono=False, tsize=21, lsize=15)
    d.box(1720, 270, 170, 70, 0, "Audio jack", ["mono, PWM"], mono=False, tsize=21, lsize=15)
    d.arrow([(1660, 205), (1720, 205)])
    d.arrow([(1660, 305), (1720, 305)])
    # video
    d.box(320, 820, 240, 80, 1, "vga_sync", ["640x480 @ 60 Hz"])
    d.arrow([(260, 860), (320, 860)])
    d.arrow([(440, 820), (440, 790), (622, 790), (622, 340), (660, 340)], color=C1, dashed=True)
    for yy in (505, 595, 700):
        d.arrow([(622, yy), (660, yy)], color=C1, dashed=True)
    d.text(530, 780, "frame_tick · 60 Hz", 16, C1, "middle", bg=True)
    d.box(1080, 800, 260, 80, 1, "maze_renderer", ["tile > wall / pellet colour"], tsize=22, lsize=15)
    d.arrow([(1210, 720), (1210, 800)])
    d.text(1224, 742, "read r", 14, DIM)
    d.arrow([(560, 850), (1080, 850)])
    d.text(820, 840, "px, py  (pixel position)", 15, DIM, "middle")
    d.arrow([(960, 700), (1012, 700), (1012, 765), (1390, 765), (1390, 495), (1420, 495)],
            hops=[(1210, 765)])
    d.text(1300, 756, "positions", 14, DIM, "middle")
    d.box(1420, 450, 240, 90, 2, "sprite_engine", ["player · enemies · item", "+ powerup_flash"],
          tsize=22, lsize=15)
    d.box(1420, 590, 240, 80, 2, "wheel", ["Super Special spinner"], tsize=22, lsize=15)
    d.box(1420, 800, 240, 110, 2, "pixel_mixer", ["priority mux", "text · HUD · menus"], tsize=22, lsize=15)
    d.arrow([(1340, 840), (1420, 840)])
    d.arrow([(1660, 495), (1695, 495), (1695, 830), (1660, 830)])
    d.arrow([(1540, 670), (1540, 800)])
    d.box(1720, 820, 170, 90, 0, "VGA monitor", ["12-bit colour"], mono=False, tsize=21, lsize=15)
    d.arrow([(1660, 880), (1720, 880)])
    d.text(1410, 945, "game_fsm also sends state, score, lives to pixel_mixer; vga_sync's px, py "
           "reach every video block", 15, DIM, "end", italic=True)
    return d


def d_vga_tiles():
    d = D("Role 1: VGA timing and the maze memory", "vga_sync.v  ·  tile_map.v  ·  maze_renderer.v",
          [1, 3, 4, 5, 0])
    C1 = ROLE[1][0]
    d.text(60, 190, "vga_sync: two counters make every frame", 24, TXT, weight="600")
    xs = [60, 270, 480, 690]
    lab = [(0, "100 MHz clk", ""), (1, "pix_en", "every 4th clk = 25 MHz"),
           (1, "h count", "0 .. 799"), (1, "v count", "0 .. 524")]
    for x, (r, t, s) in zip(xs, lab):
        d.box(x, 215, 180, 80, r, t, [s] if s else [], tsize=21, lsize=15)
    for x in xs[1:]:
        d.arrow([(x - 30, 255), (x, 255)])
    # frame picture
    x0, y0, k = 110, 350, 0.92
    vw, vh, tw, th = 640 * k, 480 * k, 800 * k, 525 * k
    d.raw(f'<rect x="{x0}" y="{y0}" width="{tw}" height="{th}" fill="#1c2438" stroke="{DIM}" '
          f'stroke-width="1.5"/>')
    d.image(x0, y0, vw, vh, "docs/screens/frame_playing.png")
    d.raw(f'<rect x="{x0}" y="{y0}" width="{vw}" height="{vh}" fill="none" stroke="{C1}" stroke-width="3"/>')
    hs = x0 + (640 + 16) * k
    d.raw(f'<rect x="{hs}" y="{y0}" width="{96 * k}" height="{th}" fill="{C1}" fill-opacity="0.35"/>')
    vs = y0 + (480 + 10) * k
    d.raw(f'<rect x="{x0}" y="{vs}" width="{tw}" height="{2 * k + 2}" fill="{C1}" fill-opacity="0.8"/>')
    d.text(x0 + vw / 2, y0 + vh / 2 + 150, "visible 640 x 480", 26, TXT, "middle", "bold", bg=True)
    d.text(hs + 48 * k, y0 + 150, "hsync", 18, TXT, "middle", bg=True)
    d.text(x0 + vw + 80 * k, y0 + vh / 2 + 40, "h blank", 16, DIM, "middle")
    d.text(x0 + vw + 80 * k, y0 + vh / 2 + 62, "160 px", 16, DIM, "middle")
    d.text(x0 + vw * 0.62, y0 + vh + (th - vh) / 2 + 6, "v blank 45 lines", 16, DIM, "middle", bg=True)
    d.raw(f'<circle cx="{x0}" cy="{y0 + vh}" r="9" fill="#ffc94d"/>')
    d.arrow([(x0, y0 + vh + 9), (x0, y0 + th + 22)], color="#ffc94d", width=2)
    d.text(x0 - 10, y0 + th + 50, "frame_tick: px = 0, py = 480", 18, "#ffc94d", weight="bold")
    d.text(x0 - 10, y0 + th + 74, "game logic moves while nothing is drawn", 16, DIM)
    d.text(x0 + 420, y0 + th + 62, "800 x 525 slots x 60 frames/s = 25.2 M pixels/s", 19, TXT)
    # tile map
    d.text(980, 190, "tile_map: one maze, four users", 24, TXT, weight="600")
    d.box(1200, 215, 400, 75, 1, "mazes.mem  (block ROM)", ["16 slots x 2048 tiles · 10 mazes used"],
          tsize=20, lsize=15)
    d.arrow([(1400, 290), (1400, 345)])
    d.text(1412, 324, "load_level: 1 tile / clk, ~20 us", 15, DIM)
    d.box(1200, 345, 400, 300, 1, "", [])
    d.text(1400, 392, "tile_map", 28, TXT, "middle", "bold", MONO)
    d.text(1400, 424, "2048 x 2-bit LUT RAM", 18, DIM, "middle")
    d.text(1400, 458, "addr = {row[4:0], col[5:0]}", 19, TXT, "middle", font=MONO)
    codes = [("0", "empty", "#1c2438"), ("1", "wall", C1), ("2", "pellet", "#f2d6a2"),
             ("3", "power", "#ffffff")]
    for i, (n, nm, col) in enumerate(codes):
        cx = 1235 + i * 92
        d.raw(f'<rect x="{cx}" y="492" width="28" height="28" rx="4" fill="{col}" stroke="{DIM}"/>')
        d.text(cx + 14, 545, n, 17, TXT, "middle", "bold", MONO)
        d.text(cx + 14, 566, nm, 14, DIM, "middle")
    d.text(1400, 612, "reads: same clock (async)", 16, DIM, "middle")
    d.text(1400, 633, "write: registered, forwarded to reads", 16, DIM, "middle")
    d.box(1700, 360, 180, 70, 1, "maze_renderer", [], tsize=19)
    d.box(1700, 460, 180, 70, 3, "player_ctrl", [], tsize=19)
    d.box(1700, 560, 180, 70, 4, "enemy_ai", [], tsize=19)
    d.arrow([(1600, 395), (1700, 395)])
    d.arrow([(1600, 495), (1700, 495)], start=True)
    d.arrow([(1600, 595), (1700, 595)], start=True)
    d.text(1650, 384, "read r", 14, DIM, "middle")
    d.text(1650, 484, "read p · eat", 14, DIM, "middle")
    d.text(1650, 584, "read e · eat", 14, DIM, "middle")
    d.box(980, 360, 170, 80, 5, "game_fsm", ["picks maze_sel"], tsize=20, lsize=14)
    d.arrow([(1150, 400), (1200, 400)])
    d.box(1200, 700, 400, 70, 1, "pellets_left", ["tiles with code 2 or 3"], tsize=21, lsize=15)
    d.arrow([(1400, 645), (1400, 700)])
    d.arrow([(1200, 735), (1065, 735), (1065, 440)])
    d.text(1075, 760, "0 = level clear", 15, DIM)
    d.text(980, 840, "Three read ports, so the screen, the player and the enemies never wait", 18, TXT)
    d.text(980, 870, "for each other. During a load pellets_left reads 1023, so a level can't", 18, TXT)
    d.text(980, 900, "clear by mistake.", 18, TXT)
    return d


def d_pipeline():
    d = D("Role 2: the 3-clock pixel pipeline", "maze_renderer.v  ·  sprite_engine.v  ·  wheel.v  ·  "
          "pixel_mixer.v  ·  top.v", [1, 2, 0])
    C1, C2 = ROLE[1][0], ROLE[2][0]
    heads = [(190, "from vga_sync"), (665, "clock 1"), (1065, "clock 2"), (1465, "clock 3"),
             (1790, "to the monitor")]
    for x, s in heads:
        d.text(x, 185, s, 22, TXT, "middle", "600")
    for x in (450, 860, 1260, 1680):
        d.raw(f'<line x1="{x}" y1="205" x2="{x}" y2="690" stroke="#3a4566" stroke-width="2" '
              f'stroke-dasharray="6 8"/>')
        d.text(x, 712, "register", 15, "#5d6884", "middle")
    d.box(60, 360, 260, 120, 1, "vga_sync", ["px, py, video_on", "one new pixel every clk"],
          tsize=24, lsize=15)
    rows = [(225, 1, "maze_renderer", "pixel > tile, read tile_map", 1, "maze colour",
             "wall / pellet / door"),
            (375, 2, "sprite hit test", "inside any of 7 sprites?", 2, "sprite ROM",
             "bitmap pixel > colour"),
            (525, 2, "wheel angle ROM", "address one clk early", 2, "wheel slice", "slice > colour")]
    for y, r1, t1, s1, r2, t2, s2 in rows:
        d.box(500, y, 320, 100, r1, t1, [s1], tsize=22, lsize=15)
        d.box(900, y, 320, 100, r2, t2, [s2], tsize=22, lsize=15)
        d.arrow([(820, y + 50), (900, y + 50)])
        d.arrow([(1220, y + 50), (1300, y + 50)])
    d.arrow([(320, 420), (400, 420), (400, 275), (500, 275)])
    d.arrow([(400, 420), (500, 420), (500, 425)], end=False)
    d.arrow([(400, 420), (400, 575), (500, 575)])
    d.box(1300, 225, 340, 400, 2, "", [])
    d.text(1470, 270, "pixel_mixer", 26, TXT, "middle", "bold", MONO)
    d.text(1470, 298, "first layer that is on wins", 16, DIM, "middle")
    layers = ["1  menu / banner text", "2  sprites", "3  maze", "4  HUD text", "5  black"]
    for i, s in enumerate(layers):
        yy = 330 + i * 52
        d.raw(f'<rect x="1330" y="{yy}" width="280" height="42" rx="6" fill="{C2}" '
              f'fill-opacity="{0.38 - i * 0.06:.2f}"/>')
        d.text(1345, yy + 28, s, 19, TXT)
    d.text(1470, 610, "text: screens.mem + font.mem", 15, DIM, "middle")
    d.box(1720, 375, 150, 100, 0, "VGA RGB", ["4 + 4 + 4 bits"], mono=False, tsize=21, lsize=15)
    d.arrow([(1640, 425), (1720, 425)])
    d.text(1470, 660, "Max Munch: sprite pixel mixed 50/50 with the maze", 15, DIM, "middle")
    # sync delay
    d.box(60, 730, 260, 90, 1, "hsync, vsync", ["from vga_sync"], tsize=22, lsize=15)
    for x in (585, 985, 1385):
        d.box(x, 745, 150, 60, 2, "FF", [], tsize=22)
    d.box(1720, 730, 150, 90, 0, "VGA_HS/VS", [], mono=False, tsize=20)
    d.arrow([(320, 775), (585, 775)])
    d.arrow([(735, 775), (985, 775)])
    d.arrow([(1135, 775), (1385, 775)])
    d.arrow([(1535, 775), (1720, 775)])
    d.text(960, 880, "top.v delays the sync pulses by the same 3 clocks, so the colour and the "
           "sync still line up", 19, TXT, "middle")
    d.text(960, 915, "Each stage is one 10 ns clock: short paths are what let the design meet "
           "100 MHz", 17, DIM, "middle")
    return d


def d_player():
    d = D("Role 3: inputs and the player", "debounce.v  ·  ps2_rx.v  ·  kbd_keys.v  ·  player_ctrl.v",
          [3, 5, 0])
    C3 = ROLE[3][0]
    d.box(60, 175, 200, 80, 0, "Buttons", ["5 on the board"], mono=False, tsize=22, lsize=15)
    d.box(330, 175, 220, 80, 3, "2 flip-flops", ["synchronise"], tsize=21, lsize=15)
    d.box(610, 175, 240, 80, 3, "steady 2^20 clks?", ["~10.5 ms: then accept"], tsize=20, lsize=15)
    d.arrow([(260, 215), (330, 215)])
    d.arrow([(550, 215), (610, 215)])
    d.text(455, 165, "debounce", 17, C3, "middle", "bold", MONO)
    d.box(60, 320, 200, 80, 0, "USB keyboard", ["PS/2 via USB host"], mono=False, tsize=22, lsize=15)
    d.box(330, 320, 220, 80, 3, "ps2_rx", ["11-bit frame, parity"], tsize=22, lsize=15)
    d.box(610, 320, 240, 80, 3, "kbd_keys", ["make / F0 break / E0"], tsize=22, lsize=15)
    d.arrow([(260, 360), (330, 360)])
    d.arrow([(550, 360), (610, 360)])
    d.raw(f'<circle cx="950" cy="285" r="34" fill="{C3}" fill-opacity="0.18" stroke="{C3}" stroke-width="2.5"/>')
    d.text(950, 293, "OR", 22, TXT, "middle", "bold", MONO)
    d.arrow([(850, 215), (950, 215), (950, 251)])
    d.arrow([(850, 345), (950, 345), (950, 319)])
    d.arrow([(984, 285), (1020, 285), (1020, 215), (1070, 215)])
    d.arrow([(1020, 285), (1020, 345), (1070, 345)])
    d.arrow([(850, 380), (1070, 380)])
    d.text(925, 405, "Esc = pause", 14, DIM, "middle")
    d.box(1070, 175, 240, 80, 3, "player_ctrl", ["steering"], tsize=22, lsize=15)
    d.box(1070, 315, 240, 80, 5, "game_fsm", ["menus · start · pause"], tsize=22, lsize=15)
    d.text(1380, 205, "wire btn_up = b_up | k_up;", 20, TXT, font=MONO)
    d.text(1380, 237, "a key and its button do the same thing", 16, DIM)
    d.text(1380, 330, "W A S D, the arrows, Space, Esc", 18, TXT)
    d.text(1380, 358, "held while pressed, released on F0", 16, DIM)
    # player FSM
    d.text(60, 490, "player_ctrl: one frame of movement (6 states)", 24, TXT, weight="600")
    st = [("S_IDLE", "wait for frame_tick"), ("S_EAT", "pellet here? write 0,", "eat_pellet (Mealy)"),
          ("S_WANT", "apply buffered turn", "if lined up + open"), ("S_CUR", "wall ahead? stop"),
          ("S_MOVE", "step 1 pixel"), ("S_MAG", "Magnetic Ice:", "sweep 5 x 5 tiles")]
    xs = [60, 360, 660, 960, 1260, 1580]
    for x, s in zip(xs, st):
        d.box(x, 600, 250, 110, 3 if s[0] != "S_MAG" else 3, s[0], list(s[1:]), tsize=22, lsize=15)
    for a, b in zip(xs[:4], xs[1:5]):
        d.arrow([(a + 250, 655), (b, 655)])
    d.text(335, 645, "tick", 14, DIM, "middle")
    d.arrow([(1510, 655), (1580, 655)])
    d.text(1545, 645, "ice", 14, DIM, "middle")
    d.box(660, 520, 250, 50, 3, "want register", [], tsize=17)
    d.arrow([(785, 570), (785, 600)])
    d.text(925, 550, "last direction pressed", 15, DIM)
    d.arrow([(1385, 710), (1385, 770), (485, 770), (485, 710)], hops=[(1330, 770)])
    d.text(935, 762, "another pixel this frame (2 px per frame)", 16, DIM, "middle", bg=True)
    d.arrow([(1330, 710), (1330, 840), (185, 840), (185, 710)])
    d.arrow([(1705, 710), (1705, 840), (1330, 840)], end=False)
    d.text(760, 832, "frame done: wait for the next frame_tick", 16, DIM, "middle", bg=True)
    d.text(60, 910, "eat_pellet and eat_power are Mealy outputs: they need state S_EAT and a pellet "
           "in the tile being read.", 18, TXT)
    d.text(60, 940, "Reversing works between tiles (same line); every other turn waits until "
           "Munch is lined up on a tile.", 18, DIM)
    return d


def d_enemy():
    d = D("Role 4: one brain for all five enemies", "enemy_ai.v  ·  lfsr.v", [4])
    C4 = ROLE[4][0]
    B = (200, 70)
    pos = {"S_IDLE": (60, 200), "S_START": (330, 200), "S_ALIGN": (600, 200), "S_AIM": (870, 200),
           "S_ADDR": (870, 330), "S_DIST": (870, 450), "S_CHECK": (870, 570),
           "S_DECIDE": (600, 570), "S_MOVE": (330, 570), "S_NEXT": (60, 570)}
    for n, (x, y) in pos.items():
        d.box(x, y, B[0], B[1], 4, n, [], tsize=22)
    d.arrow([(260, 235), (330, 235)])
    d.text(295, 225, "tick", 14, DIM, "middle")
    d.arrow([(530, 235), (600, 235)])
    d.arrow([(800, 235), (870, 235)])
    d.text(835, 225, "on tile", 13, DIM, "middle")
    d.arrow([(970, 270), (970, 330)])
    d.arrow([(970, 400), (970, 450)])
    d.arrow([(970, 520), (970, 570)])
    d.arrow([(1070, 605), (1110, 605), (1110, 365), (1070, 365)])
    d.text(1120, 480, "x4", 18, C4, weight="bold")
    d.text(1120, 502, "neighbours", 14, DIM)
    d.arrow([(870, 605), (800, 605)])
    d.arrow([(600, 605), (530, 605)])
    d.arrow([(330, 605), (260, 605)])
    d.text(295, 595, "done", 13, DIM, "middle")
    d.arrow([(480, 570), (480, 430), (690, 430), (690, 270)])
    d.text(585, 422, "more pixels", 14, DIM, "middle", bg=True)
    d.arrow([(640, 270), (640, 360), (430, 360), (430, 570)])
    d.text(535, 352, "between tiles", 14, DIM, "middle", bg=True)
    d.arrow([(160, 570), (160, 330), (400, 330), (400, 270)])
    d.text(280, 320, "next enemy", 14, DIM, "middle", bg=True)
    d.arrow([(100, 570), (100, 270)])
    d.text(90, 430, "last", 14, DIM, "end")
    notes = [("S_AIM", "choose the target tile"), ("S_ADDR/DIST/CHECK", "judge one neighbour per pass"),
             ("S_DECIDE", "take the best, or turn back at a dead end"), ("S_MOVE", "1 pixel")]
    for i, (a, b) in enumerate(notes):
        d.text(60, 730 + i * 32, a, 18, C4, font=MONO, weight="bold")
        d.text(300, 730 + i * 32, b, 18, TXT)
    d.text(60, 870, "Max Munch adds S_EATA / S_EATW (eat the pellet under the enemy).", 16, DIM)
    d.text(60, 900, "One FSM, one tile read port: a few hundred clocks out of 1.67 M per frame.", 18, TXT)
    # targets
    d.raw(f'<rect x="1250" y="175" width="630" height="455" rx="12" fill="{PANEL}"/>')
    d.text(1280, 215, "S_AIM: a personality is just a target tile", 22, TXT, weight="600")
    tg = [("#ff4a4a", "0 chaser", "your tile"), ("#d08bff", "1 ambusher", "4 tiles ahead of you"),
          ("#4cd07d", "2 wanderer", "random tile, new every 128 frames"),
          ("#4ee0ff", "3 shy", "you if > 8 tiles away, else its corner"),
          ("#c9d1e1", "4 XL extra", "copies one of the four (e4_kind)")]
    for i, (c, a, b) in enumerate(tg):
        yy = 260 + i * 50
        d.raw(f'<circle cx="1295" cy="{yy - 6}" r="11" fill="{c}"/>')
        d.text(1320, yy, a, 19, TXT, font=MONO, weight="bold")
        d.text(1480, yy, b, 18, DIM)
    d.text(1280, 530, "Overrides:  in the pen > exit tile  ·  scatter > own corner", 17, TXT)
    d.text(1280, 560, "frightened > random  ·  Mrs. Munch first scatter > random", 17, TXT)
    d.text(1280, 600, "Super Special Portal: chaser and ambusher may aim at the portal", 16, DIM)
    d.raw(f'<rect x="1250" y="660" width="630" height="150" rx="12" fill="{PANEL}"/>')
    d.text(1280, 698, "S_CHECK: the movement rule (same for all)", 22, TXT, weight="600")
    d.text(1280, 734, "closest open tile by |dcol| + |drow|, never straight back", 18, TXT)
    d.text(1280, 764, "tie: keep going straight", 18, TXT)
    d.text(1280, 794, "1 decision in 8 is random, so no one circles a block forever", 18, TXT)
    d.box(1250, 840, 630, 75, 4, "lfsr: 16-bit, taps 16 14 13 11", ["65,535 states before it repeats"],
          tsize=20, lsize=15)
    return d


def d_fsm():
    d = D("Role 5: the game state machine", "game_fsm.v  ·  8 states  ·  outputs depend only on the "
          "state (Moore)", [5])
    C5 = ROLE[5][0]
    S = {"START": (80, 200, "START", "mode menu"), "DIFF": (80, 470, "DIFFICULTY", "Standard, XL only"),
         "READY": (520, 470, "READY", "2 s · Super: wheel"), "PLAY": (960, 470, "PLAYING", "everyone moves"),
         "PAUSE": (960, 200, "PAUSED", "resume / quit"), "CLEAR": (1440, 240, "LEVEL CLEAR", "2.5 s"),
         "OVER": (1440, 470, "GAME OVER", "TIMED: YOU WIN"), "DYING": (1440, 700, "DYING", "1.5 s")}
    for k, (x, y, t, s) in S.items():
        d.box(x, y, 260 if k in ("CLEAR", "OVER", "DYING") else 240, 90, 5, t, [s], tsize=24, lsize=15)
    d.arrow([(160, 290), (160, 470)])
    d.text(150, 375, "center", 15, DIM, "end")
    d.text(150, 396, "(STD, XL)", 15, DIM, "end")
    d.arrow([(250, 470), (250, 290)])
    d.text(262, 385, "left", 15, DIM)
    d.arrow([(320, 265), (640, 265), (640, 470)])
    d.text(480, 256, "center (TIMED, MRS, SUPER)", 15, DIM, "middle", bg=True)
    d.arrow([(320, 515), (520, 515)])
    d.text(420, 505, "center", 15, DIM, "middle")
    d.arrow([(760, 515), (960, 515)])
    d.text(860, 505, "timer done", 15, DIM, "middle")
    d.arrow([(1040, 470), (1040, 290)])
    d.text(1030, 385, "Esc", 15, DIM, "end")
    d.arrow([(1120, 290), (1120, 470)])
    d.text(1132, 385, "Esc / RESUME", 15, DIM)
    d.arrow([(960, 225), (320, 225)])
    d.text(640, 216, "QUIT TO MENU", 15, DIM, "middle", bg=True)
    d.arrow([(1200, 495), (1300, 495), (1300, 285), (1440, 285)])
    d.text(1310, 380, "pellets_left = 0", 15, DIM)
    d.arrow([(1200, 540), (1300, 540), (1300, 745), (1440, 745)])
    d.text(1310, 640, "caught", 15, DIM)
    d.arrow([(1570, 330), (1570, 470)])
    d.text(1582, 405, "TIMED level 8", 15, DIM)
    d.arrow([(1570, 700), (1570, 560)])
    d.text(1582, 635, "last life", 15, DIM)
    d.arrow([(1700, 515), (1810, 515), (1810, 160), (200, 160), (200, 200)], hops=[(1760, 515)])
    d.text(1000, 151, "center", 15, DIM, "middle", bg=True)
    d.arrow([(1700, 285), (1760, 285), (1760, 930), (640, 930), (640, 560)])
    d.arrow([(1570, 790), (1570, 930)], end=False)
    d.text(1200, 921, "next level  /  lives left  >  READY", 15, DIM, "middle", bg=True)
    d.raw(f'<rect x="60" y="640" width="500" height="250" rx="12" fill="{PANEL}"/>')
    d.text(85, 678, "What the states drive", 21, TXT, weight="600")
    for i, s in enumerate(["freeze = not PLAYING (movers stop)", "which screen pixel_mixer shows",
                           "load_level for a new maze", "sound_cmd for audio_pwm",
                           "TIMED clock at 0 with lives left:", "  lose a life, refill, stay PLAYING"]):
        d.text(85, 714 + i * 29, s, 17, TXT if i < 4 else DIM)
    return d


def d_modes():
    d = D("Five modes, one design", "game_fsm turns the menu choice into a few flags; each block "
          "checks the flags it cares about", [5, 1, 2, 3, 4])
    C = {k: ROLE[k][0] for k in ROLE}
    d.box(60, 420, 300, 200, 5, "game_fsm", ["game_mode (0..4)", "difficulty (0..3)"], tsize=26, lsize=17)
    flags = [("maze_sel", 220, "#f2d6a2"), ("xl", 340, "#4da3ff"), ("timed", 460, "#ffc94d"),
             ("mrs", 580, "#ff8fc7"), ("super flags", 700, "#b984ff")]
    for n, y, c in flags:
        d.arrow([(360, 520), (430, 520), (430, y), (520, y)], color=c, width=2)
        d.pill(620, y, n, c, 19)
    mods = [("tile_map", 1, "loads 1 of 10 mazes"), ("maze_renderer", 1, "maze size, wall colour"),
            ("player_ctrl", 3, "XL size; magnet + portals"), ("enemy_ai", 4, "5th enemy; Ms. rules; Max Munch"),
            ("sprite_engine", 2, "Mrs. Munch; item; icy, see-through"),
            ("pixel_mixer", 2, "XL HUD; clock + dots; wheel page"), ("seven_seg", 5, "clock in place of score"),
            ("bonus_item", 4, "only in MRS. MUNCH"), ("wheel", 2, "only in SUPER SPECIAL")]
    ys = {}
    for i, (n, r, s) in enumerate(mods):
        y = 175 + i * 88
        ys[n] = y + 32
        d.box(1100, y, 280, 64, r, n, [], tsize=21)
        d.text(1405, y + 39, s, 18, DIM)
    edges = {"maze_sel": ["tile_map", "maze_renderer"],
             "xl": ["maze_renderer", "player_ctrl", "enemy_ai", "sprite_engine", "pixel_mixer"],
             "timed": ["pixel_mixer", "seven_seg"],
             "mrs": ["enemy_ai", "sprite_engine", "bonus_item"],
             "super flags": ["player_ctrl", "enemy_ai", "sprite_engine", "pixel_mixer", "wheel"]}
    for n, y, c in flags:
        x0 = 620 + (len(n) * 19 * 0.6 + 26) / 2
        for m in edges[n]:
            y1 = ys[m]
            d.raw(f'<path d="M {x0} {y} C {x0 + 200} {y}, {1100 - 200} {y1}, 1098 {y1}" fill="none" '
                  f'stroke="{c}" stroke-width="2.2" opacity="0.85"/>')
    d.text(60, 900, "maze_sel slots:  0 standard  ·  1 Easy  ·  2 Impossible  ·  3-5 XL (same three)  ·  "
           "6-9 Mrs. Munch A-D", 18, TXT)
    d.text(60, 932, "TIMED and SUPER SPECIAL reuse slot 0; MRS. MUNCH changes maze every 2 levels.",
           18, DIM)
    return d


def d_wheel():
    d = D("Super Special: the wheel is drawn by math, not stored as a picture",
          "wheel.v  ·  wheel_angle.mem (tools/gen_wheel.py)  ·  lfsr.v", [2, 1, 4, 5])
    C2 = ROLE[2][0]
    d.text(60, 190, "Drawing: every pixel, 2 clocks", 24, TXT, weight="600")
    lane1 = [(1, "px_e, py_e", "one clk early"), (2, "mirror", "fold into 1 quarter"),
             (2, "angle ROM", "136 x 136 quarter"), (2, "+102 - rot", "turn the wheel"),
             (2, "x5 >> 10", "slice 0..4"), (2, "slice colour", "> pixel_mixer")]
    for i, (r, t, s) in enumerate(lane1):
        x = 60 + i * 300
        d.box(x, 215, 240, 90, r, t, [s], tsize=22, lsize=15)
        if i:
            d.arrow([(x - 60, 260), (x, 260)])
    d.text(60, 345, "slice = (((angle + 102 - rot) mod 1024) x 5) >> 10", 22, C2, font=MONO)
    d.text(60, 410, "Spinning: once per frame", 24, TXT, weight="600")
    lane2 = [(5, "center press", "game_fsm: spin"), (4, "lfsr", "pick slice, 1/5 each"),
             (2, "remaining", "to stop + 3 turns"), (2, "v = sqrt(32 x rem)", "1 bit per clk"),
             (2, "rot += v", "rem -= v"), (5, "done", "slice > pu_type")]
    for i, (r, t, s) in enumerate(lane2):
        x = 60 + i * 300
        d.box(x, 435, 240, 90, r, t, [s], tsize=21, lsize=15)
        if i:
            d.arrow([(x - 60, 480), (x, 480)])
    d.arrow([(1380, 525), (1380, 575), (1080, 575), (1080, 525)])
    d.text(1230, 567, "every frame_tick", 15, DIM, "middle", bg=True)
    d.text(1590, 560, "rem = 0 after 2.8-3.2 s", 15, DIM, "middle")
    d.text(60, 650, "Why it works", 22, TXT, weight="600")
    for i, s in enumerate(["A circle is symmetric, so one quarter of angles is enough.",
                           "Turning the wheel is one subtraction, not redrawing an image.",
                           "Taking v = sqrt(32 x remaining) each frame is a constant slow-down,",
                           "so it always stops exactly on the slice the LFSR picked."]):
        d.text(60, 690 + i * 34, s, 19, TXT if i % 2 == 0 else DIM)
    d.image(1250, 620, 560, 380, "docs/super/frame_super_stopped.png", border=C2)
    return d


DIAGRAMS = [("01_system", d_system), ("02_vga_tilemap", d_vga_tiles), ("03_pixel_pipeline", d_pipeline),
            ("04_input_player", d_player), ("05_enemy_ai", d_enemy), ("06_game_fsm", d_fsm),
            ("07_mode_flags", d_modes), ("08_super_wheel", d_wheel)]


def main():
    os.makedirs(OUT, exist_ok=True)
    only = set(sys.argv[1:])
    tmp = tempfile.mkdtemp()
    for name, fn in DIAGRAMS:
        if only and name not in only:
            continue
        svg = fn().svg()
        page = os.path.join(tmp, name + ".html")
        with open(page, "w", encoding="utf-8") as f:
            f.write(f'<!DOCTYPE html><html><body style="margin:0;background:{BG}">{svg}</body></html>')
        png = os.path.join(OUT, name + ".png")
        subprocess.run([EDGE, "--headless=new", "--disable-gpu", "--hide-scrollbars",
                        "--allow-file-access-from-files", f"--window-size={W},{H}",
                        f"--screenshot={png}", "file:///" + page.replace("\\", "/")],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        print("wrote", os.path.relpath(png, ROOT))


if __name__ == "__main__":
    main()
