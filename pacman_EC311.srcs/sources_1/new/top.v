`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// top.v  --  Maze Muncher, whole game for the Nexys A7-100T (Role 2 integration)
//
// Controls:
//   BTNC                center: select in the menus, start, restart after GAME OVER
//   BTNU/BTND/BTNL/BTNR steer the player; up/down move through the menus,
//                       left goes back from the difficulty menu
//   CPU_RESET           back to the start menu
//   USB keyboard        (in the USB HOST port) works alongside the buttons:
//                       W/A/S/D and the arrow keys steer and move the menu
//                       cursor, Space = center, Esc = pause during play
// Outputs: VGA 640x480, 7-segment "lives. level. - score", sound on the
// mono audio jack.
//
// The block diagram and every signal name follow the team plan's interface
// contract. Parameters are only changed by testbenches (shorter debounce,
// timers, faster audio); keep the defaults for the board.
// -----------------------------------------------------------------------------
module top #(
    parameter DEBOUNCE_BITS  = 20,
    parameter SCAN_BITS      = 20,
    parameter CLKS_PER_MS    = 100000,
    parameter READY_FRAMES   = 120,
    parameter DYING_FRAMES   = 90,
    parameter CLEAR_FRAMES   = 150,
    parameter PS2_FILTER     = 8,
    parameter PS2_TIMEOUT    = 20000,
    parameter SEC_FRAMES     = 60,      // TIMED: frames per clock second (tests shorten it)
    parameter WHEEL_SHIFT    = 5        // SUPER wheel slow-down (tests raise it to stop sooner)
) (
    input  wire       CLK100MHZ,
    input  wire       CPU_RESETN,
    input  wire       BTNC,
    input  wire       BTNU,
    input  wire       BTND,
    input  wire       BTNL,
    input  wire       BTNR,
    input  wire       PS2_CLK,
    input  wire       PS2_DATA,
    output wire [3:0] VGA_R,
    output wire [3:0] VGA_G,
    output wire [3:0] VGA_B,
    output reg        VGA_HS = 1'b1,
    output reg        VGA_VS = 1'b1,
    output wire [6:0] SEG,
    output wire       DP,
    output wire [7:0] AN,
    output wire       AUD_PWM,
    output wire       AUD_SD
);
    wire clk = CLK100MHZ;

    // ---- reset: synchronised, active high ----
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) rst_sync <= {rst_sync[0], ~CPU_RESETN};
    wire rst = rst_sync[1];

    // ---- buttons (Role 3) ----
    wire b_start, b_up, b_down, b_left, b_right;
    debounce #(.N(5), .CNT_BITS(DEBOUNCE_BITS)) u_debounce (
        .clk(clk),
        .btn_in ({BTNC,    BTNU, BTND,   BTNL,   BTNR}),
        .btn_out({b_start, b_up, b_down, b_left, b_right})
    );

    // ---- USB keyboard (PS/2 from the board's USB host chip) ----
    wire [7:0] kb_data;
    wire       kb_valid;
    wire       k_up, k_down, k_left, k_right, k_space, k_esc;
    ps2_rx #(.FILTER(PS2_FILTER), .TIMEOUT(PS2_TIMEOUT)) u_ps2 (
        .clk(clk), .rst(rst), .ps2_clk(PS2_CLK), .ps2_data(PS2_DATA),
        .data(kb_data), .valid(kb_valid)
    );
    kbd_keys u_keys (
        .clk(clk), .rst(rst), .data(kb_data), .valid(kb_valid),
        .key_up(k_up), .key_down(k_down), .key_left(k_left), .key_right(k_right),
        .key_space(k_space), .key_esc(k_esc)
    );

    // a key and its board button do the same thing
    wire btn_start = b_start | k_space;
    wire btn_up    = b_up    | k_up;
    wire btn_down  = b_down  | k_down;
    wire btn_left  = b_left  | k_left;
    wire btn_right = b_right | k_right;
    wire btn_pause = k_esc;

    // ---- VGA timing and maze (Role 1) ----
    wire       pix_en, hsync, vsync, video_on, frame_tick;
    wire [9:0] px, py, px_e, py_e;            // px_e / py_e: one clk ahead (for wheel.v)
    vga_sync u_sync (
        .clk(clk), .rst(rst), .pix_en(pix_en), .hsync(hsync), .vsync(vsync),
        .video_on(video_on), .px(px), .py(py), .px_e(px_e), .py_e(py_e),
        .frame_tick(frame_tick)
    );

    wire [10:0] raddr_r, raddr_p, raddr_e, waddr;
    wire [9:0]  pellets_left;
    wire [1:0]  rdata_r, rdata_p, rdata_e, wdata;
    wire        we, load_level;
    // tile_map's one write port: the player's writes, else an enemy's (SUPER
    // SPECIAL Max Munch); enemy_ai waits while the player writes (wr_busy)
    wire [10:0] waddr_p, waddr_e;
    wire [1:0]  wdata_p;
    wire        we_p, we_e, e_pellet;
    assign we    = we_p | we_e;
    assign waddr = we_p ? waddr_p : waddr_e;
    assign wdata = we_p ? wdata_p : 2'd0;
    wire [3:0]  maze_sel;                    // which maze to load (game_fsm)
    wire        xl;                          // XL mode: 39-column maze, 5 enemies (game_fsm)
    wire        timed, won;                  // TIMED mode, TIMED all levels cleared (game_fsm)
    wire [11:0] clock_mss;                   // TIMED clock M:SS, BCD (game_fsm)
    wire        mrs, first_scatter;          // MRS. MUNCH mode, its first scatter (game_fsm)
    wire [4:0]  tun_a, tun_b;                // the maze's tunnel rows (game_fsm)
    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(load_level), .maze_sel(maze_sel),
        .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .pellets_left(pellets_left)
    );

    wire        in_maze;
    wire [11:0] maze_rgb;
    maze_renderer u_render (
        .clk(clk), .xl(xl), .maze_sel(maze_sel), .px(px), .py(py), .video_on(video_on),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .in_maze(in_maze), .maze_rgb(maze_rgb)
    );

    // ---- game engine (Role 5) ----
    wire        freeze, respawn, eat_pellet, eat_power;
    wire [1:0]  mode, difficulty;
    wire [2:0]  lives, game_mode, menu_sel;
    wire [4:0]  enemy_eaten, enemy_frightened, enemy_on;
    wire [3:0]  level;
    wire [1:0]  e4_kind;
    wire [2:0]  game_state, sound_cmd;
    wire [15:0] score;
    wire [4:0]  enemy_speed;
    wire [9:0]  player_x;
    wire [8:0]  player_y;
    wire [1:0]  player_dir;
    wire [10:0] power_left;
    wire        anim_frame;
    wire [49:0] enemy_x_all;                 // 10 bits per enemy
    wire [44:0] enemy_y_all;                 //  9 bits per enemy
    wire        bonus_spawn, bonus_eaten, item_on;
    wire [12:0] bonus_points;
    wire [9:0]  item_x;
    wire [8:0]  item_y;
    wire [2:0]  item_kind;
    // SUPER SPECIAL
    wire        super_m, wheel_on, wheel_spin, wheel_busy, wheel_done;
    wire [1:0]  wheel_phase;
    wire [2:0]  wheel_slice, pu_type;
    wire        max_munch, ice, portal_lvl, p_hold, tp_go, swirl_on, aim_on;
    wire [1:0]  tp_spot, swirl_spot, aim_spot;
    wire [3:0]  swirl_phase, portal_open;
    wire        wheel_pix_on;
    wire [11:0] wheel_rgb;

    game_fsm #(
        .READY_FRAMES(READY_FRAMES), .DYING_FRAMES(DYING_FRAMES), .CLEAR_FRAMES(CLEAR_FRAMES),
        .SEC_FRAMES(SEC_FRAMES)
    ) u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(btn_start), .btn_up(btn_up), .btn_down(btn_down), .btn_left(btn_left),
        .btn_pause(btn_pause),
        .eat_pellet(eat_pellet | e_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(player_x), .player_y(player_y),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened),
        .bonus_eaten(bonus_eaten), .bonus_points(bonus_points),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(enemy_eaten), .game_state(game_state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound_cmd),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(enemy_speed), .maze_sel(maze_sel), .power_left(power_left),
        .xl(xl), .e4_kind(e4_kind),
        .timed(timed), .won(won), .time_secs(), .clock_mss(clock_mss),
        .mrs(mrs), .bonus_spawn(bonus_spawn), .first_scatter(first_scatter),
        .tun_a(tun_a), .tun_b(tun_b),
        .eat_addr(waddr_p), .wheel_done(wheel_done), .wheel_slice(wheel_slice),
        .super_m(super_m), .wheel_on(wheel_on), .wheel_phase(wheel_phase),
        .wheel_spin(wheel_spin), .pu_type(pu_type), .max_munch(max_munch), .ice(ice),
        .portal_lvl(portal_lvl), .p_hold(p_hold), .tp_go(tp_go), .tp_spot(tp_spot),
        .swirl_on(swirl_on), .swirl_spot(swirl_spot), .swirl_phase(swirl_phase),
        .portal_open(portal_open), .aim_on(aim_on), .aim_spot(aim_spot)
    );

    // ---- SUPER SPECIAL wheel (drawn on the wheel page, spun by game_fsm) ----
    wheel #(.SPIN_SHIFT(WHEEL_SHIFT)) u_wheel (
        .clk(clk), .frame_tick(frame_tick), .spin(wheel_spin), .px(px), .py(py),
        .px_e(px_e), .py_e(py_e), .busy(wheel_busy), .done(wheel_done), .slice(wheel_slice),
        .pix_on(wheel_pix_on), .pix_rgb(wheel_rgb)
    );

    // ---- MRS. MUNCH bonus item ----
    bonus_item u_bonus (
        .clk(clk), .rst(rst), .en(mrs), .frame_tick(frame_tick), .freeze(freeze),
        .respawn(respawn), .load_level(load_level), .spawn(bonus_spawn), .level(level),
        .maze_sel(maze_sel), .tun_a(tun_a), .tun_b(tun_b), .player_x(player_x), .player_y(player_y),
        .active(item_on), .item_x(item_x), .item_y(), .draw_y(item_y), .kind(item_kind),
        .eaten(bonus_eaten), .points(bonus_points)
    );

    // ---- power-up ending warning: Munch flashes white ----
    wire player_white;
    powerup_flash u_flash (
        .clk(clk), .frame_tick(frame_tick), .en(!freeze), .left(power_left), .white(player_white)
    );

    // ---- player (Role 3) ----
    player_ctrl u_player (
        .clk(clk), .rst(rst), .xl(xl), .frame_tick(frame_tick),
        .freeze(freeze), .respawn(respawn),
        .btn_up(btn_up), .btn_down(btn_down), .btn_left(btn_left), .btn_right(btn_right),
        .no_power(portal_lvl), .hold(p_hold), .tp_go(tp_go), .tp_spot(tp_spot), .magnet(ice),
        .raddr_p(raddr_p), .rdata_p(rdata_p),
        .we(we_p), .waddr(waddr_p), .wdata(wdata_p),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .anim_frame(anim_frame), .eat_pellet(eat_pellet), .eat_power(eat_power),
        .moving()
    );

    // ---- enemies (Role 4) ----
    enemy_ai #(.N(5)) u_enemies (
        .clk(clk), .rst(rst), .xl(xl), .e4_kind(e4_kind), .frame_tick(frame_tick),
        .freeze(freeze | ice), .respawn(respawn),          // Magnetic Ice freezes them
        .mode(mode), .enemy_eaten(enemy_eaten),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .speed(enemy_speed),
        .mrs(mrs), .first_scatter(first_scatter), .tun_a(tun_a), .tun_b(tun_b),
        .max_munch(max_munch), .wr_busy(we_p), .portal_open(portal_open),
        .aim_on(aim_on), .aim_spot(aim_spot),
        .we_e(we_e), .waddr_e(waddr_e), .e_pellet(e_pellet),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened), .enemy_on(enemy_on)
    );

    // ---- picture (Role 2) ----
    wire        sprite_on, sprite_blend;
    wire [11:0] sprite_rgb;
    sprite_engine u_sprites (
        .clk(clk), .xl(xl), .px(px), .py(py),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .player_white(player_white), .anim_frame(anim_frame),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened), .enemy_on(enemy_on), .e4_kind(e4_kind),
        .mrs(mrs), .item_on(item_on), .item_x(item_x), .item_y(item_y), .item_kind(item_kind),
        .ice(ice), .see_through(max_munch), .swirl_on(swirl_on), .swirl_spot(swirl_spot),
        .swirl_phase(swirl_phase), .sprite_blend(sprite_blend),
        .sprite_on(sprite_on), .sprite_rgb(sprite_rgb)
    );

    pixel_mixer u_mixer (
        .clk(clk), .xl(xl), .timed(timed), .won(won), .clock_mss(clock_mss),
        .video_on(video_on), .sprite_on(sprite_on), .in_maze(in_maze),
        .sprite_rgb(sprite_rgb), .maze_rgb(maze_rgb),
        .game_state(game_state), .lives(lives), .px(px), .py(py),
        .score(score), .level(level), .menu_sel(menu_sel),
        .wheel_on(wheel_on), .wheel_stopped(wheel_phase == 2'd2), .wheel_slice(wheel_slice),
        .wheel_pix_on(wheel_pix_on), .wheel_rgb(wheel_rgb), .sprite_blend(sprite_blend),
        .vga_r(VGA_R), .vga_g(VGA_G), .vga_b(VGA_B)
    );

    // the colour comes out 3 clks after px/py, so delay the syncs to match
    reg [2:0] hs_d = 3'b111, vs_d = 3'b111;
    always @(posedge clk) begin
        hs_d   <= {hs_d[1:0], hsync};
        vs_d   <= {vs_d[1:0], vsync};
        VGA_HS <= hs_d[1];
        VGA_VS <= vs_d[1];
    end

    // ---- 7-segment and sound (Role 5) ----
    seven_seg #(.SCAN_BITS(SCAN_BITS)) u_seg (
        .clk(clk), .score(score), .level(level), .lives(lives),
        .timed(timed), .clock_mss(clock_mss),
        .seg(SEG), .dp(DP), .an(AN)
    );

    wire pwm_out;
    audio_pwm #(.CLKS_PER_MS(CLKS_PER_MS)) u_audio (
        .clk(clk), .rst(rst), .sound_cmd(sound_cmd), .pwm_out(pwm_out), .playing()
    );
    assign AUD_PWM = pwm_out ? 1'bz : 1'b0;   // open drain: board pull-up makes the 1
    assign AUD_SD  = 1'b1;                    // audio amplifier on
endmodule
