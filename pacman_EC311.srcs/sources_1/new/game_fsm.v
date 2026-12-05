`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// game_fsm.v  --  menus, game states, collisions, scoring, lives, levels (Role 5)
//
// game_state:
//   0 START        game-mode menu      (up/down choose, center select)
//   1 DIFFICULTY   difficulty menu     (up/down choose, center start, left back)
//   2 READY        maze shown, everything frozen for READY_FRAMES
//   3 PLAYING
//   4 DYING        caught by an enemy: frozen for DYING_FRAMES, then a life is
//                  lost (READY again, or GAME_OVER on the last life)
//   5 LEVEL_CLEAR  all pellets eaten: frozen for CLEAR_FRAMES, then the maze is
//                  reloaded and the level goes up
//   6 GAME_OVER    center goes back to the START menu
//
// Menus: NUM_MODES game modes and NUM_DIFFS difficulties. For now there is one
// of each: mode 0 = STANDARD, difficulty 0 = NORMAL. To add one, raise the
// count here, add its line to the menu screen in tools/gen_assets.tcl and use
// game_mode / difficulty where the rules differ (enemy_speed below is the hook
// for difficulty). menu_sel is the highlighted line, for the screen.
//
// Collisions are checked once per frame, at frame_tick: player and enemy touch
// when |dx| < 8 and |dy| < 8 (dx measured the short way round the tunnel).
// A frightened enemy is eaten (+200, enemy_eaten pulse); any other enemy
// costs a life. Score: +10 pellet, +50 power pellet, saturating at 65535.
//
// Enemy mode: scatter (0) and chase (1) alternate every SCATTER_FRAMES /
// CHASE_FRAMES. A power pellet switches to frightened (2) for FRIGHT_FRAMES,
// FRIGHT_STEP fewer each level, never below FRIGHT_MIN; the scatter/chase
// timer pauses meanwhile.
//
// freeze is high in every state except PLAYING. respawn, load_level,
// enemy_eaten and sound_cmd are one-clk pulses.
// sound_cmd: 1 pellet, 2 power, 3 enemy eaten, 4 death, 5 level clear,
//            6 start jingle, 7 menu click (see audio_pwm.v)
// -----------------------------------------------------------------------------
module game_fsm #(
    parameter [1:0] START_LIVES    = 2'd3,
    parameter       READY_FRAMES   = 120,
    parameter       DYING_FRAMES   = 90,
    parameter       CLEAR_FRAMES   = 150,
    parameter       SCATTER_FRAMES = 420,
    parameter       CHASE_FRAMES   = 1200,
    parameter       FRIGHT_FRAMES  = 360,
    parameter       FRIGHT_STEP    = 30,
    parameter       FRIGHT_MIN     = 120,
    parameter [1:0] NUM_MODES      = 2'd1,
    parameter [1:0] NUM_DIFFS      = 2'd1
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        frame_tick,
    input  wire        btn_start,          // debounced levels
    input  wire        btn_up,
    input  wire        btn_down,
    input  wire        btn_left,
    input  wire        eat_pellet,
    input  wire        eat_power,
    input  wire [9:0]  pellets_left,
    input  wire [8:0]  player_x,
    input  wire [8:0]  player_y,
    input  wire [35:0] enemy_x_all,
    input  wire [35:0] enemy_y_all,
    input  wire [3:0]  enemy_frightened,
    output wire        freeze,
    output reg         respawn = 1'b0,
    output reg         load_level = 1'b0,
    output wire [1:0]  mode,
    output reg  [3:0]  enemy_eaten = 4'd0,
    output reg  [2:0]  game_state = 3'd0,
    output reg  [15:0] score = 16'd0,
    output reg  [1:0]  lives = START_LIVES,
    output reg  [3:0]  level = 4'd1,
    output reg  [2:0]  sound_cmd = 3'd0,
    output reg  [1:0]  game_mode = 2'd0,    // chosen game mode (0 = STANDARD)
    output reg  [1:0]  difficulty = 2'd0,   // chosen difficulty (0 = NORMAL)
    output reg  [1:0]  menu_sel = 2'd0,     // highlighted menu line
    output reg  [4:0]  enemy_speed = 5'd14  // 1/8 px per frame, for enemy_ai
);
    localparam [2:0] ST_START = 3'd0, ST_DIFF = 3'd1, ST_READY = 3'd2, ST_PLAY = 3'd3,
                     ST_DYING = 3'd4, ST_CLEAR = 3'd5, ST_OVER = 3'd6;

    assign freeze = (game_state != ST_PLAY);

    // ---- button presses (rising edges) ----
    reg [3:0] btn_prev = 4'hF;     // starts "held" so nothing fires right after reset
    wire [3:0] btn_now = {btn_start, btn_up, btn_down, btn_left};
    wire [3:0] press = btn_now & ~btn_prev;
    wire p_start = press[3], p_up = press[2], p_down = press[1], p_left = press[0];

    // ---- collisions ----
    function [8:0] dist(input [8:0] a, input [8:0] b, input wrap);
        reg [8:0] d;
        begin
            d = (a > b) ? a - b : b - a;
            dist = (wrap && d > 9'd224) ? 9'd448 - d : d;
        end
    endfunction

    // registered every clk; positions settle long before the next frame_tick
    reg [3:0] touch = 4'd0, touch_scared = 4'd0, touch_deadly = 4'd0;
    reg [3:0] t;
    integer i;
    always @(posedge clk) begin
        for (i = 0; i < 4; i = i + 1)
            t[i] = (dist(player_x, enemy_x_all[9*i +: 9], 1'b1) < 9'd8) &&
                       (dist(player_y, enemy_y_all[9*i +: 9], 1'b0) < 9'd8);
        touch        <= t;
        touch_scared <= t & enemy_frightened;
        touch_deadly <= t & ~enemy_frightened;
    end
    // eat one frightened enemy per frame (lowest number first)
    wire [3:0] eat_one = touch_scared & (~touch_scared + 4'd1);

    // ---- timers ----
    reg [10:0] timer = 11'd0;        // frames in the current state
    reg [10:0] phase_timer = 11'd0;  // scatter/chase
    reg        chase = 1'b0;
    reg [10:0] fright_timer = 11'd0;
    assign mode = (fright_timer != 11'd0) ? 2'd2 : {1'b0, chase};

    wire [10:0] fright_drop = FRIGHT_STEP * (level - 4'd1);
    reg  [10:0] fright_len = FRIGHT_FRAMES;          // registered: only changes with level
    always @(posedge clk)
        fright_len <= (fright_drop + FRIGHT_MIN >= FRIGHT_FRAMES) ? FRIGHT_MIN : FRIGHT_FRAMES - fright_drop;

    // ---- score (saturating) ----
    // the eat pulses are registered first: they come combinationally from the
    // player's tile read, and the extra clk keeps that path short
    reg eat_pellet_r = 1'b0, eat_power_r = 1'b0;
    always @(posedge clk) begin
        eat_pellet_r <= eat_pellet;
        eat_power_r  <= eat_power;
    end
    wire [8:0]  add = (eat_pellet_r ? 9'd10 : 9'd0) + (eat_power_r ? 9'd50 : 9'd0);
    wire [16:0] score_sum = {1'b0, score} + {8'd0, add};

    // difficulty hook: enemy speed per level (NORMAL: 1.75 px/frame on level 1,
    // +1/8 each level, at most 2.25)
    always @(posedge clk) begin
        case (difficulty)
            default: enemy_speed <= (level >= 4'd5) ? 5'd18 : 5'd13 + {1'b0, level};
        endcase
    end

    always @(posedge clk) begin
        btn_prev    <= btn_now;
        respawn     <= 1'b0;
        load_level  <= 1'b0;
        enemy_eaten <= 4'd0;
        sound_cmd   <= 3'd0;

        if (rst) begin
            game_state   <= ST_START;
            menu_sel     <= 2'd0;
            game_mode    <= 2'd0;
            difficulty   <= 2'd0;
            score        <= 16'd0;
            lives        <= START_LIVES;
            level        <= 4'd1;
            fright_timer <= 11'd0;
            phase_timer  <= 11'd0;
            chase        <= 1'b0;
            timer        <= 11'd0;
        end else begin
            case (game_state)
                ST_START: begin
                    if (p_up) begin
                        menu_sel  <= (menu_sel == 2'd0) ? NUM_MODES - 2'd1 : menu_sel - 2'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_down) begin
                        menu_sel  <= (menu_sel == NUM_MODES - 2'd1) ? 2'd0 : menu_sel + 2'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_start) begin
                        game_mode  <= menu_sel;
                        menu_sel   <= difficulty;
                        game_state <= ST_DIFF;
                        sound_cmd  <= 3'd7;
                    end
                end

                ST_DIFF: begin
                    if (p_up) begin
                        menu_sel  <= (menu_sel == 2'd0) ? NUM_DIFFS - 2'd1 : menu_sel - 2'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_down) begin
                        menu_sel  <= (menu_sel == NUM_DIFFS - 2'd1) ? 2'd0 : menu_sel + 2'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_left) begin
                        menu_sel   <= game_mode;
                        game_state <= ST_START;
                        sound_cmd  <= 3'd7;
                    end else if (p_start) begin
                        // new game
                        difficulty   <= menu_sel;
                        score        <= 16'd0;
                        lives        <= START_LIVES;
                        level        <= 4'd1;
                        fright_timer <= 11'd0;
                        phase_timer  <= 11'd0;
                        chase        <= 1'b0;
                        load_level   <= 1'b1;
                        respawn      <= 1'b1;
                        timer        <= 11'd0;
                        game_state   <= ST_READY;
                        sound_cmd    <= 3'd6;
                    end
                end

                ST_READY:
                    if (frame_tick) begin
                        if (timer >= READY_FRAMES - 1) begin
                            timer      <= 11'd0;
                            game_state <= ST_PLAY;
                        end else
                            timer <= timer + 11'd1;
                    end

                ST_PLAY: begin
                    // scoring from the player's eat pulses
                    score <= score_sum[16] ? 16'hFFFF : score_sum[15:0];
                    if (eat_power_r) begin
                        fright_timer <= fright_len;
                        sound_cmd    <= 3'd2;
                    end else if (eat_pellet_r)
                        sound_cmd <= 3'd1;

                    if (frame_tick) begin
                        if (pellets_left == 10'd0) begin
                            timer      <= 11'd0;
                            game_state <= ST_CLEAR;
                            sound_cmd  <= 3'd5;
                        end else if (touch_deadly != 4'd0) begin
                            timer      <= 11'd0;
                            game_state <= ST_DYING;
                            sound_cmd  <= 3'd4;
                        end else begin
                            if (eat_one != 4'd0) begin
                                enemy_eaten <= eat_one;
                                score       <= (score > 16'hFFFF - 16'd200) ? 16'hFFFF : score + 16'd200;
                                sound_cmd   <= 3'd3;
                            end
                            // enemy mode timers
                            if (fright_timer != 11'd0)
                                fright_timer <= fright_timer - 11'd1;
                            else if (phase_timer >= (chase ? CHASE_FRAMES - 1 : SCATTER_FRAMES - 1)) begin
                                phase_timer <= 11'd0;
                                chase       <= ~chase;
                            end else
                                phase_timer <= phase_timer + 11'd1;
                        end
                    end
                end

                ST_DYING:
                    if (frame_tick) begin
                        if (timer >= DYING_FRAMES - 1) begin
                            timer        <= 11'd0;
                            fright_timer <= 11'd0;
                            if (lives <= 2'd1) begin
                                lives      <= 2'd0;
                                game_state <= ST_OVER;
                            end else begin
                                lives       <= lives - 2'd1;
                                phase_timer <= 11'd0;
                                chase       <= 1'b0;
                                respawn     <= 1'b1;
                                game_state  <= ST_READY;
                            end
                        end else
                            timer <= timer + 11'd1;
                    end

                ST_CLEAR:
                    if (frame_tick) begin
                        if (timer >= CLEAR_FRAMES - 1) begin
                            timer        <= 11'd0;
                            fright_timer <= 11'd0;
                            phase_timer  <= 11'd0;
                            chase        <= 1'b0;
                            if (level != 4'd15) level <= level + 4'd1;
                            load_level   <= 1'b1;
                            respawn      <= 1'b1;
                            game_state   <= ST_READY;
                        end else
                            timer <= timer + 11'd1;
                    end

                ST_OVER:
                    if (p_start) begin
                        menu_sel   <= game_mode;
                        game_state <= ST_START;
                        sound_cmd  <= 3'd7;
                    end

                default: game_state <= ST_START;
            endcase
        end
    end
endmodule
