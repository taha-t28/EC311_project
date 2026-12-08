# SUPER SPECIAL: look decisions and build design (step 8)

Status: **built and tested** (Dec 8), on top of step 7. Tests: `tb_wheel` (new), and SUPER SPECIAL
checks in `tb_game_fsm`, `tb_player_ctrl`, `tb_enemy_ai`, `tb_sprite_engine`, `tb_pixel_mixer`,
`tb_game` and `tb_top` (part `super`, pictures `frame_super_*.ppm`).
Rules of the mode itself are in `feature_plan.md` (SUPER SPECIAL section).

Previews: `python tools/preview_super.py` writes `docs/super/wheel_screen.png` and
`docs/super/enemy_looks.png` (drawn with the game's own font, colours and enemy sprite).

## Approved looks

| Item | Decision |
|---|---|
| Wheel screen | As `wheel_screen.png`: title SUPER SPECIAL + LEVEL n on top, round wheel of 5 equal slices on the left, white pointer on top, colour legend on the right, the landed slice's name under the wheel in its colour, `CENTER/SPACE  SPIN` hint at the bottom. |
| Slice colours (12-bit) | NORMAL yellow `FE4`, MAX MUNCH orange `F80`, MAGNETIC ICE light blue `8EF`, PORTAL purple `B5F`, COMBO green `3D3`. |
| Spin | Center/space spins it; it slows to a stop over about 3 s on a random slice; then it **waits for another center/space press** to start the level (READY). |
| Max Munch enemies | **50/50 colour mix** with whatever is behind them (maze, pellets or black): option A in `enemy_looks.png`. |
| Magnetic Ice enemies | Icy light blue body `BEF`, white eye `FFF`, dark blue pupil `48A`, no rolling animation while frozen. |

## Rule details decided before coding (Dec 8)

| Question | Decision |
|---|---|
| Max Munch: enemy walks over a power-up | **Left alone**: enemies only eat small pellets (+10 each for you). |
| Ice: power-up picked up by the 5x5 magnet | **Counts**: adds +5 s like stepping on it (Ice levels only, not Combo). |
| Scatter/chase timer | **Pauses during Ice only**; keeps running during Max Munch. |
| Ice: enemies waiting in the pen | Their **release countdown freezes too**. |
| Portal: second portal used inside the 3 s | **Both stay open**, each for its own 3 s; chaser/ambusher aim for the newest. |
| Portal delay | **Every portal** (Portal levels and Combo Portals): Munch stands still **0.25 s** on/at it, then jumps; enemies and clocks keep running (he can be caught while waiting). |
| Portal animation | A purple (`B5F`) **swirl during the 0.25 s**, drawn **at the power-up spot** (a Portal level: the portal Munch stands on; Combo: the spot where that power-up was eaten). Combo power-ups otherwise look plain. |
| Combo: landed-on power-up is also a Portal | **Rules as written**: it fires (or queues) like any other and can send Munch back. |
| Exit direction after a portal | **Same direction** as when it stepped on (Munch and enemies). |
| Combo queue when a life is lost | **Lost**, like the running power-up. |
| Wheel hint | `CENTER/SPACE  SPIN` until it stops, then `CENTER/SPACE  START`. |

## Build design (as built)

- **Wheel state.** `game_state` has no free code (0..7 are used), so the wheel runs inside READY for
  SUPER SPECIAL: a `wheel_on` flag holds READY's timer while the wheel is up; `pixel_mixer` shows the
  wheel page while it is set. (The alternative, widening `game_state` to 4 bits, touches every
  module and testbench.)
- **Wheel drawing.** A block ROM gives the angle (0..255) of every pixel of one quarter of the
  wheel (136 x 136, mirrored for the other quarters). Slice = `((angle + rot) * 5) >> 8`; `rot`
  turns while spinning and slows down by a fixed step each frame; the stop point comes from the LFSR.
- **Max Munch 50/50 mix.** `sprite_engine` marks enemy pixels "see-through"; `pixel_mixer` averages
  that pixel's colour with the maze colour under it, per 4-bit channel.
- **Ice.** `enemy_ai` stops the frozen enemies; `sprite_engine` draws them with the ice colours and
  animation frame 0; `game_fsm` ignores collisions with them.
- Portal, Combo queue and Magnetic Ice pickup follow the rules in `feature_plan.md`; each gets
  testbench checks in `tb_game_fsm`, `tb_player_ctrl`, `tb_enemy_ai`, `tb_sprite_engine`,
  `tb_pixel_mixer` and a SUPER SPECIAL run in `tb_game`.

## As built, beyond the plan above

- **Wheel spin**: the result is drawn first (uniform, 1/5 each), with a stop point 20..82 % into that
  slice and 3 extra turns; each frame the wheel turns by sqrt(32 x remaining), a constant slow-down,
  so it stops after 2.8..3.2 s. `top.v`'s `WHEEL_SHIFT` (5) only changes for tests.
- **Wheel page**: page 14 (title, LEVEL, legend; legend box = font code 47) and page 15 (the 5 names,
  the SPIN / START hints) that `pixel_mixer` puts on rows 26 and 28.
- **Portal swirl**: `swirl.mem` (16 x 16, made by `tools/gen_wheel.py`, preview
  `docs/super/swirl_frames.png`): two purple arms on dark purple `304`, turning each frame of the wait.
- **tile_map write port**: shared, the player first; an enemy (Max Munch) waits while the player
  writes (`top.v`).
- **Spots**: 0 (row 3, col 1), 1 (3, 26), 2 (19, 1), 3 (19, 26) in the standard maze; diagonal of s
  is ~s. A Portal level clears with these 4 tiles left.
