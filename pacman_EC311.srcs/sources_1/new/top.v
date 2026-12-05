`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// top.v  --  Maze Muncher, whole game for the Nexys A7-100T (Role 2 integration)
//
// Controls:
//   BTNC                center: select in the menus, start, restart after GAME OVER
//   BTNU/BTND/BTNL/BTNR steer the player; up/down move through the menus,
//                       left goes back from the difficulty menu
//   CPU_RESET           back to the start menu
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
    parameter CLEAR_FRAMES   = 150
) (
    input  wire       CLK100MHZ,
    input  wire       CPU_RESETN,
    input  wire       BTNC,
    input  wire       BTNU,
    input  wire       BTND,
    input  wire       BTNL,
    input  wire       BTNR,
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
    wire btn_start, btn_up, btn_down, btn_left, btn_right;
    debounce #(.N(5), .CNT_BITS(DEBOUNCE_BITS)) u_debounce (
        .clk(clk),
        .btn_in ({BTNC,      BTNU,   BTND,     BTNL,     BTNR}),
        .btn_out({btn_start, btn_up, btn_down, btn_left, btn_right})
    );

    // ---- VGA timing and maze (Role 1) ----
    wire       pix_en, hsync, vsync, video_on, frame_tick;
    wire [9:0] px, py;
    vga_sync u_sync (
        .clk(clk), .rst(rst), .pix_en(pix_en), .hsync(hsync), .vsync(vsync),
        .video_on(video_on), .px(px), .py(py), .frame_tick(frame_tick)
    );

    wire [9:0] raddr_r, raddr_p, raddr_e, waddr, pellets_left;
    wire [1:0] rdata_r, rdata_p, rdata_e, wdata;
    wire       we, load_level;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(load_level),
        .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .pellets_left(pellets_left)
    );

    wire        in_maze;
    wire [11:0] maze_rgb;
    maze_renderer u_render (
        .px(px), .py(py), .video_on(video_on),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .in_maze(in_maze), .maze_rgb(maze_rgb)
    );

    // ---- game engine (Role 5) ----
    wire        freeze, respawn, eat_pellet, eat_power;
    wire [1:0]  mode, lives, game_mode, difficulty, menu_sel;
    wire [3:0]  enemy_eaten, enemy_frightened, level;
    wire [2:0]  game_state, sound_cmd;
    wire [15:0] score;
    wire [4:0]  enemy_speed;
    wire [8:0]  player_x, player_y;
    wire [1:0]  player_dir;
    wire        anim_frame;
    wire [35:0] enemy_x_all, enemy_y_all;

    game_fsm #(
        .READY_FRAMES(READY_FRAMES), .DYING_FRAMES(DYING_FRAMES), .CLEAR_FRAMES(CLEAR_FRAMES)
    ) u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(btn_start), .btn_up(btn_up), .btn_down(btn_down), .btn_left(btn_left),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(player_x), .player_y(player_y),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(enemy_eaten), .game_state(game_state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound_cmd),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(enemy_speed)
    );

    // ---- player (Role 3) ----
    player_ctrl u_player (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .freeze(freeze), .respawn(respawn),
        .btn_up(btn_up), .btn_down(btn_down), .btn_left(btn_left), .btn_right(btn_right),
        .raddr_p(raddr_p), .rdata_p(rdata_p),
        .we(we), .waddr(waddr), .wdata(wdata),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .anim_frame(anim_frame), .eat_pellet(eat_pellet), .eat_power(eat_power),
        .moving()
    );

    // ---- enemies (Role 4) ----
    enemy_ai #(.N(4)) u_enemies (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .freeze(freeze), .respawn(respawn),
        .mode(mode), .enemy_eaten(enemy_eaten),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .speed(enemy_speed),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened)
    );

    // ---- picture (Role 2) ----
    wire        sprite_on;
    wire [11:0] sprite_rgb;
    sprite_engine u_sprites (
        .clk(clk), .px(px), .py(py),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .anim_frame(anim_frame),
        .enemy_x_all(enemy_x_all), .enemy_y_all(enemy_y_all),
        .enemy_frightened(enemy_frightened),
        .sprite_on(sprite_on), .sprite_rgb(sprite_rgb)
    );

    pixel_mixer u_mixer (
        .clk(clk), .video_on(video_on), .sprite_on(sprite_on), .in_maze(in_maze),
        .sprite_rgb(sprite_rgb), .maze_rgb(maze_rgb),
        .game_state(game_state), .lives(lives), .px(px), .py(py),
        .score(score), .level(level), .menu_sel(menu_sel),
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
        .seg(SEG), .dp(DP), .an(AN)
    );

    wire pwm_out;
    audio_pwm #(.CLKS_PER_MS(CLKS_PER_MS)) u_audio (
        .clk(clk), .rst(rst), .sound_cmd(sound_cmd), .pwm_out(pwm_out), .playing()
    );
    assign AUD_PWM = pwm_out ? 1'bz : 1'b0;   // open drain: board pull-up makes the 1
    assign AUD_SD  = 1'b1;                    // audio amplifier on
endmodule
