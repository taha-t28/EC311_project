# Maze Muncher: the full game (Roles 1-5)

Top module: `top` (`pacman_EC311.srcs/sources_1/new/top.v`). Pin file: `constrs_1/new/nexys_a7.xdc`.
Set up the Vivado project with `source <path-to-repo>/tools/add_full_game.tcl`.

## Playing on the Nexys A7

| Control | What it does |
|---|---|
| BTNU / BTND | move the cursor in the menus; steer up / down |
| BTNL / BTNR | steer left / right; BTNL goes back from the difficulty menu |
| BTNC (center) | select in the menus, start the game, back to the menu after GAME OVER |
| CPU_RESET | back to the start menu |

Flow: **game-mode menu** (only STANDARD for now) → **difficulty menu** (only NORMAL for now)
→ READY → playing → (caught: lose a life) → GAME OVER → center → menu.

* 7-segment display: `lives. level. - score`, e.g. `3.1.-  120`.
* Screen: maze in the middle, lives (hearts) on the left, score and level on the right.
* Sound: plug headphones or a speaker into the mono audio jack.
* The **tunnel** is on maze row 13 (level with the middle of the enemy pen): walk off one side and come back on the other.
  Enemies use it too.

Screenshots from the `tb_top` simulation are in `docs/screens/`.

## Files by role

| Role | Files | Notes |
|---|---|---|
| 1 VGA + maze | `vga_sync.v`, `tile_map.v`, `maze_renderer.v`, `maze.mem` | unchanged, apart from the tunnel opening in `maze.mem` (`tools/gen_maze.py`, row 13) |
| 2 Sprites, screen, top | `sprite_engine.v`, `pixel_mixer.v`, `top.v`, `nexys_a7.xdc`, `sprite_player.mem`, `sprite_enemy.mem`, `font.mem`, `screens.mem` | art and screen text come from `tools/gen_assets.tcl` |
| 3 Player | `debounce.v`, `player_ctrl.v` | pre-turn buffering, walls, eating, tunnel wrap, pen door is a wall |
| 4 Enemies | `enemy_ai.v`, `lfsr.v` | 4 personalities, scatter / chase / frightened, pen release |
| 5 Game engine | `game_fsm.v`, `bin2bcd.v`, `seven_seg.v`, `audio_pwm.v` | menus, states, score, lives, levels, sounds |

## Where the team plan was adjusted

* **Speed:** the plan's "1 pixel per frame" rule is kept as the step size, but the player takes 2 such steps per frame (the speed the earlier version had). Enemies take 1.75 steps per frame on level 1, plus 1/8 per level up to 2.25. Frightened enemies move at half speed.
* **Player turn-around:** the player can reverse between tiles; it stays on the same line, so this is always safe. Every other turn waits for tile alignment.
* **Enemy choice:** greedy |dx|+|dy| as planned, with two additions. On a tie the enemy keeps going straight. About 1 decision in 8 is random, because pure greedy chasing can circle the block above the pen forever while the player is below it.
* **Latency:** `sprite_engine` and `pixel_mixer` are pipelined to meet 100 MHz. `top.v` delays hsync and vsync by the same 3 clks, so nothing on the screen is shifted.
* **Extra ports**, all noted in each file header:
  * `game_fsm` has btn_up / btn_down / btn_left for the menus, and outputs game_mode, difficulty, menu_sel and enemy_speed.
  * `enemy_ai` has a speed input.
  * `pixel_mixer` has clk, score, level and menu_sel inputs.
  * `sprite_engine` has a clk input.

## Adding a game mode or difficulty later

1. In `game_fsm.v`, raise `NUM_MODES` / `NUM_DIFFS`.
2. In `tools/gen_assets.tcl`, add the new menu line with the next cursor slot (58, 59, …). Run the script, which rewrites `screens.mem`.
3. Use `game_mode` / `difficulty` where the rules differ. `enemy_speed` in `game_fsm.v` already has a `case (difficulty)` for this.

## Testbenches (all pass in xsim)

There is one testbench per module, in `sim_1/new`, plus two system tests:

* `tb_game` plays the whole engine with random buttons until GAME OVER, then restarts. It checks that nothing goes through a wall, that the score matches, and that lives and states change correctly.
* `tb_top` runs the complete design with real VGA timing and saves the four screenshots.

In Vivado the simulation top is `tb_game`, and the run time is set to "all".
