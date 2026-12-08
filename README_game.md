# Maze Muncher: the full game (design notes)

Top module: `top` (`pacman_EC311.srcs/sources_1/new/top.v`). Pin file: `constrs_1/new/nexys_a7.xdc`.
Set up the Vivado project with `source <path-to-repo>/tools/add_full_game.tcl` (run it again after
pulling new files).

## Playing on the Nexys A7

| Button | Key | What it does |
|---|---|---|
| BTNU / BTND | W / S or Up / Down | move the cursor in the menus; steer up / down |
| BTNL / BTNR | A / D or Left / Right | steer left / right; left goes back from the difficulty menu |
| BTNC (center) | Space | select in the menus, start, spin / start the SUPER SPECIAL wheel, back to the menu after GAME OVER |
| | Esc | pause during play; Esc again resumes |
| CPU_RESET | | back to the start menu |

Flow: **game-mode menu** (STANDARD, XL, TIMED, MRS. MUNCH, SUPER SPECIAL) → **difficulty menu**
(STANDARD and XL only: EASY, NORMAL, HARDCORE, IMPOSSIBLE) → (SUPER SPECIAL: the wheel) → READY →
playing → (caught: lose a life) → GAME OVER (TIMED: YOU WIN after level 8) → center → menu.
Esc during play opens the pause menu (RESUME / QUIT TO MENU).

* 7-segment display: `lives. level. - score`, e.g. `3.1.-  120`; in TIMED the score digits show the
  clock, `M.SS`. The level digit stops at 9.
* Screen: maze in the middle, lives (hearts) on the left, score and level on the right. XL fills the
  screen with its maze and has one HUD line at the top. TIMED shows `TIME M:SS` instead of the score
  and 8 level dots above the maze.
* Sound: plug headphones or a speaker into the mono audio jack.
* Keyboard: a plain USB keyboard in the **USB HOST** port; the board's USB chip turns it into PS/2.
* Tunnels: the side tunnel is on maze row 13; each Mrs. Munch maze has two tunnel rows. Enemies use
  them too.

The rules of each mode, difficulty and power-up, as decided, are in `docs/feature_plan.md` (section 1)
and `docs/super_special_design.md`. Screenshots from the `tb_top` simulation are in `docs/screens/`
and `docs/super/`.

## Files by role

| Role | Files | Notes |
|---|---|---|
| 1 VGA + maze | `vga_sync.v`, `tile_map.v`, `maze_renderer.v`, `mazes.mem` | `tile_map` holds 2048 tiles (XL needs 39 columns) and loads one of 10 mazes from `mazes.mem` (`tools/gen_maze.py`) |
| 2 Sprites, screen, top | `sprite_engine.v`, `pixel_mixer.v`, `powerup_flash.v`, `wheel.v`, `top.v`, `nexys_a7.xdc`, `sprite_player.mem`, `sprite_enemy.mem`, `sprite_mrs.mem`, `sprite_item.mem`, `swirl.mem`, `wheel_angle.mem`, `font.mem`, `screens.mem` | art and screen text come from `tools/gen_assets.tcl`; the wheel and swirl ROMs from `tools/gen_wheel.py` |
| 3 Player | `debounce.v`, `ps2_rx.v`, `kbd_keys.v`, `player_ctrl.v` | pre-turn buffering, walls, eating, tunnel wrap, pen door is a wall, portals, the Magnetic Ice magnet; the keyboard works alongside the buttons |
| 4 Enemies | `enemy_ai.v`, `bonus_item.v`, `lfsr.v`, `item_paths.mem` | 5 enemies (the 5th only in XL), scatter / chase / frightened, pen release, Ms. Pac-Man differences, Max Munch eating, portals; the Mrs. Munch bonus item |
| 5 Game engine | `game_fsm.v`, `bin2bcd.v`, `seven_seg.v`, `audio_pwm.v` | menus, pause, states, modes, difficulties, score, lives, levels, TIMED clock, power-up effects, sounds |

## Where the team plan was adjusted

* **Speed:** the plan's "1 pixel per frame" rule is kept as the step size, but the player takes 2 such steps per frame (the speed the earlier version had). Enemies take 1.75 steps per frame on level 1, plus 1/8 per level up to 2.25. Frightened enemies move at half speed.
* **Player turn-around:** the player can reverse between tiles; it stays on the same line, so this is always safe. Every other turn waits for tile alignment.
* **Enemy choice:** greedy |dx|+|dy| as planned, with two additions. On a tie the enemy keeps going straight. About 1 decision in 8 is random, because pure greedy chasing can circle the block above the pen forever while the player is below it.
* **Latency:** `sprite_engine` and `pixel_mixer` are pipelined to meet 100 MHz. `top.v` delays hsync and vsync by the same 3 clks, so nothing on the screen is shifted. For the bigger final design (step 9) a few more paths got a register stage, none visible on screen: `maze_renderer` gives `maze_rgb` 1 clk after `px`/`py` (`pixel_mixer` uses it a stage later), `wheel.v` reads its ROM a clk early from `vga_sync`'s `px_e`/`py_e`, `tile_map` registers writes (and forwards them to the read ports), `enemy_ai` takes two extra clks per decision (`S_AIM`, `S_DIST`), and the collision checks and mode flags are registered.
* **Being caught:** on the frame a life is lost, everything freezes at once (`freeze` is high on that frame_tick), so Munch does not take that frame's step or eat the pellet under him.
* **Extra ports**, all noted in each file header:
  * `game_fsm` has btn_up / btn_down / btn_left / btn_pause for the menus and pause, and outputs game_mode, difficulty, menu_sel, enemy_speed and the mode and power-up signals (see its header).
  * `enemy_ai` has a speed input, and a write port of its own into `tile_map` (Max Munch), shared with the player's (the player goes first).
  * `pixel_mixer` has clk, score, level and menu_sel inputs, plus the HUD, wheel and blend inputs of the later modes.
  * `sprite_engine` has a clk input.

## Adding a game mode or difficulty later

1. In `game_fsm.v`, raise `NUM_MODES` / `NUM_DIFFS` (both are 3-bit codes; modes 0..4 are used).
2. In `tools/gen_assets.tcl`, add the new menu line; line k of a menu has cursor slot 57 + k. Run the
   script, which rewrites `screens.mem`.
3. Use `game_mode` / `difficulty` where the rules differ. `enemy_speed` in `game_fsm.v` already has a
   `case (difficulty)` for this.

Note that `game_state` uses all 8 of its 3-bit codes, which is why the SUPER SPECIAL wheel runs inside
READY (`wheel_on`) instead of as a state of its own.

## Testbenches (all pass in xsim)

There is one testbench per module, in `sim_1/new`, plus two system tests:

* `tb_game` plays the whole engine with random buttons in every mode (STANDARD and XL on NORMAL; the
  other difficulties are checked in `tb_game_fsm`) until GAME OVER, then restarts. It checks that nothing goes through a wall, that the score matches, and that lives
  and states change correctly. In SUPER SPECIAL it also steers Munch to a power-up to check each
  power-up type.
* `tb_top` runs the complete design with real VGA timing and saves screenshots of the menus, pause,
  XL, TIMED and SUPER SPECIAL screens. It has four parts (`+part_std`, `+part_xl`, `+part_timed`,
  `+part_super`); with none given, all four run in one simulation.

In Vivado the simulation top is `tb_game`, and the run time is set to "all". From a terminal,
`python tools/run_tests.py -j 8` runs the whole regression (every testbench, with `tb_top` split into
its four parts) 8 at a time; it takes about 15 minutes.
