`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// enemy_ai.v  --  N enemies that chase the player through the maze (Role 4)
//
// Positions use the shared spec (10-bit x, 9-bit y inside the maze, aligned
// when x[3:0] == 0 && y[3:0] == 0). enemy_x_all packs enemy i in bits
// [10*i +: 10], enemy_y_all in [9*i +: 9]. Directions: 0 up, 1 right, 2 down,
// 3 left.
//
// xl picks the maze: 0 = standard (28 columns), 1 = XL (39 columns). It sets
// the pen, start tiles, corners and the tunnel wrap. Enemy 4 (the 5th, when
// N = 5) only plays in XL: enemy_on[4] = xl, and in the standard maze it is
// never moved or released. It copies the personality e4_kind (0..3, picked
// by game_fsm each level), including that enemy's scatter corner.
//
// Path finding, at every tile alignment:
//   Each direction except straight back is checked in turn through the single
//   tile read port (raddr_e / rdata_e). Walls are skipped, and so is the pen
//   door when moving down (enemies leave the pen but never walk back in).
//   The enemy takes the open neighbour tile closest to its target tile,
//   distance = |dcol| + |drow|; on a tie it keeps going straight. A dead end
//   (no other way) turns it around. About one decision in 8 (from the LFSR)
//   takes a random open direction instead: pure greedy chasing can circle a
//   block forever when the target is on the far side of the pen, and the
//   random step always breaks such a loop.
//
// Targets (the "personalities"):
//   enemy 0  the player's tile
//   enemy 1  4 tiles ahead of the player, in player_dir
//   enemy 2  a random tile from lfsr.v, re-drawn every 128 frames
//   enemy 3  the player when more than 8 tiles away, else its home corner
//   enemy 4  the same as enemy e4_kind
//   mode 0 (scatter): every enemy heads for its own corner instead
//   mode 2 (frightened): frightened enemies take a random open direction and
//   move at half speed. An enemy inside the pen always heads for the door.
//
// MRS. MUNCH (mrs = 1) adds two Ms. Pac-Man rules:
//   * while first_scatter is high (the first scatter period of a level),
//     enemies 0 and 1 take a random open direction at every tile instead of
//     heading for their corners;
//   * an enemy on a tunnel mouth tile (row tun_a or tun_b, first or last
//     column, where the tunnel wraps) moves at half speed.
//
// SUPER SPECIAL (game_fsm drives these; all 0 in the other modes):
//   * max_munch: at every tile an enemy reaches, a small pellet there is
//     eaten (written 00 through we_e / waddr_e, e_pellet pulses, game_fsm
//     scores it). Power-ups are left alone. tile_map has one write port, the
//     player's: while wr_busy (the player writes this clk) the enemy waits.
//   * portal_open[s]: power-up spot s (0 row 3 col 1, 1 row 3 col 26,
//     2 row 19 col 1, 3 row 19 col 26) works for enemies: one reaching it
//     jumps to the diagonal spot ~s, going the same way, and is not sent back
//     until it has reached another tile.
//   * aim_on: the chaser and the ambusher (personalities 0 and 1) head for
//     spot aim_spot instead of their usual target when it is closer to them
//     (|dcol| + |drow|) than the player is.
//   (Magnetic Ice freezes the enemies through freeze, in top.v.)
//
// Pen: enemy 0 starts just above the door; enemies 1..4 start inside and are
// released RELEASE1/2/3/4 frames after a respawn. enemy_eaten[i] sends enemy i
// straight back into the pen; it stops being frightened and comes out again.
//
// speed is in 1/8 pixel per frame (game_fsm raises it each level). Like the
// player, an enemy takes whole one-pixel steps and decides only when aligned.
// All N enemies are updated one after another right after frame_tick; that
// takes a few hundred clks out of the ~1.6 million in a frame.
// -----------------------------------------------------------------------------
module enemy_ai #(
    parameter N        = 5,
    parameter RELEASE1 = 60,     // frames after respawn before each enemy
    parameter RELEASE2 = 240,    // leaves the pen (enemy 0 starts outside)
    parameter RELEASE3 = 420,
    parameter RELEASE4 = 600     // XL's 5th enemy
) (
    input  wire           clk,
    input  wire           rst,
    input  wire           xl,
    input  wire [1:0]     e4_kind,           // enemy 4's personality
    input  wire           frame_tick,
    input  wire           freeze,
    input  wire           respawn,
    input  wire [1:0]     mode,              // 0 scatter, 1 chase, 2 frightened
    input  wire [N-1:0]   enemy_eaten,
    input  wire [9:0]     player_x,
    input  wire [8:0]     player_y,
    input  wire [1:0]     player_dir,
    input  wire [4:0]     speed,             // 1/8 px per frame
    input  wire           mrs,               // MRS. MUNCH rules (see above)
    input  wire           first_scatter,
    input  wire [4:0]     tun_a,             // the maze's tunnel rows
    input  wire [4:0]     tun_b,
    input  wire           max_munch,         // SUPER (see above)
    input  wire           wr_busy,
    input  wire [3:0]     portal_open,
    input  wire           aim_on,
    input  wire [1:0]     aim_spot,
    output wire           we_e,
    output wire [10:0]    waddr_e,
    output wire           e_pellet,
    output reg  [10:0]    raddr_e,
    input  wire [1:0]     rdata_e,
    output wire [10*N-1:0] enemy_x_all,
    output wire [9*N-1:0] enemy_y_all,
    output wire [N-1:0]   enemy_frightened,
    output wire [N-1:0]   enemy_on           // enemy i is in play
);
    localparam [1:0] UP = 2'd0, RIGHT = 2'd1, DOWN = 2'd2, LEFT = 2'd3;
    localparam [1:0] T_WALL = 2'd1;
    wire [9:0] X_MAX  = xl ? 10'd623 : 10'd447;
    wire [5:0] LAST_C = xl ? 6'd38   : 6'd27;     // last column

    // maze landmarks (see tools/gen_maze.py). Rows are the same in both mazes.
    localparam [4:0] PEN_ROW0 = 5'd11, PEN_ROW1 = 5'd14,   // pen box, walls included
                     DOOR_ROW = 5'd11,
                     EXIT_ROW = 5'd10,                      // tile just above the door
                     HOME_ROW = 5'd12;                      // where eaten enemies go
    wire [5:0] PEN_COL0  = xl ? 6'd15 : 6'd9;
    wire [5:0] PEN_COL1  = xl ? 6'd23 : 6'd18;
    wire [5:0] DOOR_COL0 = xl ? 6'd19 : 6'd13;
    wire [5:0] DOOR_COL1 = xl ? 6'd19 : 6'd14;
    wire [5:0] EXIT_COL  = xl ? 6'd19 : 6'd13;
    wire [5:0] HOME_COL  = EXIT_COL;

    // per-enemy start tile (standard / XL)
    //   standard  e0 (10,13)  e1 (12,13)  e2 (12,11)  e3 (12,16)  e4 (12,13) unused
    //   XL        e0 (10,19)  e1 (12,19)  e2 (12,17)  e3 (12,21)  e4 (13,19)
    function [5:0] start_col(input integer i, input x);
        case (i) 0, 1, 4: start_col = x ? 6'd19 : 6'd13;
                 2:       start_col = x ? 6'd17 : 6'd11;
                 default: start_col = x ? 6'd21 : 6'd16; endcase
    endfunction
    function [4:0] start_row(input integer i, input x);
        start_row = (i == 0) ? 5'd10 : (i == 4 && x) ? 5'd13 : 5'd12;
    endfunction
    function [1:0] start_dir(input integer i);
        start_dir = (i == 0) ? LEFT : UP;
    endfunction
    function [10:0] corner(input [1:0] kind, input [5:0] last);   // {row, col}
        case (kind) 2'd0: corner = {5'd0, last};  2'd1: corner = {5'd0, 6'd0};
                    2'd2: corner = {5'd27, last}; default: corner = {5'd27, 6'd0}; endcase
    endfunction
    function [9:0] release_at(input integer i);
        case (i) 0: release_at = 10'd0;    1: release_at = RELEASE1;
                 2: release_at = RELEASE2; 3: release_at = RELEASE3;
                 default: release_at = RELEASE4; endcase
    endfunction

    function [10:0] next_tile(input [4:0] r, input [5:0] c, input [1:0] d, input [5:0] last);
        case (d)
            UP:    next_tile = {r - 5'd1, c};
            DOWN:  next_tile = {r + 5'd1, c};
            LEFT:  next_tile = {r, (c == 6'd0) ? last : c - 6'd1};
            default: next_tile = {r, (c == last) ? 6'd0 : c + 6'd1};
        endcase
    endfunction

    function [6:0] absdiff(input [6:0] a, input [6:0] b);
        absdiff = (a > b) ? a - b : b - a;
    endfunction

    // enemies in play: 0..3 always, 4 and up only in XL
    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : g_on
            assign enemy_on[g] = (g < 4) ? 1'b1 : xl;
        end
    endgenerate
    wire [7:0] last_enemy = xl ? N - 1 : ((N < 4) ? N - 1 : 3);

    // ---- per-enemy state ----
    reg [9:0] ex   [0:N-1];
    reg [8:0] ey   [0:N-1];
    reg [1:0] edir [0:N-1];
    reg [2:0] acc  [0:N-1];
    reg [N-1:0] released = {N{1'b0}};
    reg [N-1:0] not_scared = {N{1'b0}};   // eaten during this frightened time

    integer j;
    initial begin
        for (j = 0; j < N; j = j + 1) begin
            ex[j] = {start_col(j, 1'b0), 4'd0};
            ey[j] = {start_row(j, 1'b0), 4'd0};
            edir[j] = start_dir(j);
            acc[j] = 3'd0;
        end
    end

    generate
        for (g = 0; g < N; g = g + 1) begin : g_out
            assign enemy_x_all[10*g +: 10] = ex[g];
            assign enemy_y_all[9*g +: 9] = ey[g];
            assign enemy_frightened[g]   = (mode == 2'd2) && !not_scared[g];
        end
    endgenerate

    // ---- random numbers ----
    wire [15:0] rnd;
    lfsr #(.SEED(16'hB5E3)) u_lfsr (.clk(clk), .rst(1'b0), .en(1'b1), .q(rnd));

    reg [5:0] rand_col = 6'd1;                       // enemy 2's target
    reg [4:0] rand_row = 5'd1;
    reg [9:0] frames = 10'd0;                        // since respawn (saturates)

    // ---- the enemy being updated ----
    localparam [3:0] S_IDLE = 4'd0, S_START = 4'd1, S_ALIGN = 4'd2,
                     S_CHECK = 4'd3, S_DECIDE = 4'd4, S_MOVE = 4'd5, S_NEXT = 4'd6,
                     S_ADDR = 4'd7, S_EATA = 4'd8, S_EATW = 4'd9,
                     S_AIM = 4'd10, S_DIST = 4'd11;
    reg [3:0] state = S_IDLE;
    reg       eat_done = 1'b0;                       // this tile's pellet checked
    reg [N-1:0] tp_lock = {N{1'b0}};                 // just came out of a portal
    reg [7:0] cur = 8'd0;                            // enemy index
    reg [2:0] steps = 3'd0;
    reg [1:0] k = 2'd0;                              // candidate number
    reg [1:0] rnd_off = 2'd0;
    reg [5:0] tcol = 6'd0;                           // target tile
    reg [4:0] trow = 5'd0;
    reg       use_random = 1'b0;
    reg [6:0] best_dist = 7'd127;
    reg [1:0] best_dir = 2'd0;
    reg       found = 1'b0;
    reg [1:0] cand_r = 2'd0;                         // direction whose tile is in raddr_e

    wire [9:0] cx = ex[cur];
    wire [8:0] cy = ey[cur];
    wire [1:0] cd = edir[cur];
    wire [5:0] ccol = cx[9:4];
    wire [4:0] crow = cy[8:4];
    wire c_aligned = (cx[3:0] == 4'd0) && (cy[3:0] == 4'd0);
    wire c_scared  = enemy_frightened[cur];
    wire c_in_pen  = (crow >= PEN_ROW0) && (crow <= PEN_ROW1) &&
                     (ccol >= PEN_COL0) && (ccol <= PEN_COL1);

    // candidate direction k (frightened: start at a random one). Its tile
    // address is registered in S_ADDR, its distance to the target in S_DIST,
    // and the tile is judged in S_CHECK, so the tile_map read, the distance
    // and the compare each get a whole clk (timing at 100 MHz).
    wire [1:0] cand = k + (use_random ? rnd_off : 2'd0);
    initial raddr_e = 11'd0;
    wire [4:0] n_row = raddr_e[10:6];
    wire [5:0] n_col = raddr_e[5:0];
    wire n_door  = (n_row == DOOR_ROW) && (n_col >= DOOR_COL0) && (n_col <= DOOR_COL1);
    wire n_open  = (rdata_e != T_WALL) && !(n_door && cand_r == DOWN);
    wire n_back  = (cand_r == (cd ^ 2'd2));
    // (|dcol| up to 38 + |drow| up to 27 needs 7 bits)
    wire [6:0] n_dist = absdiff({1'b0, n_col}, {1'b0, tcol}) +
                        absdiff({2'b0, n_row}, {2'b0, trow});
    reg  [6:0] n_dist_r = 7'd0;                      // n_dist, one clk later

    // the player, as tiles
    wire [5:0] pcol = player_x[9:4];
    wire [4:0] prow = player_y[8:4];
    // 4 tiles ahead of the player, clamped to the board
    wire [5:0] ahead_col = (player_dir == RIGHT) ? ((pcol + 6'd4 > LAST_C) ? LAST_C : pcol + 6'd4) :
                           (player_dir == LEFT)  ? ((pcol < 6'd4) ? 6'd0 : pcol - 6'd4) : pcol;
    wire [4:0] ahead_row = (player_dir == DOWN)  ? ((prow > 5'd23) ? 5'd27 : prow + 5'd4) :
                           (player_dir == UP)    ? ((prow < 5'd4)  ? 5'd0  : prow - 5'd4) : prow;
    wire [6:0] dist_to_player = absdiff({1'b0, ccol}, {1'b0, pcol}) +
                                absdiff({2'b0, crow}, {2'b0, prow});

    // speed for this enemy: half when frightened (or, in MRS. MUNCH, in a
    // tunnel mouth), none while waiting in the pen
    wire c_tunnel = mrs && (crow == tun_a || crow == tun_b) && (ccol == 6'd0 || ccol == LAST_C);
    wire [4:0] c_speed = !released[cur] ? 5'd0 :
                         (c_scared || c_tunnel) ? {1'b0, speed[4:1]} : speed;
    wire [5:0] c_acc_sum = {3'd0, acc[cur]} + {1'b0, c_speed};

    // personality of the enemy being updated (enemy 4 borrows e4_kind's)
    wire [1:0]  c_kind    = (cur >= 8'd4) ? e4_kind : cur[1:0];
    wire [10:0] my_corner = corner(c_kind, LAST_C);

    // SUPER SPECIAL: power-up spots, pellet eating
    wire       c_on_spot = (crow == 5'd3 || crow == 5'd19) && (ccol == 6'd1 || ccol == 6'd26);
    wire [1:0] c_spot    = {crow == 5'd19, ccol == 6'd26};
    wire [1:0] to_spot   = ~c_spot;
    wire [5:0] aim_col   = aim_spot[0] ? 6'd26 : 6'd1;
    wire [4:0] aim_row   = aim_spot[1] ? 5'd19 : 5'd3;
    wire [6:0] dist_to_aim = absdiff({1'b0, ccol}, {1'b0, aim_col}) +
                             absdiff({2'b0, crow}, {2'b0, aim_row});
    // the distances, one clk later: S_AIM (always right after S_ALIGN, same
    // enemy and place) uses these registered copies (timing at 100 MHz)
    reg  [6:0] d_player_r = 7'd0, d_aim_r = 7'd0;
    always @(posedge clk) begin
        d_player_r <= dist_to_player;
        d_aim_r    <= dist_to_aim;
        n_dist_r   <= n_dist;
    end
    assign we_e     = (state == S_EATW) && (rdata_e == 2'd2) && !wr_busy;
    assign waddr_e  = raddr_e;
    assign e_pellet = we_e;

    integer i;
    always @(posedge clk) begin
        if (rst || respawn) begin
            for (i = 0; i < N; i = i + 1) begin
                ex[i]   <= {start_col(i, xl), 4'd0};
                ey[i]   <= {start_row(i, xl), 4'd0};
                edir[i] <= start_dir(i);
                acc[i]  <= 3'd0;
            end
            released   <= {N{1'b0}};
            not_scared <= {N{1'b0}};
            tp_lock    <= {N{1'b0}};
            eat_done   <= 1'b0;
            frames     <= 10'd0;
            state      <= S_IDLE;
        end else begin
            // frightened time over: everyone can be frightened again next time
            if (mode != 2'd2) not_scared <= {N{1'b0}};

            // once per frame: release timers and enemy 2's random target
            if (frame_tick && !freeze) begin
                if (frames != 10'h3FF) frames <= frames + 10'd1;
                for (i = 0; i < N; i = i + 1)
                    if (frames >= release_at(i) && enemy_on[i]) released[i] <= 1'b1;
                if (frames[6:0] == 7'd0) begin
                    if (xl) rand_col <= (rnd[15:10] > 6'd38) ? rnd[15:10] - 6'd25 : rnd[15:10];
                    else    rand_col <= (rnd[4:0] > 5'd27) ? {1'b0, rnd[4:0] - 5'd4} : {1'b0, rnd[4:0]};
                    rand_row <= (rnd[9:5] > 5'd27) ? rnd[9:5] - 5'd4 : rnd[9:5];
                end
            end

            case (state)
                S_IDLE:
                    if (frame_tick && !freeze) begin
                        cur   <= 8'd0;
                        state <= S_START;
                    end

                S_START: begin                   // how many pixels this frame
                    steps    <= c_acc_sum[5:3];
                    acc[cur] <= c_acc_sum[2:0];
                    state    <= (c_acc_sum[5:3] == 3'd0) ? S_NEXT : S_ALIGN;
                end

                S_ALIGN:
                    if (c_aligned && max_munch && !eat_done) begin
                        state <= S_EATA;                // Max Munch: pellet here?
                    end else if (c_aligned && c_on_spot && portal_open[c_spot] && !tp_lock[cur]) begin
                        // open portal: out of the diagonal one, same way
                        ex[cur]      <= to_spot[0] ? 10'd416 : 10'd16;
                        ey[cur]      <= to_spot[1] ? 9'd304  : 9'd48;
                        tp_lock[cur] <= 1'b1;
                    end else if (c_aligned) begin
                        eat_done <= 1'b0;
                        if (!c_on_spot) tp_lock[cur] <= 1'b0;
                        state    <= S_AIM;
                    end else
                        state <= S_MOVE;

                S_AIM: begin
                        // choose the target tile. About 1 decision in 8 is random
                        // (see the header): that breaks loops the greedy rule can
                        // fall into, e.g. circling a block when the target is
                        // straight across the pen.
                        use_random <= (rnd[4:2] == 3'd0);
                        if (c_in_pen) begin
                            use_random <= 1'b0;
                            tcol <= EXIT_COL;  trow <= EXIT_ROW;
                        end else if (c_scared) begin
                            use_random <= 1'b1;
                        end else if (aim_on && c_kind <= 2'd1 && d_aim_r < d_player_r) begin
                            tcol <= aim_col;  trow <= aim_row;  // SUPER: portal is closer
                        end else if (mode == 2'd0) begin
                            tcol <= my_corner[5:0];  trow <= my_corner[10:6];
                            if (first_scatter && cur <= 8'd1)
                                use_random <= 1'b1;     // MRS. MUNCH: wander
                        end else begin
                            case (c_kind)
                                2'd0: begin tcol <= pcol;      trow <= prow;      end
                                2'd1: begin tcol <= ahead_col; trow <= ahead_row; end
                                2'd2: begin tcol <= rand_col;  trow <= rand_row;  end
                                default:
                                    if (d_player_r > 7'd8) begin
                                        tcol <= pcol; trow <= prow;
                                    end else begin
                                        tcol <= my_corner[5:0]; trow <= my_corner[10:6];
                                    end
                            endcase
                        end
                        rnd_off   <= rnd[1:0];
                        k         <= 2'd0;
                        found     <= 1'b0;
                        best_dist <= 7'd127;
                        state     <= S_ADDR;
                end

                S_ADDR: begin                    // look up neighbour k
                    raddr_e <= next_tile(crow, ccol, cand, LAST_C);
                    cand_r  <= cand;
                    state   <= S_DIST;
                end

                S_DIST:                          // n_dist_r <= n_dist this clk
                    state <= S_CHECK;

                S_CHECK: begin                   // judge neighbour k
                    if (n_open && !n_back) begin
                        if (use_random) begin
                            if (!found) begin best_dir <= cand_r; found <= 1'b1; end
                        end else if (!found || n_dist_r < best_dist ||
                                     (n_dist_r == best_dist && cand_r == cd)) begin   // tie: keep straight
                            best_dir  <= cand_r;
                            best_dist <= n_dist_r;
                            found     <= 1'b1;
                        end
                    end
                    k     <= k + 2'd1;
                    state <= (k == 2'd3) ? S_DECIDE : S_ADDR;
                end

                S_DECIDE: begin
                    edir[cur] <= found ? best_dir : (cd ^ 2'd2);   // dead end: turn back
                    state     <= S_MOVE;
                end

                S_MOVE: begin                    // one pixel
                    case (cd)
                        UP:    ey[cur] <= cy - 9'd1;
                        DOWN:  ey[cur] <= cy + 9'd1;
                        LEFT:  ex[cur] <= (cx == 10'd0) ? X_MAX : cx - 10'd1;
                        RIGHT: ex[cur] <= (cx == X_MAX) ? 10'd0 : cx + 10'd1;
                    endcase
                    steps <= steps - 3'd1;
                    state <= (steps == 3'd1) ? S_NEXT : S_ALIGN;
                end

                S_EATA: begin                    // read the tile under the enemy
                    raddr_e <= {crow, ccol};
                    state   <= S_EATW;
                end

                S_EATW:                          // eat a pellet (waits for the port)
                    if (!(rdata_e == 2'd2 && wr_busy)) begin
                        eat_done <= 1'b1;
                        state    <= S_ALIGN;
                    end

                S_NEXT:
                    if (cur >= last_enemy) state <= S_IDLE;
                    else begin
                        cur   <= cur + 8'd1;
                        state <= S_START;
                    end

                default: state <= S_IDLE;
            endcase

            // eaten: straight home (this wins over a move in the same clk)
            for (i = 0; i < N; i = i + 1)
                if (enemy_eaten[i]) begin
                    ex[i]   <= {HOME_COL, 4'd0};
                    ey[i]   <= {HOME_ROW, 4'd0};
                    edir[i] <= UP;
                    not_scared[i] <= 1'b1;
                end
        end
    end
endmodule
