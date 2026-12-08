# Maze Muncher: feature plan (modes, difficulties, keyboard, pause)

Status: mazes approved; steps 1-9 are implemented and pass their testbenches (step 8 SUPER SPECIAL,
step 9 synthesis: the whole design meets timing at 100 MHz on the XC7A100T). The Mrs. Munch and bonus
item art (`docs/sprites/`) still needs your sign-off (approval gate 2). Every rule below is either your request or
your answer to a clarifying question; anything I still have to look up or draw is listed under
"Approval gates" and "Facts to verify".

## 1. Decisions (what each feature does)

### Menus
- Game-mode menu, in this order: **STANDARD, XL, TIMED, MRS. MUNCH, SUPER SPECIAL**.
- The difficulty menu appears only after STANDARD and XL: **EASY, NORMAL, HARDCORE, IMPOSSIBLE**.
  TIMED, MRS. MUNCH and SUPER SPECIAL go straight to READY.

### Difficulties (STANDARD and XL only)

| | Lives | Power-ups (standard / XL) | Frightened time |
|---|---|---|---|
| EASY | 5 | 6 / 8 | as Normal |
| NORMAL | 3 | 4 / 6 | 6 s on level 1, -0.5 s per level, min 2 s (unchanged) |
| HARDCORE | 1 | 4 / 6 | Normal minus 1 s: 5 s on level 1, -0.5 s per level, min 1 s |
| IMPOSSIBLE | 1 | 0 / 0 (those spots hold regular pellets) | n/a |

Enemy speed and everything else stay as in Normal.

### XL
- Maze 39 x 28 tiles of 16 px = **624 x 448 px**, with a **32 px HUD strip at the top** (score, lives,
  level). Maze on screen at x 8..631, y 32..479.
- 6 power-ups on Normal/Hardcore, 8 on Easy, 0 on Impossible.
- **5 enemies.** Each level the 5th enemy is given, at random, the logic of one of the other four
  (chaser, ambusher, wanderer, shy). It is drawn in the **colour of the enemy it copies**, starts inside
  the pen and leaves it **last**, after enemy 4.
- As built: enemy 4 (the 5th) leaves the pen 600 frames (10 s) after a (re)spawn, following the
  existing 1 / 4 / 7 s pattern of the others. Its personality (`e4_kind`) is redrawn at random for
  every new game and every level. HUD: one line at the very top, `LIVES` + hearts on the left,
  `LEVEL` in the middle, `SCORE` on the right. READY / LEVEL CLEAR / GAME OVER / PAUSED banners sit
  in the same place over the maze as on the standard screen.

### TIMED (standard 28 x 28 maze, 4 power-ups, 3 lives)
- Clock per level: 4:00, 3:30, 3:00, 2:30, 2:00, 1:30, 1:00, 0:30, so **8 levels**. Clearing level 8
  shows a **YOU WIN screen**, then center/space goes back to the menu.
- Speed: the game's normal logic (your 5%-per-level idea was dropped).
- Power-ups: normal frightened behaviour and length (as Standard). While one is active the **clock is
  frozen**. Each enemy eaten adds **+10 s**; the clock can never go above **that level's start time
  + 30 s**.
- Clock reaches 0: **lose a life, clock refills to the level's full time, eaten pellets stay eaten,
  play continues without moving anyone**. Out of lives: GAME OVER.
- Caught by an enemy: lose a life as usual (READY, everyone back to start); **the clock is not reset**.
- **No score in TIMED.** The clock (M:SS) replaces the score on screen, and on the 7-segment it
  replaces only the score digits (lives and level stay).
- **8 level dots at the top**: green = completed, yellow = current, red = future.
- As built: the dots are on the top text row above the maze; the right-hand HUD reads `TIME` and
  `M:SS` where `SCORE` was; the 7-segment shows `M.SS` in the score digits (the decimal point after
  the minutes is the colon). A time-out plays the death sound. When the clock runs out on the last
  life the game goes through the usual dying pause to GAME OVER. The clock never shows 0:00: it
  refills (or ends the game) on the second it would reach it.

