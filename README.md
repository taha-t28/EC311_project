# Maze Muncher

An original maze-chase arcade game built entirely from custom hardware in Verilog, with no processor
and no software, on the Digilent Nexys A7-100T (Artix-7, xc7a100tcsg324-1).
EC 311 Introduction to Digital Logic Design, final project, Fall 2026.

## Team

| Member | Role | What they built |
|---|---|---|
| Taha | Role 1: VGA timing and maze memory | `vga_sync.v`, `tile_map.v`, `maze_renderer.v`, the mazes |
| Noah | Role 2: pixel pipeline and screen rendering | `sprite_engine.v`, `pixel_mixer.v`, `powerup_flash.v`, `wheel.v`, `top.v`, the art |
| Austin | Role 3: player controls and input | `debounce.v`, `ps2_rx.v`, `kbd_keys.v`, `player_ctrl.v` |
| Braden | Role 4: enemy AI | `enemy_ai.v`, `bonus_item.v`, `lfsr.v` |
| Mariana | Role 5: game engine and state machine | `game_fsm.v`, `bin2bcd.v`, `seven_seg.v`, `audio_pwm.v` |

The role numbers match the [Code structure](#code-structure) table and the colours in the
[Block diagrams](#block-diagrams).

## Demo video

**[Watch the final demo video (MP4, 7:34)](https://github.com/taha-t28/EC311_project/releases/download/demo-video/Maze_Muncher_Demo_Video.mp4)**

A walkthrough of the Verilog code, block diagram by block diagram, then a live demo of every mode on the
board. It is also on the [demo-video release page](https://github.com/taha-t28/EC311_project/releases/tag/demo-video).

## Presentation

[Maze_Muncher_Presentation.pptx](Maze_Muncher_Presentation.pptx)

## Overview

You steer Munch through a tile maze, eating pellets while enemies chase you. The game is shown on a
VGA monitor at 640x480, 60 Hz, and played with the board's push buttons or a USB keyboard.

- **Five game modes**, chosen from the start menu:

  | Mode | What it is |
  |---|---|
  | STANDARD | 28x28 maze, 4 enemies, 4 power-ups, endless levels |
  | XL | Wide 39x28 maze filling the screen, 5 enemies (the 5th copies another's personality each level), 6 power-ups |
  | TIMED | Standard maze against a clock (4:00 on level 1, 30 s less each level); eaten enemies add +10 s; clear 8 levels to win |
  | MRS. MUNCH | Follows Ms. Pac-Man's arcade rules with original art: 4 mazes with two tunnels each, bouncing bonus items, extra life at 10,000 |
  | SUPER SPECIAL | Before every level a wheel picks what power-ups do: NORMAL, MAX MUNCH, MAGNETIC ICE, PORTAL or COMBO |

- **Four difficulties** for STANDARD and XL: EASY (5 lives, 2 extra power-ups), NORMAL (3 lives),
  HARDCORE (1 life, 1 s shorter power-ups) and IMPOSSIBLE (1 life, no power-ups).
- **Player:** buffered turns (press a direction early and Munch turns as soon as the path opens),
  pellets 10 points, power pellets 50, enemies 200, and a side tunnel.
- **Enemies:** chaser, ambusher, wanderer and shy, switching between scatter and chase; after a power
  pellet they turn blue, slow and edible. Munch flashes white in the last 2 s of a power-up.
- **Pause:** Esc during play freezes everything and shows RESUME / QUIT TO MENU.
- **Game engine:** score, lives and level on screen and on the 8-digit 7-segment display, and
  square-wave sound effects on the mono audio jack.
- **Verified:** 19 self-checking testbenches, and the whole design meets timing at 100 MHz on the
  XC7A100T (see [Synthesis results](#synthesis-results)).

All art, tunes, names and mazes are original.

## Block diagrams

The colours show which role built each block: Role 1 blue, Role 2 purple, Role 3 green, Role 4 red,
Role 5 yellow, and grey for the board's pins and devices. They are drawn by `tools/gen_diagrams.py`
(`python tools/gen_diagrams.py` redraws them; it renders with Microsoft Edge).

**The whole system** (`top.v`)

![System block diagram](docs/diagrams/01_system.png)

**Role 1: VGA timing and the maze memory** (`vga_sync.v`, `tile_map.v`, `maze_renderer.v`)

![VGA timing and tile map](docs/diagrams/02_vga_tilemap.png)

**Role 2: the 3-clock pixel pipeline** (`maze_renderer.v`, `sprite_engine.v`, `wheel.v`, `pixel_mixer.v`)

![Pixel pipeline](docs/diagrams/03_pixel_pipeline.png)

**Role 3: inputs and the player state machine** (`debounce.v`, `ps2_rx.v`, `kbd_keys.v`, `player_ctrl.v`)

![Inputs and player](docs/diagrams/04_input_player.png)

**Role 4: one state machine for all five enemies** (`enemy_ai.v`, `lfsr.v`)

![Enemy AI](docs/diagrams/05_enemy_ai.png)

**Role 5: the game state machine** (`game_fsm.v`)

![Game FSM](docs/diagrams/06_game_fsm.png)

**Five modes, one design: the mode flags** (`game_fsm.v` to every block)

![Mode flags](docs/diagrams/07_mode_flags.png)

**The SUPER SPECIAL wheel** (`wheel.v`)

![Super Special wheel](docs/diagrams/08_super_wheel.png)

## Screenshots

From the `tb_top` simulation (the complete design with real VGA timing):

| | |
|---|---|
| ![Mode menu](docs/screens/frame_menu_mode.png) | ![Difficulty menu](docs/screens/frame_menu_diff.png) |
| ![Standard](docs/screens/frame_playing.png) | ![Paused](docs/screens/frame_paused.png) |
| ![XL](docs/screens/frame_xl_playing.png) | ![TIMED](docs/screens/frame_timed.png) |
| ![SUPER SPECIAL wheel](docs/super/frame_super_stopped.png) | ![Magnetic Ice](docs/super/frame_super_ice.png) |

The Mrs. Munch mazes are in `docs/mazes/`, the Mrs. Munch and bonus item art in `docs/sprites/`.

## Repository layout

| Folder | Contents |
|---|---|
| `pacman_EC311.srcs/sources_1/new/` | All Verilog source, plus the `.mem` ROM files (mazes, item paths, sprites, wheel, font, screens) |
| `pacman_EC311.srcs/sim_1/new/` | All Verilog testbenches |
| `pacman_EC311.srcs/constrs_1/new/` | Constraint files: `nexys_a7.xdc` (full game), `nexys_a7_vga.xdc` (maze-only bring-up) |
| `tools/` | Vivado setup scripts, the maze / art / wheel generators and the test runner |
| `docs/` | Block diagrams (`diagrams/`), screenshots (`screens/`, `super/`), maze and sprite previews, the feature plan and design notes |
| `Maze_Muncher_Presentation.pptx` | Final presentation slides |

## How to run

The Vivado project file is not in the repo, so you make a project once and a script adds every file.

1. Clone this repository.
2. In Vivado, create a new RTL project for part `xc7a100tcsg324-1`. Don't add any sources or
   constraints in the wizard.
3. In the Tcl Console, run:
   ```
   source <path-to-repo>/tools/add_full_game.tcl
   ```
   This adds all sources, `.mem` files and testbenches, sets `top` as the top module, enables only
   `nexys_a7.xdc`, and sets `tb_game` as the simulation top. Run it again after pulling new files.
4. Click **Generate Bitstream**, then open the **Hardware Manager** and program the board.
5. Plug a VGA monitor into the board. For sound, plug headphones or a speaker into the audio jack.
   A USB keyboard goes in the **USB HOST** port (a plain keyboard; hubs are not supported).

### Controls

The buttons and the keyboard work together.

| Button | Key | What it does |
|---|---|---|
| BTNU / BTND | W / S or Up / Down | Move the cursor in the menus; steer up / down |
| BTNL / BTNR | A / D or Left / Right | Steer left / right; left goes back from the difficulty menu |
| BTNC (center) | Space | Select in the menus, start the game, spin and start the SUPER SPECIAL wheel, back to the menu after GAME OVER |
| | Esc | Pause during play (Esc again resumes) |
| CPU_RESET | | Back to the start menu |

The 7-segment display shows `lives. level. - score`, for example `3.1.-  120`. In TIMED the score
digits show the clock instead, `M.SS`.

### Simulation

Click **Run Simulation**. The simulation top is `tb_game` and the run time is "all". To run another
testbench, set it as the simulation top. `tb_top` runs the complete design with real VGA timing and
saves 640x480 `.ppm` screenshots in the simulation run folder; the PNGs in `docs/screens/` and
`docs/super/` are those frames.

From a terminal, `python tools/run_tests.py -j 8` runs every testbench, 8 at a time, and prints
PASS / FAIL for each (`--quick` leaves out the slow `tb_top`; see the script's header).

## Synthesis results

Vivado 2024.1, part xc7a100tcsg324-1, the complete game (`top`) with `nexys_a7.xdc` (100 MHz clock):

| | Used | Available | |
|---|---|---|---|
| Slice LUTs | 3,663 | 63,400 | 5.8 % |
| &nbsp;&nbsp;of which LUT RAM (the tile map) | 451 | 19,000 | 2.4 % |
| Slice registers | 1,562 | 126,800 | 1.2 % |
| Block RAM tiles (mazes, screens, wheel, sprites) | 31 | 135 | 23.0 % |
| DSP slices | 3 | 240 | 1.3 % |

Timing after place and route: **all constraints met**, worst setup slack +0.327 ns and worst hold
slack +0.086 ns at 100 MHz (10 ns), 0 failing endpoints. No critical warnings.

The first build of the finished design missed 100 MHz by up to 3.2 ns; a few paths got one more
register stage (tile writes, the maze tile read, the wheel ROM, enemy decisions, collision checks),
none of which changes what is seen or played. Details in [README_game.md](README_game.md).

## Code structure

`top.v` connects everything. Each module has a header comment that describes its ports and timing.

| Role | File | What it does |
|---|---|---|
| 1 VGA + maze | `vga_sync.v` | 640x480 @ 60 Hz timing from the 100 MHz clock: 25 MHz pixel enable, `px`/`py`, `video_on`, `frame_tick` once a frame |
| 1 | `tile_map.v` | 2048 x 2-bit maze memory: 3 async read ports (renderer, player, enemies), one write port, `pellets_left`, loads a maze from `mazes.mem` |
| 1 | `maze_renderer.v` | Draws the maze: 16x16 px tiles, standard or XL layout, each maze in its wall colour |
| 1 | `mazes.mem` | All 10 mazes (standard, Easy, Impossible, the same three for XL, Mrs. Munch A-D), generated by `tools/gen_maze.py` |
| 1 | `maze_test_top.v` | Bring-up top: the maze alone on VGA, `pellets_left` on the LEDs |
| 2 Sprites + screen | `sprite_engine.v` | Draws the player, 5 enemies, the bonus item and the portal swirl from ROM bitmaps (2-clock pipeline) |
| 2 | `pixel_mixer.v` | Picks each pixel's final colour: menus, banners, sprites, maze, HUD, the wheel page |
| 2 | `powerup_flash.v` | The white flashing in the last 2 s of a power-up |
| 2 | `wheel.v` | SUPER SPECIAL wheel: drawing (angle ROM `wheel_angle.mem`) and the random spin |
| 2 | `top.v` | Top level: wires every module to the board pins |
| 2 | `sprite_*.mem`, `swirl.mem`, `font.mem`, `screens.mem` | Art and screen text, generated by `tools/gen_assets.tcl` and `tools/gen_wheel.py` |
| 3 Player | `debounce.v` | Synchronises and debounces the 5 buttons (~10.5 ms) |
| 3 | `ps2_rx.v`, `kbd_keys.v` | USB keyboard (through the board's USB-to-PS/2 chip): bytes, then held keys |
| 3 | `player_ctrl.v` | Player movement: buffered turns, walls, eating, tunnels, portals, the Magnetic Ice magnet |
| 4 Enemies | `enemy_ai.v` | One shared state machine moves all 5 enemies: targets, scatter / chase / frightened, pen release, Max Munch eating, portals |
| 4 | `bonus_item.v` | MRS. MUNCH bonus item: enters from a tunnel, loops the pen, leaves by another (`item_paths.mem`) |
| 4 | `lfsr.v` | 16-bit pseudo-random number generator |
| 5 Game engine | `game_fsm.v` | Menus, pause, game states, modes, difficulties, collisions, score, lives, levels, TIMED clock, power-up effects, sound triggers |
| 5 | `bin2bcd.v` | Converts the binary score to decimal digits |
| 5 | `seven_seg.v` | Drives the 8-digit 7-segment display |
| 5 | `audio_pwm.v` | Square-wave sound effects on the mono audio jack |

The constraint file for the full game is `nexys_a7.xdc`. There is one testbench per module
(`tb_<module>.v`), plus two system tests: `tb_game` plays the whole engine with random buttons in
every mode, and `tb_top` runs the complete design.

Design notes, including where the team plan was adjusted, are in [README_game.md](README_game.md).
The rules of every mode, as decided, are in [docs/feature_plan.md](docs/feature_plan.md) and
[docs/super_special_design.md](docs/super_special_design.md).

### Shared conventions (every role relies on these)

- **Tile address** = `{row[4:0], col[5:0]}` = row*64 + col. Rows 0..27 are used, and cols 0..27
  (standard and Mrs. Munch) or 0..38 (XL).
- **Tile codes**: `0` empty, `1` wall, `2` pellet, `3` power pellet. A tile holds a pellet when bit 1 is set.
- **Pixel -> tile**: standard `col = (px-96)>>4`, `row = (py-16)>>4`; XL `col = (px-8)>>4`, `row = (py-32)>>4`.
- **Reads are async**: `rdata_*` is valid in the same cycle as `raddr_*`.
- **Writes are registered**: a write reaches the RAM one clk later, but the read ports forward it, so
  every read sees the new tile from the next clk on.
- **Eating a pellet** (Role 3): write `0` to its address; `pellets_left` drops by 1 (one clk after the
  write reaches the RAM). Level is clear at 0.
- **`load_level`** (or `rst`) loads the selected maze from `mazes.mem` in ~20 us; it also runs once at
  power-up. During a load, writes are ignored and `pellets_left` reads 1023 (never a false level clear).
- The centre pen is empty, for the enemies.

### Changing the mazes

Edit the drawings in `tools/gen_maze.py` and run `python tools/gen_maze.py`. It checks that each
border is closed and every open tile is reachable, and rewrites `mazes.mem` and `item_paths.mem`.
To bring up the maze alone, source `tools/add_role1_sources.tcl` instead of `add_full_game.tcl`.
