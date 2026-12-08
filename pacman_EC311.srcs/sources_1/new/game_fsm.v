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
//   6 GAME_OVER    center goes back to the START menu (TIMED: won = 1 means
//                  every level was cleared, the YOU WIN screen)
//   7 PAUSED       Esc during PLAYING: everything frozen, pause menu
//                  (menu_sel 0 RESUME, 1 QUIT TO MENU; up/down choose,
//                  center select). Esc again also resumes.
//
// Menus: game_mode 0 STANDARD, 1 XL, 2 TIMED, 3 MRS. MUNCH, 4 SUPER SPECIAL.
// Only STANDARD and XL go on to the difficulty menu; the others start at once
// with NORMAL. difficulty 0 EASY, 1 NORMAL, 2 HARDCORE, 3 IMPOSSIBLE:
//   lives       EASY 5, NORMAL 3, HARDCORE 1, IMPOSSIBLE 1
//   power-ups   EASY has 2 more, IMPOSSIBLE none (a different maze slot)
//   frightened  HARDCORE: HC_FRIGHT_CUT frames shorter, never below
//               HC_FRIGHT_MIN (NORMAL: see "Enemy mode" below)
// menu_sel is the highlighted line, for the screen.
//
// maze_sel tells tile_map which maze to load (slots of mazes.mem, see
// tools/gen_maze.py): STANDARD 0 / Easy 1 / Impossible 2, XL 3 / 4 / 5,
// MRS. MUNCH 6..9 = maze A..D, changing every 2 levels; TIMED and SUPER
// SPECIAL use slot 0. It is registered and settles one clk after a new game
// or level starts, which is in time for tile_map's load.
//
// XL: xl = (game_mode == XL) tells the other modules to use the 39-column
// maze. XL has a 5th enemy (enemy 4, only in play when xl is 1) that copies
// the personality e4_kind; e4_kind is drawn at random (0..3) at the start of
// every game and every level.
//
// TIMED (timed = 1): standard maze, NORMAL. A clock (time_secs, seconds)
// counts down during PLAYING, one second per SEC_FRAMES frames, and is frozen
// while a power-up is active. Level L starts with TIMED_START - (L-1) x
// TIMED_STEP seconds (4:00, 3:30, ... 0:30 for levels 1..8). Each enemy eaten
// adds TIMED_BONUS seconds, never above the level's start time + TIMED_EXTRA.
// The clock reaching 0 costs a life and refills the clock; nobody moves and
// the eaten pellets stay eaten (on the last life it goes DYING -> GAME OVER).
// Being caught works as usual and leaves the clock alone. Clearing level
// TIMED_LEVELS ends the game won: GAME_OVER with won = 1 (YOU WIN screen),
// and center goes back to the menu. clock_mss = {minutes, tens, ones} (BCD)
// of the clock, for the HUD and the 7-segment display.
//
// Collisions are checked once per frame, at frame_tick: player and enemy touch
// when |dx| < 8 and |dy| < 8 (dx measured the short way round the tunnel, the
// maze being 448 px wide, or 624 in XL). Enemy 4 only counts in XL.
// A frightened enemy is eaten (+200, enemy_eaten pulse); any other enemy
// costs a life. Score: +10 pellet, +50 power pellet, saturating at 65535.
//
// Enemy mode: scatter (0) and chase (1) alternate every SCATTER_FRAMES /
// CHASE_FRAMES. A power pellet switches to frightened (2) for FRIGHT_FRAMES,
// FRIGHT_STEP fewer each level, never below FRIGHT_MIN; the scatter/chase
// timer pauses meanwhile.
//
// MRS. MUNCH (mrs = 1, follows Ms. Pac-Man's arcade rules): NORMAL, 3 lives,
// mazes A..D (slots 6..9) changing every 2 levels. tun_a / tun_b are the
// current maze's two tunnel rows (both 13 in the other mazes), for
// bonus_item and enemy_ai. Pellets (and power pellets) eaten this level are
// counted; bonus_spawn pulses when the count reaches 64 and 176 (bonus_item
// sends in an item each time). An eaten item (bonus_eaten, with bonus_points)
// is added to the score with sound 3. One extra life when the score first
// reaches EXTRA_LIFE (10,000). first_scatter is high during the first
// scatter period of each level (enemy_ai: enemies 0 and 1 wander at random
// then instead of heading for their corners); it ends at the first switch
// to chase, and a life lost before then does not bring it back.
//
// SUPER SPECIAL (super_m = 1): standard maze, NORMAL, endless levels. Every
// level (new game, level clear; not after a lost life) starts with the
// wheel: READY with wheel_on = 1 holds READY's timer and shows the wheel
// page. wheel_phase 0: center spins it (wheel_spin pulse to wheel.v), 1:
// spinning until wheel_done, 2: stopped; center then sets pu_type to the
// slice under the pointer (wheel_slice), clears wheel_on and READY goes on.
// pu_type (0 NORMAL, 1 MAX MUNCH, 2 MAGNETIC ICE, 3 PORTAL, 4 COMBO) says
// what a power-up does this level. fright_timer times every timed power-up;
// fx says which one is running:
//   NORMAL     as in the other modes (frightened, mode 2)
//   MAX MUNCH  fright_len frames: max_munch = 1 (enemy_ai: enemies eat the
//              small pellets they pass, scored here through eat_pellet;
//              sprite_engine: see-through). Enemies keep their scatter/chase
//              mode (the timer keeps running), cannot hurt or be eaten.
//   ICE        ICE_FRAMES (5 s): ice = 1 (enemies frozen, pen timers too;
//              icy look; player_ctrl's 5 x 5 magnet). No collisions, the
//              scatter/chase timer pauses. A power-up eaten during Ice (by
//              the magnet too) adds ICE_FRAMES, never above 2047 frames.
//   PORTAL     power-ups are never eaten (portal_lvl tells player_ctrl) and
//              the level clears with SUPER_POWERS tiles left. Munch aligned
//              on a power-up spot, armed (he has stepped off a spot since he
//              last landed on one), starts a portal: he waits PORTAL_DELAY
//              frames (p_hold; swirl_on at swirl_spot, swirl_phase counting),
//              then tp_go sends him to the diagonally opposite spot (tp_spot)
//              and the spot he used works for enemies for PORTAL_OPEN frames
//              (portal_open[spot]); aim_spot is the newest such spot (aim_on
//              while it is open), for enemy_ai's chaser/ambusher rule.
//   COMBO      each power-up eaten gets a random type (NORMAL, MAX MUNCH, ICE,
//              PORTAL, rnd) and the spot it was eaten at (eat_addr). If one is
//              running (or waiting) it goes in a 4-deep queue, else it starts.
//              The queue moves on at the first frame with nothing running. A
//              Combo PORTAL waits PORTAL_DELAY like the above, with the swirl
//              at the spot it was eaten at, then sends Munch to the spot
//              diagonal to it (enemies never use it); no +5 s for Ice.
// Spots: 0 (row 3, col 1), 1 (3, 26), 2 (19, 1), 3 (19, 26); the diagonal of
// spot s is ~s. A lost life ends the running power-up, the queue, the portal
// wait and the open portals.
//
// freeze is high in every state except PLAYING, and also at the frame_tick
// on which a life is lost in PLAYING (caught by an enemy, or the TIMED clock
// running out): everything stops at that moment, so nobody takes that
// frame's steps and Munch does not eat the pellet he stands on. respawn,
// load_level, enemy_eaten and sound_cmd are one-clk pulses.
// sound_cmd: 1 pellet, 2 power, 3 enemy eaten, 4 death, 5 level clear,
//            6 start jingle, 7 menu click (see audio_pwm.v)
// -----------------------------------------------------------------------------
module game_fsm #(
    parameter       READY_FRAMES   = 120,
    parameter       DYING_FRAMES   = 90,
    parameter       CLEAR_FRAMES   = 150,
    parameter       SCATTER_FRAMES = 420,
    parameter       CHASE_FRAMES   = 1200,
    parameter       FRIGHT_FRAMES  = 360,
    parameter       FRIGHT_STEP    = 30,
    parameter       FRIGHT_MIN     = 120,
    parameter       HC_FRIGHT_CUT  = 60,     // HARDCORE: 1 s shorter
    parameter       HC_FRIGHT_MIN  = 60,     //           never under 1 s
    parameter [2:0] NUM_MODES      = 3'd5,
    parameter [2:0] NUM_DIFFS      = 3'd4,
    parameter       SEC_FRAMES     = 60,     // TIMED: frames per second
    parameter       TIMED_START    = 240,    // TIMED: level 1 clock (4:00)
    parameter       TIMED_STEP     = 30,     //        30 s less each level
    parameter       TIMED_BONUS    = 10,     //        +10 s per enemy eaten
    parameter       TIMED_EXTRA    = 30,     //        cap = start time + 30 s
    parameter [3:0] TIMED_LEVELS   = 4'd8,   //        levels to win
    parameter [15:0] EXTRA_LIFE    = 16'd10000,  // MRS. MUNCH: extra life at
    parameter [7:0] BONUS_AT1      = 8'd64,  //   bonus items after this many
    parameter [7:0] BONUS_AT2      = 8'd176, //   pellets in a level
    parameter [10:0] ICE_FRAMES    = 11'd300, // SUPER: Magnetic Ice, 5 s (and +5 s)
    parameter [3:0] PORTAL_DELAY   = 4'd15,  // SUPER: Munch waits 0.25 s at a portal
    parameter [7:0] PORTAL_OPEN    = 8'd180, // SUPER: a used portal works for enemies 3 s
    parameter [9:0] SUPER_POWERS   = 10'd4   // SUPER: power-ups in its maze (slot 0)
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        frame_tick,
    input  wire        btn_start,          // debounced levels
    input  wire        btn_up,
    input  wire        btn_down,
    input  wire        btn_left,
    input  wire        btn_pause,          // Esc key (debounced level)
    input  wire        eat_pellet,
    input  wire        eat_power,
    input  wire [9:0]  pellets_left,
    input  wire [9:0]  player_x,
    input  wire [8:0]  player_y,
    input  wire [49:0] enemy_x_all,        // 10 bits per enemy
    input  wire [44:0] enemy_y_all,        //  9 bits per enemy
    input  wire [4:0]  enemy_frightened,
    input  wire        bonus_eaten,        // MRS. MUNCH item eaten (pulse)
    input  wire [12:0] bonus_points,       //   and its value
    input  wire [10:0] eat_addr,           // tile of the player's eat pulses
    input  wire        wheel_done,         // SUPER: the wheel stopped (pulse)
    input  wire [2:0]  wheel_slice,        //   slice under its pointer
    output wire        freeze,
    output reg         respawn = 1'b0,
    output reg         load_level = 1'b0,
    output wire [1:0]  mode,
    output reg  [4:0]  enemy_eaten = 5'd0,
    output reg  [2:0]  game_state = 3'd0,
    output reg  [15:0] score = 16'd0,
    output reg  [2:0]  lives = 3'd3,
    output reg  [3:0]  level = 4'd1,
    output reg  [2:0]  sound_cmd = 3'd0,
    output reg  [2:0]  game_mode = 3'd0,    // chosen game mode (0 = STANDARD)
    output reg  [1:0]  difficulty = 2'd1,   // chosen difficulty (1 = NORMAL)
    output reg  [2:0]  menu_sel = 3'd0,     // highlighted menu line
    output reg  [4:0]  enemy_speed = 5'd14, // 1/8 px per frame, for enemy_ai
    output reg  [3:0]  maze_sel = 4'd0,     // mazes.mem slot, for tile_map
    output wire [10:0] power_left,          // frames of power-up left, for powerup_flash
    output reg         xl = 1'b0,                  // XL mode: 39-column maze, 5 enemies
    output reg  [1:0]  e4_kind = 2'd0,      // XL's 5th enemy copies this enemy
    output reg         timed = 1'b0,               // TIMED mode
    output reg         won = 1'b0,          // TIMED: all levels cleared (with GAME_OVER)
    output reg  [8:0]  time_secs = 9'd0,    // TIMED: clock, seconds
    output reg  [11:0] clock_mss = 12'd0,   // TIMED: clock as {M, S tens, S ones} BCD
    output reg         mrs = 1'b0,                 // MRS. MUNCH mode
    output reg         bonus_spawn = 1'b0,  // MRS. MUNCH: send in a bonus item (pulse)
    output wire        first_scatter,       // MRS. MUNCH: first scatter of the level
    output reg  [4:0]  tun_a = 5'd13,       // tunnel rows of the current maze
    output reg  [4:0]  tun_b = 5'd13,
    output reg         super_m = 1'b0,             // SUPER SPECIAL mode
    output reg         wheel_on = 1'b0,     // SUPER: the wheel screen is up (READY)
    output reg  [1:0]  wheel_phase = 2'd0,  //   0 wait to spin, 1 spinning, 2 stopped
    output reg         wheel_spin = 1'b0,   //   start the wheel (pulse)
    output reg  [2:0]  pu_type = 3'd0,      //   this level's power-up (wheel slice)
    output wire        max_munch,           //   Max Munch running
    output wire        ice,                 //   Magnetic Ice running
    output wire        portal_lvl,          //   PORTAL level: power-ups are portals
    output wire        p_hold,              //   Munch waits at a portal
    output reg         tp_go = 1'b0,        //   send Munch to spot tp_spot (pulse)
    output reg  [1:0]  tp_spot = 2'd0,
    output wire        swirl_on,            //   portal swirl at swirl_spot
    output reg  [1:0]  swirl_spot = 2'd0,
    output wire [3:0]  swirl_phase,         //   frames into the portal wait
    output wire [3:0]  portal_open,         //   spots that work for enemies
    output wire        aim_on,              //   chaser/ambusher may aim for aim_spot
    output reg  [1:0]  aim_spot = 2'd0
);
    localparam [2:0] ST_START = 3'd0, ST_DIFF = 3'd1, ST_READY = 3'd2, ST_PLAY = 3'd3,
                     ST_DYING = 3'd4, ST_CLEAR = 3'd5, ST_OVER = 3'd6, ST_PAUSE = 3'd7;
    localparam [2:0] M_STD = 3'd0, M_XL = 3'd1, M_TIMED = 3'd2, M_MRS = 3'd3, M_SUPER = 3'd4;
    localparam [1:0] D_EASY = 2'd0, D_NORMAL = 2'd1, D_HARD = 2'd2, D_IMP = 2'd3;

    function [2:0] start_lives(input [1:0] d);
        case (d)
            D_EASY:   start_lives = 3'd5;
            D_NORMAL: start_lives = 3'd3;
            default:  start_lives = 3'd1;
        endcase
    endfunction

    // xl / timed / mrs / super_m are registers (for timing), always set in the
    // same clk as game_mode (set_mode), so they never lag it
    task set_mode(input [2:0] m);
        begin
            game_mode <= m;
            xl        <= (m == M_XL);
            timed     <= (m == M_TIMED);
            mrs       <= (m == M_MRS);
            super_m   <= (m == M_SUPER);
        end
    endtask

    wire [15:0] rnd;
    lfsr #(.SEED(16'h3A71)) u_lfsr (.clk(clk), .rst(1'b0), .en(1'b1), .q(rnd));

    // ---- button presses (rising edges) ----
    reg [4:0] btn_prev = 5'h1F;    // starts "held" so nothing fires right after reset
    wire [4:0] btn_now = {btn_pause, btn_start, btn_up, btn_down, btn_left};
    wire [4:0] press = btn_now & ~btn_prev;
    wire p_start = press[3], p_up = press[2], p_down = press[1], p_left = press[0];
    wire p_pause = press[4];

    // ---- collisions ----
    // |a - b|; with w != 0 the short way round a maze w pixels wide
    function [9:0] dist(input [9:0] a, input [9:0] b, input [9:0] w);
        reg [9:0] d;
        begin
            d = (a > b) ? a - b : b - a;
            dist = (w != 10'd0 && d > {1'b0, w[9:1]}) ? w - d : d;
        end
    endfunction

    wire [9:0] maze_w   = xl ? 10'd624 : 10'd448;
    wire [4:0] enemy_on = {xl, 4'b1111};

    // registered every clk, in two steps (distances, then the compare) for
    // timing at 100 MHz; positions settle long before the next frame_tick
    reg [4:0] touch = 5'd0, touch_scared = 5'd0, touch_deadly = 5'd0;
    reg [4:0] t;
    reg [9:0] cdx [0:4];
    reg [9:0] cdy [0:4];
    integer i;
    always @(posedge clk) begin
        for (i = 0; i < 5; i = i + 1) begin
            cdx[i] <= dist(player_x, enemy_x_all[10*i +: 10], maze_w);
            cdy[i] <= dist({1'b0, player_y}, {1'b0, enemy_y_all[9*i +: 9]}, 10'd0);
            t[i] = enemy_on[i] && (cdx[i] < 10'd8) && (cdy[i] < 10'd8);
        end
        touch        <= t;
        touch_scared <= t & enemy_frightened;
        touch_deadly <= t & ~enemy_frightened;
    end
    // eat one frightened enemy per frame (lowest number first)
    wire [4:0] eat_one = touch_scared & (~touch_scared + 5'd1);

    // ---- timers ----
    reg [10:0] timer = 11'd0;        // frames in the current state
    reg [10:0] phase_timer = 11'd0;  // scatter/chase
    reg        chase = 1'b0;
    reg        first_phase = 1'b1;   // no scatter -> chase switch yet this level
    reg [10:0] fright_timer = 11'd0;
    // what fright_timer is timing (SUPER SPECIAL; always FX_FRIGHT elsewhere)
    localparam [1:0] FX_FRIGHT = 2'd0, FX_MAX = 2'd1, FX_ICE = 2'd2, FX_PORTAL = 2'd3;
    localparam [2:0] PU_NORMAL = 3'd0, PU_MAX = 3'd1, PU_ICE = 3'd2, PU_PORTAL = 3'd3,
                     PU_COMBO = 3'd4;
    reg  [1:0] fx = FX_FRIGHT;
    wire       fx_on = (fright_timer != 11'd0);
    assign max_munch  = fx_on && (fx == FX_MAX);
    assign ice        = fx_on && (fx == FX_ICE);
    wire   harmless   = max_munch || ice;              // no collisions at all
    assign mode = (fx_on && fx == FX_FRIGHT) ? 2'd2 : {1'b0, chase};
    assign first_scatter = mrs && first_phase && !chase;
    assign power_left = fright_timer;

    wire [10:0] fright_drop = FRIGHT_STEP * (level - 4'd1);
    wire        hard        = (difficulty == D_HARD);
    wire [10:0] fright_base = hard ? FRIGHT_FRAMES - HC_FRIGHT_CUT : FRIGHT_FRAMES;
    wire [10:0] fright_min  = hard ? HC_FRIGHT_MIN : FRIGHT_MIN;
    reg  [10:0] fright_len = FRIGHT_FRAMES;          // registered: only changes with level
    always @(posedge clk)
        fright_len <= (fright_drop + fright_min >= fright_base) ? fright_min : fright_base - fright_drop;

    // ---- which maze ----
    wire [3:0] level_m1 = level - 4'd1;
    always @(posedge clk) begin
        case (game_mode)
            M_STD:   maze_sel <= (difficulty == D_EASY) ? 4'd1 : (difficulty == D_IMP) ? 4'd2 : 4'd0;
            M_XL:    maze_sel <= (difficulty == D_EASY) ? 4'd4 : (difficulty == D_IMP) ? 4'd5 : 4'd3;
            M_MRS:   maze_sel <= 4'd6 + {2'd0, level_m1[2:1]};
            default: maze_sel <= 4'd0;
        endcase
        // tunnel rows of each maze (tools/gen_maze.py)
        if (game_mode == M_MRS)
            case (level_m1[2:1])
                2'd0: begin tun_a <= 5'd3; tun_b <= 5'd23; end
                2'd1: begin tun_a <= 5'd8; tun_b <= 5'd18; end
                2'd2: begin tun_a <= 5'd2; tun_b <= 5'd19; end
                default: begin tun_a <= 5'd6; tun_b <= 5'd20; end
            endcase
        else begin
            tun_a <= 5'd13; tun_b <= 5'd13;
        end
    end

    // ---- TIMED clock ----
    reg  [5:0] sec_frames = 6'd0;                    // frames into the current second
    reg  [8:0] level_secs = TIMED_START;             // this level's start time

    // freeze: not PLAYING, or a life is lost at this frame_tick (the same
    // conditions as in ST_PLAY below: caught, or the TIMED clock running out)
    wire level_done = (pellets_left == (portal_lvl ? SUPER_POWERS : 10'd0));
    wire caught_now = (touch_deadly != 5'd0) && !harmless;
    wire time_up    = timed && fright_timer == 11'd0 && eat_one == 5'd0 &&
                      sec_frames >= SEC_FRAMES - 1 && time_secs <= 9'd1;
    wire life_lost  = (game_state == ST_PLAY) && frame_tick && !p_pause &&
                      !level_done && (caught_now || time_up);
    assign freeze = (game_state != ST_PLAY) || life_lost;
    always @(posedge clk)
        level_secs <= TIMED_START - TIMED_STEP * {5'd0, level_m1};
    wire [8:0] next_level_secs = TIMED_START - TIMED_STEP * {5'd0, level};   // after a clear
    wire [8:0] secs_cap   = level_secs + TIMED_EXTRA;
    wire [8:0] secs_bonus = (time_secs + TIMED_BONUS > secs_cap) ? secs_cap : time_secs + TIMED_BONUS;

    // seconds -> {minutes, tens, ones}; the clock never goes above 4:30
    function [11:0] to_mss(input [8:0] t);
        reg [3:0] m, tens;
        reg [8:0] r;
        begin
            m = (t >= 9'd240) ? 4'd4 : (t >= 9'd180) ? 4'd3 : (t >= 9'd120) ? 4'd2 :
                (t >= 9'd60)  ? 4'd1 : 4'd0;
            r = t - 9'd60 * m;
            tens = (r >= 9'd50) ? 4'd5 : (r >= 9'd40) ? 4'd4 : (r >= 9'd30) ? 4'd3 :
                   (r >= 9'd20) ? 4'd2 : (r >= 9'd10) ? 4'd1 : 4'd0;
            r = r - 9'd10 * tens;
            to_mss = {m, tens, r[3:0]};
        end
    endfunction
    always @(posedge clk)
        clock_mss <= to_mss(time_secs);

    // ---- score (saturating) ----
    // the eat pulses are registered first: they come combinationally from the
    // player's tile read, and the extra clk keeps that path short
    reg eat_pellet_r = 1'b0, eat_power_r = 1'b0, bonus_r = 1'b0;
    reg [12:0] bonus_pts_r = 13'd0;
    always @(posedge clk) begin
        eat_pellet_r <= eat_pellet;
        eat_power_r  <= eat_power;
        bonus_r      <= bonus_eaten;
        bonus_pts_r  <= bonus_points;
    end
    wire [13:0] add = (eat_pellet_r ? 14'd10 : 14'd0) + (eat_power_r ? 14'd50 : 14'd0) +
                      (bonus_r ? {1'b0, bonus_pts_r} : 14'd0);
    wire [16:0] score_sum = {1'b0, score} + {3'd0, add};

    // MRS. MUNCH: pellets eaten this level (saturates), extra life given
    reg  [7:0] mrs_eaten = 8'd0;
    reg        extra_given = 1'b0;
    wire [7:0] mrs_eaten_n = mrs_eaten + 8'd1;

    // ---- SUPER SPECIAL: portals and the Combo queue ----
    assign portal_lvl = super_m && (pu_type == PU_PORTAL);
    reg [10:0] eat_addr_r = 11'd0;                    // with eat_power_r
    always @(posedge clk) eat_addr_r <= eat_addr;
    // power-up spot of a tile address {row, col} (only right for a spot)
    function [1:0] spot_of(input [10:0] a);
        spot_of = {a[10:6] == 5'd19, a[5:0] == 6'd26};
    endfunction
    // Munch aligned exactly on a spot, and which one
    wire       at_spot = (player_x == 10'd16 || player_x == 10'd416) &&
                         (player_y == 9'd48  || player_y == 9'd304);
    wire [1:0] at_id   = {player_y == 9'd304, player_x == 10'd416};

    reg       pt_busy = 1'b0;          // a portal wait is running
    reg [3:0] pt_cnt  = 4'd0;          // frames into it
    reg       pt_win  = 1'b0;          // PORTAL level: open the used spot for enemies
    reg       armed   = 1'b1;          // PORTAL level: stepped off since landing
    reg [7:0] popen [0:3];             // frames each spot still works for enemies
    assign p_hold      = pt_busy;
    assign swirl_on    = pt_busy;
    assign swirl_phase = pt_cnt;
    genvar gs;
    generate
        for (gs = 0; gs < 4; gs = gs + 1) begin : g_popen
            assign portal_open[gs] = (popen[gs] != 8'd0);
        end
    endgenerate
    assign aim_on = portal_open[aim_spot];

    reg [1:0] q_type [0:3];            // Combo queue: type (FX_*) and spot
    reg [1:0] q_spot [0:3];
    reg [2:0] q_n = 3'd0;
    integer qi;
    initial begin
        for (qi = 0; qi < 4; qi = qi + 1) begin
            popen[qi] = 8'd0; q_type[qi] = 2'd0; q_spot[qi] = 2'd0;
        end
    end

    // start power-up type t (FX_*), eaten at spot s
    task activate(input [1:0] t, input [1:0] s);
        begin
            case (t)
                FX_FRIGHT: begin fx <= FX_FRIGHT; fright_timer <= fright_len; end
                FX_MAX:    begin fx <= FX_MAX;    fright_timer <= fright_len; end
                FX_ICE:    begin fx <= FX_ICE;    fright_timer <= ICE_FRAMES; end
                default: begin                     // Combo portal
                    pt_busy    <= 1'b1;
                    pt_cnt     <= 4'd0;
                    pt_win     <= 1'b0;
                    swirl_spot <= s;
                end
            endcase
        end
    endtask

    // end every SUPER SPECIAL effect (lost life, new level, new game)
    task super_reset;
        begin
            fx       <= FX_FRIGHT;
            pt_busy  <= 1'b0;
            pt_cnt   <= 4'd0;
            armed    <= 1'b1;
            q_n      <= 3'd0;
            for (qi = 0; qi < 4; qi = qi + 1) popen[qi] <= 8'd0;
        end
    endtask

    // difficulty hook: enemy speed per level (NORMAL: 1.75 px/frame on level 1,
    // +1/8 each level, at most 2.25)
    always @(posedge clk) begin
        case (difficulty)
            default: enemy_speed <= (level >= 4'd5) ? 5'd18 : 5'd13 + {1'b0, level};
        endcase
    end

    // start a new game in mode m with difficulty d (used by both menus)
    task new_game(input [2:0] m, input [1:0] d);
        begin
            set_mode(m);
            difficulty   <= d;
            score        <= 16'd0;
            lives        <= start_lives(d);
            level        <= 4'd1;
            fright_timer <= 11'd0;
            phase_timer  <= 11'd0;
            chase        <= 1'b0;
            load_level   <= 1'b1;
            respawn      <= 1'b1;
            e4_kind      <= rnd[1:0];
            won          <= 1'b0;
            first_phase  <= 1'b1;
            mrs_eaten    <= 8'd0;
            extra_given  <= 1'b0;
            time_secs    <= TIMED_START;
            sec_frames   <= 6'd0;
            timer        <= 11'd0;
            pu_type      <= PU_NORMAL;
            wheel_on     <= (m == M_SUPER);
            wheel_phase  <= 2'd0;
            super_reset;
            game_state   <= ST_READY;
            sound_cmd    <= 3'd6;
        end
    endtask

    always @(posedge clk) begin
        btn_prev    <= btn_now;
        respawn     <= 1'b0;
        load_level  <= 1'b0;
        enemy_eaten <= 5'd0;
        sound_cmd   <= 3'd0;
        bonus_spawn <= 1'b0;
        wheel_spin  <= 1'b0;
        tp_go       <= 1'b0;

        if (rst) begin
            game_state   <= ST_START;
            menu_sel     <= 3'd0;
            set_mode(M_STD);
            difficulty   <= D_NORMAL;
            score        <= 16'd0;
            lives        <= 3'd3;
            level        <= 4'd1;
            fright_timer <= 11'd0;
            phase_timer  <= 11'd0;
            chase        <= 1'b0;
            timer        <= 11'd0;
            won          <= 1'b0;
            first_phase  <= 1'b1;
            mrs_eaten    <= 8'd0;
            extra_given  <= 1'b0;
            wheel_on     <= 1'b0;
            wheel_phase  <= 2'd0;
            pu_type      <= PU_NORMAL;
            super_reset;
        end else begin
            case (game_state)
                ST_START: begin
                    if (p_up) begin
                        menu_sel  <= (menu_sel == 3'd0) ? NUM_MODES - 3'd1 : menu_sel - 3'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_down) begin
                        menu_sel  <= (menu_sel == NUM_MODES - 3'd1) ? 3'd0 : menu_sel + 3'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_start) begin
                        if (menu_sel == M_STD || menu_sel == M_XL) begin
                            set_mode(menu_sel);
                            menu_sel   <= {1'b0, difficulty};
                            game_state <= ST_DIFF;
                            sound_cmd  <= 3'd7;
                        end else
                            new_game(menu_sel, D_NORMAL);   // no difficulty menu
                    end
                end

                ST_DIFF: begin
                    if (p_up) begin
                        menu_sel  <= (menu_sel == 3'd0) ? NUM_DIFFS - 3'd1 : menu_sel - 3'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_down) begin
                        menu_sel  <= (menu_sel == NUM_DIFFS - 3'd1) ? 3'd0 : menu_sel + 3'd1;
                        sound_cmd <= 3'd7;
                    end else if (p_left) begin
                        menu_sel   <= game_mode;
                        game_state <= ST_START;
                        sound_cmd  <= 3'd7;
                    end else if (p_start)
                        new_game(game_mode, menu_sel[1:0]);
                end

                ST_READY:
                    if (wheel_on) begin
                        // SUPER SPECIAL wheel: spin, wait for it, then start
                        case (wheel_phase)
                            2'd0: if (p_start) begin
                                      wheel_spin  <= 1'b1;
                                      wheel_phase <= 2'd1;
                                      sound_cmd   <= 3'd7;
                                  end
                            2'd1: if (wheel_done) wheel_phase <= 2'd2;
                            default: if (p_start) begin
                                      pu_type     <= wheel_slice;
                                      wheel_on    <= 1'b0;
                                      wheel_phase <= 2'd0;
                                      timer       <= 11'd0;
                                      sound_cmd   <= 3'd7;
                                  end
                        endcase
                    end else if (frame_tick) begin
                        if (timer >= READY_FRAMES - 1) begin
                            timer      <= 11'd0;
                            game_state <= ST_PLAY;
                        end else
                            timer <= timer + 11'd1;
                    end

                ST_PLAY: begin
                    if (p_pause) begin
                        menu_sel   <= 3'd0;              // RESUME
                        game_state <= ST_PAUSE;
                        sound_cmd  <= 3'd7;
                    end else if (frame_tick) begin
                        if (level_done) begin
                            timer      <= 11'd0;
                            game_state <= ST_CLEAR;
                            sound_cmd  <= 3'd5;
                        end else if (caught_now) begin
                            timer      <= 11'd0;
                            pt_busy    <= 1'b0;
                            game_state <= ST_DYING;
                            sound_cmd  <= 3'd4;
                        end else begin
                            if (eat_one != 5'd0) begin
                                enemy_eaten <= eat_one;
                                score       <= (score > 16'hFFFF - 16'd200) ? 16'hFFFF : score + 16'd200;
                                sound_cmd   <= 3'd3;
                                if (timed) time_secs <= secs_bonus;
                            end else if (timed && fright_timer == 11'd0) begin
                                // TIMED clock (frozen during a power-up)
                                if (sec_frames >= SEC_FRAMES - 1) begin
                                    sec_frames <= 6'd0;
                                    if (time_secs <= 9'd1) begin
                                        // time up: a life, a full clock, play on
                                        time_secs <= level_secs;
                                        sound_cmd <= 3'd4;
                                        if (lives <= 3'd1) begin
                                            time_secs  <= 9'd0;
                                            timer      <= 11'd0;
                                            game_state <= ST_DYING;
                                        end else
                                            lives <= lives - 3'd1;
                                    end else
                                        time_secs <= time_secs - 9'd1;
                                end else
                                    sec_frames <= sec_frames + 6'd1;
                            end
                            // enemy mode timers (scatter/chase keeps going
                            // during Max Munch, pauses for the others)
                            if (fx_on)
                                fright_timer <= fright_timer - 11'd1;
                            if (!fx_on || fx == FX_MAX) begin
                                if (phase_timer >= (chase ? CHASE_FRAMES - 1 : SCATTER_FRAMES - 1)) begin
                                    phase_timer <= 11'd0;
                                    chase       <= ~chase;
                                    first_phase <= 1'b0;
                                end else
                                    phase_timer <= phase_timer + 11'd1;
                            end
                            // SUPER SPECIAL: portal wait, open portals, Combo queue
                            for (qi = 0; qi < 4; qi = qi + 1)
                                if (popen[qi] != 8'd0) popen[qi] <= popen[qi] - 8'd1;
                            if (pt_busy) begin
                                if (pt_cnt >= PORTAL_DELAY - 4'd1) begin
                                    pt_busy <= 1'b0;
                                    tp_go   <= 1'b1;
                                    tp_spot <= ~swirl_spot;
                                    if (pt_win) begin
                                        popen[swirl_spot] <= PORTAL_OPEN;
                                        aim_spot          <= swirl_spot;
                                    end
                                end else
                                    pt_cnt <= pt_cnt + 4'd1;
                            end else if (!fx_on && q_n != 3'd0 && !eat_power_r) begin
                                activate(q_type[0], q_spot[0]);
                                for (qi = 0; qi < 3; qi = qi + 1) begin
                                    q_type[qi] <= q_type[qi + 1];
                                    q_spot[qi] <= q_spot[qi + 1];
                                end
                                q_n <= q_n - 3'd1;
                            end
                        end
                    end else if (mrs && !extra_given && score >= EXTRA_LIFE) begin
                        // MRS. MUNCH: one extra life at 10,000
                        extra_given <= 1'b1;
                        if (lives != 3'd7) lives <= lives + 3'd1;
                        sound_cmd   <= 3'd6;
                    end
                    // PORTAL level: checked every clk, so Munch is held before
                    // his next one-pixel step off the spot
                    if (portal_lvl && !p_pause) begin
                        if (!at_spot)
                            armed <= 1'b1;
                        else if (armed && !pt_busy) begin
                            pt_busy    <= 1'b1;
                            pt_cnt     <= 4'd0;
                            pt_win     <= 1'b1;
                            swirl_spot <= at_id;
                            armed      <= 1'b0;
                        end
                    end
                end

                ST_DYING:
                    if (frame_tick) begin
                        if (timer >= DYING_FRAMES - 1) begin
                            timer        <= 11'd0;
                            fright_timer <= 11'd0;
                            super_reset;
                            if (lives <= 3'd1) begin
                                lives      <= 3'd0;
                                game_state <= ST_OVER;
                            end else begin
                                lives       <= lives - 3'd1;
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
                            super_reset;
                            wheel_on     <= super_m;          // SUPER: a new wheel
                            wheel_phase  <= 2'd0;
                            phase_timer  <= 11'd0;
                            chase        <= 1'b0;
                            if (timed && level >= TIMED_LEVELS) begin
                                won        <= 1'b1;          // TIMED: all levels done
                                game_state <= ST_OVER;
                            end else begin
                                if (level != 4'd15) level <= level + 4'd1;
                                e4_kind      <= rnd[1:0];
                                first_phase  <= 1'b1;
                                mrs_eaten    <= 8'd0;
                                if (timed) time_secs <= next_level_secs;
                                sec_frames   <= 6'd0;
                                load_level   <= 1'b1;
                                respawn      <= 1'b1;
                                game_state   <= ST_READY;
                            end
                        end else
                            timer <= timer + 11'd1;
                    end

                ST_PAUSE:
                    if (p_pause || (p_start && menu_sel == 3'd0)) begin
                        game_state <= ST_PLAY;
                        sound_cmd  <= 3'd7;
                    end else if (p_start) begin           // QUIT TO MENU
                        fright_timer <= 11'd0;
                        super_reset;
                        menu_sel     <= game_mode;
                        game_state   <= ST_START;
                        sound_cmd    <= 3'd7;
                    end else if (p_up || p_down) begin
                        menu_sel  <= {2'b00, ~menu_sel[0]};
                        sound_cmd <= 3'd7;
                    end

                ST_OVER:
                    if (p_start) begin
                        menu_sel   <= game_mode;
                        game_state <= ST_START;
                        sound_cmd  <= 3'd7;
                    end

                default: game_state <= ST_START;
            endcase

            // scoring from the player's eat pulses. Also while PAUSED: the
            // player may still finish a frame it started just before Esc.
            if (game_state == ST_PLAY || game_state == ST_PAUSE) begin
                if (eat_pellet_r || eat_power_r || bonus_r)
                    score <= score_sum[16] ? 16'hFFFF : score_sum[15:0];
                if (eat_power_r) begin
                    sound_cmd <= 3'd2;
                    if (!super_m || pu_type == PU_NORMAL) begin
                        fx           <= FX_FRIGHT;
                        fright_timer <= fright_len;
                    end else if (pu_type == PU_MAX) begin
                        fx           <= FX_MAX;
                        fright_timer <= fright_len;
                    end else if (pu_type == PU_ICE) begin
                        fx           <= FX_ICE;
                        fright_timer <= !ice ? ICE_FRAMES :                     // +5 s
                                        (fright_timer > 11'd2047 - ICE_FRAMES) ? 11'd2047 :
                                        fright_timer + ICE_FRAMES;
                    end else if (pu_type == PU_COMBO) begin
                        // a random type; queued if one is running or waiting
                        if (fx_on || pt_busy || q_n != 3'd0) begin
                            if (q_n != 3'd4) begin
                                q_type[q_n[1:0]] <= rnd[1:0];
                                q_spot[q_n[1:0]] <= spot_of(eat_addr_r);
                                q_n              <= q_n + 3'd1;
                            end
                        end else
                            activate(rnd[1:0], spot_of(eat_addr_r));
                    end
                    // (PORTAL: power-ups are never eaten)
                end else if (eat_pellet_r)
                    sound_cmd <= 3'd1;
                else if (bonus_r)
                    sound_cmd <= 3'd3;
                // MRS. MUNCH: bonus items after 64 and 176 pellets
                if (mrs && (eat_pellet_r || eat_power_r) && mrs_eaten != 8'hFF) begin
                    mrs_eaten <= mrs_eaten_n;
                    if (mrs_eaten_n == BONUS_AT1 || mrs_eaten_n == BONUS_AT2)
                        bonus_spawn <= 1'b1;
                end
            end
        end
    end
endmodule