### MRS. MUNCH (follows Ms. Pac-Man's arcade rules; names, art and mazes are original)
- **4 original 28 x 28 mazes**, each with **two tunnel rows**, changing **every 2 levels**
  (A on 1-2, B on 3-4, C on 5-6, D on 7-8, then repeat).
- 4 power-ups per maze, 3 lives, **one extra life at 10,000 points**.
- **Bonus item** twice per level, after 64 and 176 pellets eaten: it enters from a tunnel, bounces
  around the maze, and leaves through another tunnel if not eaten. Values 100, 200, 500, 700, 1000,
  2000, 5000 on levels 1-7, then a random one of those from level 8. Item art is original.
- **Mrs. Munch sprite**: an original new look (e.g. with a bow) and colours.
- Any other rule not listed here also follows Ms. Pac-Man (see "Facts to verify").
- As built:
  - **Item path**: enters at one of the 4 tunnel mouths (random), goes twice round the lane
    around the pen (Ms. Pac-Man's fruit loops round the ghost house), then leaves through a
    *different* mouth. Speed 1 px per frame (half of Mrs. Munch's), and it hops 0-3 px as it goes.
    A trip takes about 22-31 s. The routes are shortest paths computed offline by
    `tools/gen_maze.py` (`item_paths.mem`), so the item never gets lost. A life lost removes the
    item; an item due while one is out comes out when that one has gone.
  - **Items** (original art, `docs/sprites/items.png`): grapes 100, lollipop 200, cupcake 500,
    donut 700, melon slice 1000, ice cream 2000, diamond 5000.
  - **Mrs. Munch** (`docs/sprites/mrs_munch.png`): Munch's shape in pink with a red bow,
    eyelashes and red lips. She flashes white at the end of a power-up like Munch.
  - **Mazes** are drawn in their own wall colours: A coral, B teal, C orange, D violet.
  - **Extra life** at 10,000 (once per game; the jingle plays). Bonus item eaten: the
    enemy-eaten sound.
  - **Enemies** (Ms. Pac-Man differences): during the first scatter period of each level,
    enemies 0 and 1 (chaser and ambusher) move at random instead of heading for their corners
    (a life lost before the first chase does not start that again); enemies move at half speed on
    a tunnel mouth tile (each Mrs. Munch tunnel is a single tile at each edge).

### SUPER SPECIAL (standard 28 x 28 maze, 4 power-ups, 3 lives, endless levels)
- **Before every level** a **round wheel** with 5 equal slices (1/5 odds each) is shown. Center or
  space spins it once; it slows down and stops by itself on a random slice. The slice under the
  pointer is named in text below the wheel while it spins, and a colour legend beside the wheel names
  every slice. The result sets what every power-up does for that level:
  1. **NORMAL**: as today (enemies frightened and edible).
  2. **MAX MUNCH**: for the normal frightened time, enemies cannot be eaten and cannot hurt you, keep
     chasing you the same way, eat any pellet they walk over (you get the full 10 points each), and are
     drawn **see-through (translucent)** so the maze shows through them.
  3. **MAGNETIC ICE**: for **5 s**, Munch picks up every pellet **and power-up** in the 5 x 5 tiles
     centred on him (full points); all enemies freeze in place, turn **icy (light blue/white)**, and
     can be walked through. Eating another power-up while Ice is active adds **+5 s** to what is left.
  4. **PORTAL**: every power-up becomes a **permanent portal** (never eaten, does not count toward
     clearing the level, no frightened mode this level). Stepping on one sends Munch to the
     **diagonally opposite portal** (top-left <-> bottom-right, top-right <-> bottom-left); landing on a
     portal does not trigger it until Munch steps off. Only Munch can use portals, except: for **3 s**
     after Munch uses one, **that portal** works for enemies too, and any enemy that steps on it
     teleports. During those 3 s only, the **chaser and the ambusher** aim for that portal on purpose
     **if** their tile distance (|dx|+|dy|) to the portal is smaller than to Munch's new position.
     Wanderer and shy only go through if their normal path takes them onto it.
  5. **COMBO**: every power-up looks the same, and each one is independently, with equal odds, a
     Normal, Max Munch, Magnetic Ice or Portal power-up; you only learn which when it activates.
     - A **Portal** power-up is one-time: it teleports you to the diagonally opposite power-up spot
       and is gone. If that spot still has a power-up, you **eat it on landing**.
     - Eating a power-up while one is running puts it in a **queue** (no limit, it stays hidden) and it
       activates right after the current one ends. Ice's +5 s rule does **not** apply in Combo. A
       queued Portal teleports when its turn comes, from wherever you are, to the spot diagonal from
       where you ate it.

### Power-up ending flash (all modes and difficulties)
- In the **last 2 s** of any timed power-up, Munch **alternates between his colour and white**, slowly
  at first (every 0.5 s) and faster and faster until about every 0.07 s at the end. (Portal power-ups
  have no end, so they never flash.)

### Being caught (decided in step 9)
- **Everything freezes at the catch**: on the frame Munch is caught (or a TIMED clock runs out and
  costs a life) nobody takes that frame's steps, so Munch does not eat the pellet he stands on and the
  enemies do not move. (Before, he finished that frame's move and the pellet under him vanished
  without points.)

### USB keyboard and pause
- A keyboard in the board's **USB HOST** port works **together with** the board buttons:
  W/A/S/D **and** arrow keys steer and move the menu cursor, **Space** = center/select, **Esc** = pause.
- **Pause** works only while PLAYING, only with Esc. It freezes everything (including the TIMED clock
  and power-up timers) and shows a **pause menu: RESUME / QUIT TO MENU**, chosen with up/down and
  Space/center; Esc also resumes.

## 2. Approval gates (you sign off before code)

1. **Maze drawings** (I draft in `tools/gen_maze.py`, render each to a PNG for you):
   - XL 39 x 28 maze with 6 power-ups, plus the 2 extra Easy spots (8 total).
   - The 2 extra Easy power-up spots on the standard maze (6 total).
   - The 4 Mrs. Munch mazes (two tunnel rows each, 4 power-ups each).
2. **Art** (rendered PNGs): Mrs. Munch sprite, bonus item sprites, wheel slice colours, icy and
   translucent enemy looks.

## 3. Facts to verify (Ms. Pac-Man rules; per your instruction I follow them rather than ask)
Looked up for step 7. No official source turned up, only fan wikis, strategy guides and forum
posts, and those disagree in places. What I used:
- Maximum lives: only one extra life is awarded (at 10,000), so Mrs. Munch tops out at 4 lives,
  within the 5 hearts the HUD shows. (The 10,000-point life comes from the Atari home version's
  manual. I found nothing for the arcade game, so this is the assumed arcade default.)
- Enemy differences: the red and pink ghosts move randomly during the first scatter period of a
  round (the window is given either as the first behaviour mode or the first 7 s); ghosts are
  slowed in the tunnels (the exact factor varies by version; half is used here).
- Bonus item: enters from a tunnel twice per round, loops round the ghost house, then bounces off
  through a tunnel and is gone. The 64 / 176 dot counts were confirmed for Pac-Man only; the plan's
  values are kept. No time limit: it leaves when its path is done.

## 4. Implementation steps

Each step ends with its testbenches passing in xsim (Vivado 2024.1, `C:\Xilinx\Vivado\2024.1`, run
from the command line), and the full existing regression still passing.

1. **Keyboard + pause.**
   New `ps2_rx.v` (PS/2 receiver: the Nexys A7's USB host chip turns the keyboard into PS/2 on
   `PS2_CLK` F4 / `PS2_DATA` B2) and `kbd_keys.v` (scan-code set 2 decoder holding a pressed/released
   level for W A S D, 4 arrows (E0-prefixed), Space, Esc; F0 = release). OR the key levels with the
   debounced buttons in `top.v`. Add `ST_PAUSE` to `game_fsm.v` and a pause-menu page to
   `gen_assets.tcl` / `screens.mem`. Add the two pins to `nexys_a7.xdc`.
2. **Menus.** 5 modes (menu_sel / game_mode widen to 3 bits), 4 difficulties, skip the difficulty
   menu for TIMED/MRS/SUPER, more cursor slots in `gen_assets.tcl`.
3. **Difficulties.** `lives` widens to 3 bits (5 hearts on the HUD, 7-seg already shows a digit).
   Power-up count per difficulty: a per-level maze variant (extra or removed power pellets) chosen at
   `load_level`. Hardcore frightened length in `game_fsm.v`.
4. **Ending flash.** `game_fsm` outputs the remaining power-up frames; `sprite_engine` swaps Munch's
   body colour to white on the flash schedule.
5. **XL.** Make maze width/height, origin and coordinate widths parameters across `tile_map`,
   `maze_renderer`, `player_ctrl`, `enemy_ai`, `sprite_engine`, `pixel_mixer`, `game_fsm` (x needs
   10 bits, tile address 11 bits, column 6 bits). A second tile map/ROM for the XL maze, selected by
   `game_mode`. `enemy_ai` with N = 5 and a per-level random personality for enemy 4; colour follows it.
   XL HUD layout at the top.
6. **TIMED.** Clock (frames -> M:SS) in `game_fsm.v`, freeze during power-ups, +10 s with the cap,
   time-out life loss without respawn, YOU WIN page, level dots and clock on the HUD, clock digits on
   the 7-seg in place of the score.
7. **MRS. MUNCH.** *(done)* 4 maze ROMs selected by level, second tunnel row in player/enemy/sprite wrap logic,
   bonus item module (`bonus_item.v`: tunnel entry, bouncing path, value table, exit), new player
   sprite set, extra life at 10,000, Ms. Pac-Man enemy differences from section 3.
   As built: the wrap logic already handled any tunnel row, so the second row needed no change
   (`tb_player_ctrl` now checks both rows); `game_fsm` gives the maze's tunnel rows (`tun_a`,
   `tun_b`), counts pellets per level for the item requests (`bonus_spawn`), adds the item's
   points and the extra life, and flags the first scatter; new ROMs `item_paths.mem`,
   `sprite_mrs.mem`, `sprite_item.mem`; `tools/preview_sprites.py` renders the art.
8. **SUPER SPECIAL.** Wheel page (`wheel.v`: per-pixel angle from a ROM, slice = (angle + rotation)
   mod 5, pointer, name text, legend; spin with deceleration, random stop from `lfsr`), power-up type
   per level, then each type in order: Max Munch (enemies write 0 to pellet tiles they pass and add
   score; translucent blend in `pixel_mixer`), Magnetic Ice (5 x 5 sweep, enemy freeze, icy colour,
   walk-through, +5 s), Portal (portal tiles not counted in `pellets_left`, teleport, 3 s enemy
   window, chaser/ambusher targeting rule), Combo (random type per power-up at level load, hidden;
   queue up to the 4 power-ups in the maze, which is "unlimited" in practice; one-time portal with
   eat-on-landing).
   *(done)* As built: `wheel.v` (spin with a sqrt slow-down to a random, uniformly chosen slice;
   drawing from `wheel_angle.mem`, made by `tools/gen_wheel.py`), wheel pages 14 / 15, the power-up
   engine in `game_fsm.v` (`fx` says what `fright_timer` times; Combo queue; portal wait, jumps and
   open spots), the 5 x 5 magnet, hold and jumps in `player_ctrl.v`, pellet eating / portal jumps /
   aim rule in `enemy_ai.v` (sharing tile_map's write port, player first), icy / see-through looks
   and the swirl (`swirl.mem`) in `sprite_engine.v`, the 50/50 mix in `pixel_mixer.v`. Rule details
   decided along the way are in `super_special_design.md`.
9. **Whole-design checks.** *(done)* Synthesis + implementation in Vivado: timing met at 100 MHz and
   the design fits the XC7A100T; `tb_top` screenshots of every new screen (menus, pause, XL, TIMED
   HUD, wheel) for you to look at (`docs/screens/`, `docs/super/`). As built: the first build missed
   100 MHz by up to 3.2 ns, so these paths got a register stage, none of which changes what is seen
   on screen or how the game plays:
   - `tile_map`: writes are registered (a write reaches the RAM one clk later; the read ports forward
     it, so every read sees it at once; `pellets_left` follows one clk later).
   - `maze_renderer`: the tile read is registered, the colour picked a clk later in the stage that
     `pixel_mixer` already had for it (the picture is not shifted).
   - `wheel`: the angle ROM is read a clk early (`vga_sync`'s new `px_e` / `py_e`) with its output
     register, so the wheel pixel still comes 2 clks after `px` / `py`.
   - `enemy_ai`: two short states (`S_AIM` target choice, `S_DIST` distance) split the long
     decision paths; `game_fsm` and `bonus_item`: collision checks and the mode flags registered.
   Found by the regression on the way: the frame-of-the-catch pellet (see "Being caught" above).

## 5. Testbenches (self-checking, one per new/changed module)

| Testbench | Checks |
|---|---|
| `tb_ps2_rx` (new) | Bit-level PS/2 frames, parity errors rejected, byte output |
| `tb_kbd_keys` (new) | Press/release of every key, E0 arrows, F0 breaks, Esc/Space levels |
| `tb_game_fsm` (extended) | Menu order and skipping, 4 difficulties (lives, fright time), pause menu, TIMED clock / freeze / +10 s cap / time-out / win after 8 levels, extra life at 10,000, wheel result per level, Combo queue |
| `tb_player_ctrl` (extended) | XL widths and wrap, two tunnel rows, portal teleport and no re-trigger on landing, Magnetic Ice 5 x 5 pickup |
| `tb_enemy_ai` (extended) | 5 enemies, 5th copies a personality, release order, Max Munch pellet eating, Ice freeze, portal window (only 3 s, only when closer to the portal) |
| `tb_tile_map` (extended) | XL map size, maze variant selection, portal tiles excluded from `pellets_left` |
| `tb_sprite_engine`, `tb_pixel_mixer` (extended) | Ending flash schedule, 5th enemy colour, translucent and icy enemies, new HUD pages |
| `tb_bonus_item` (new, done) | Entry at each tunnel mouth, never in a wall, 1 px per frame, bounce, two laps round the pen, exit at a different mouth, values per level and random from level 8, eaten pulse, waiting request, respawn / load / freeze, second maze's tunnel rows |
| `tb_wheel` (new) | Wheel odds over many spins, stop slice matches the text |
| `tb_game` (extended) | Random play in every mode + difficulty until GAME OVER/WIN: no wall crossing, score matches pellets eaten |
| `tb_top` (extended) | Full design with real VGA timing; screenshots of the new screens |

## 6. Risks

- **Schedule:** the README lists the demo video as due 12/9 (two days from now). This is a large
  amount of new hardware; doing it step by step (each step merged only when its testbenches pass)
  keeps the current game working at every point.
- **Keyboards:** the board's USB host chip supports one plain USB keyboard (no hubs); some keyboards
  with built-in hubs or extra functions may not work.
- **Size and timing:** XL + 4 Mrs. Munch mazes + the wheel angle ROM add memory and logic; step 9
  confirms it fits and meets 100 MHz.
