`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// enemy_ai.v  --  N enemies that chase the player through the maze (Role 4)
//
// Positions use the shared spec (9-bit x, y inside the maze, aligned when
// x[3:0] == 0 && y[3:0] == 0). enemy_x_all / enemy_y_all pack enemy i in bits
// [9*i +: 9]. Directions: 0 up, 1 right, 2 down, 3 left.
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
//   mode 0 (scatter): every enemy heads for its own corner instead
//   mode 2 (frightened): frightened enemies take a random open direction and
//   move at half speed. An enemy inside the pen always heads for the door.
//
// Pen: enemy 0 starts just above the door; enemies 1..3 start inside and are
// released RELEASE1/2/3 frames after a respawn. enemy_eaten[i] sends enemy i
// straight back into the pen; it stops being frightened and comes out again.
//
// speed is in 1/8 pixel per frame (game_fsm raises it each level). Like the
// player, an enemy takes whole one-pixel steps and decides only when aligned.
// All N enemies are updated one after another right after frame_tick; that
// takes a few hundred clks out of the ~1.6 million in a frame.
// -----------------------------------------------------------------------------
module enemy_ai #(
    parameter N        = 4,
    parameter RELEASE1 = 60,     // frames after respawn before each enemy
    parameter RELEASE2 = 240,    // leaves the pen (enemy 0 starts outside)
    parameter RELEASE3 = 420
) (
    input  wire           clk,
    input  wire           rst,
    input  wire           frame_tick,
    input  wire           freeze,
    input  wire           respawn,
    input  wire [1:0]     mode,              // 0 scatter, 1 chase, 2 frightened
    input  wire [N-1:0]   enemy_eaten,
    input  wire [8:0]     player_x,
    input  wire [8:0]     player_y,
    input  wire [1:0]     player_dir,
    input  wire [4:0]     speed,             // 1/8 px per frame
    output reg  [9:0]     raddr_e,
    input  wire [1:0]     rdata_e,
    output wire [9*N-1:0] enemy_x_all,
    output wire [9*N-1:0] enemy_y_all,
    output wire [N-1:0]   enemy_frightened
);
    localparam [1:0] UP = 2'd0, RIGHT = 2'd1, DOWN = 2'd2, LEFT = 2'd3;
    localparam [1:0] T_WALL = 2'd1;
    localparam [8:0] X_MAX = 9'd447;

    // maze landmarks (see tools/gen_maze.py)
    localparam [4:0] PEN_ROW0 = 5'd11, PEN_ROW1 = 5'd14,   // pen box, walls included
                     PEN_COL0 = 5'd9,  PEN_COL1 = 5'd18,
                     DOOR_ROW = 5'd11, DOOR_COL0 = 5'd13, DOOR_COL1 = 5'd14,
                     EXIT_ROW = 5'd10, EXIT_COL = 5'd13,    // tile just above the door
                     HOME_ROW = 5'd12, HOME_COL = 5'd13;    // where eaten enemies go

    // per-enemy start tile and scatter corner
    function [4:0] start_col(input integer i);
        case (i % 4) 0: start_col = 5'd13; 1: start_col = 5'd13; 2: start_col = 5'd11; default: start_col = 5'd16; endcase
    endfunction
    function [4:0] start_row(input integer i);
        start_row = (i % 4 == 0) ? 5'd10 : 5'd12;
    endfunction
    function [1:0] start_dir(input integer i);
        start_dir = (i % 4 == 0) ? LEFT : UP;
    endfunction
    function [9:0] corner(input [1:0] i);      // {row, col}
        case (i) 2'd0: corner = {5'd0, 5'd27}; 2'd1: corner = {5'd0, 5'd0};
                 2'd2: corner = {5'd27, 5'd27}; default: corner = {5'd27, 5'd0}; endcase
    endfunction
    function [9:0] release_at(input integer i);
        case (i % 4) 0: release_at = 10'd0; 1: release_at = RELEASE1;
                     2: release_at = RELEASE2; default: release_at = RELEASE3; endcase
    endfunction

    function [9:0] next_tile(input [4:0] r, input [4:0] c, input [1:0] d);
        case (d)
            UP:    next_tile = {r - 5'd1, c};
            DOWN:  next_tile = {r + 5'd1, c};
            LEFT:  next_tile = {r, (c == 5'd0)  ? 5'd27 : c - 5'd1};
            default: next_tile = {r, (c == 5'd27) ? 5'd0  : c + 5'd1};
        endcase
    endfunction

    function [5:0] absdiff(input [5:0] a, input [5:0] b);
        absdiff = (a > b) ? a - b : b - a;
    endfunction

    // ---- per-enemy state ----
    reg [8:0] ex   [0:N-1];
    reg [8:0] ey   [0:N-1];
    reg [1:0] edir [0:N-1];
    reg [2:0] acc  [0:N-1];
    reg [N-1:0] released = {N{1'b0}};
    reg [N-1:0] not_scared = {N{1'b0}};   // eaten during this frightened time

    integer j;
    initial begin
        for (j = 0; j < N; j = j + 1) begin
            ex[j] = {start_col(j), 4'd0};
            ey[j] = {start_row(j), 4'd0};
            edir[j] = start_dir(j);
            acc[j] = 3'd0;
        end
    end

    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : g_out
            assign enemy_x_all[9*g +: 9] = ex[g];
            assign enemy_y_all[9*g +: 9] = ey[g];
            assign enemy_frightened[g]   = (mode == 2'd2) && !not_scared[g];
        end
    endgenerate

    // ---- random numbers ----
    wire [15:0] rnd;
    lfsr #(.SEED(16'hB5E3)) u_lfsr (.clk(clk), .rst(1'b0), .en(1'b1), .q(rnd));

    reg [4:0] rand_col = 5'd1, rand_row = 5'd1;      // enemy 2's target
    reg [9:0] frames = 10'd0;                        // since respawn (saturates)

    // ---- the enemy being updated ----
    localparam [2:0] S_IDLE = 3'd0, S_START = 3'd1, S_ALIGN = 3'd2,
                     S_CHECK = 3'd3, S_DECIDE = 3'd4, S_MOVE = 3'd5, S_NEXT = 3'd6,
                     S_ADDR = 3'd7;
    reg [2:0] state = S_IDLE;
    reg [7:0] cur = 8'd0;                            // enemy index
    reg [2:0] steps = 3'd0;
    reg [1:0] k = 2'd0;                              // candidate number
    reg [1:0] rnd_off = 2'd0;
    reg [4:0] tcol = 5'd0, trow = 5'd0;              // target tile
    reg       use_random = 1'b0;
    reg [5:0] best_dist = 6'd63;
    reg [1:0] best_dir = 2'd0;
    reg       found = 1'b0;
    reg [1:0] cand_r = 2'd0;                         // direction whose tile is in raddr_e

    wire [8:0] cx = ex[cur];
    wire [8:0] cy = ey[cur];
    wire [1:0] cd = edir[cur];
    wire [4:0] ccol = cx[8:4];
    wire [4:0] crow = cy[8:4];
    wire c_aligned = (cx[3:0] == 4'd0) && (cy[3:0] == 4'd0);
    wire c_scared  = enemy_frightened[cur];
    wire c_in_pen  = (crow >= PEN_ROW0) && (crow <= PEN_ROW1) &&
                     (ccol >= PEN_COL0) && (ccol <= PEN_COL1);

    // candidate direction k (frightened: start at a random one). Its tile
    // address is registered in S_ADDR and the tile is judged in S_CHECK, so the
    // tile_map read and the distance compare each get a whole clk.
    wire [1:0] cand = k + (use_random ? rnd_off : 2'd0);
    initial raddr_e = 10'd0;
    wire [4:0] n_row = raddr_e[9:5];
    wire [4:0] n_col = raddr_e[4:0];
    wire n_door  = (n_row == DOOR_ROW) && (n_col >= DOOR_COL0) && (n_col <= DOOR_COL1);
    wire n_open  = (rdata_e != T_WALL) && !(n_door && cand_r == DOWN);
    wire n_back  = (cand_r == (cd ^ 2'd2));
    wire [5:0] n_dist = absdiff({1'b0, n_col}, {1'b0, tcol}) +
                        absdiff({1'b0, n_row}, {1'b0, trow});

    // the player, as tiles
    wire [4:0] pcol = player_x[8:4];
    wire [4:0] prow = player_y[8:4];
    // 4 tiles ahead of the player, clamped to the board
    wire [4:0] ahead_col = (player_dir == RIGHT) ? ((pcol > 5'd23) ? 5'd27 : pcol + 5'd4) :
                           (player_dir == LEFT)  ? ((pcol < 5'd4)  ? 5'd0  : pcol - 5'd4) : pcol;
    wire [4:0] ahead_row = (player_dir == DOWN)  ? ((prow > 5'd23) ? 5'd27 : prow + 5'd4) :
                           (player_dir == UP)    ? ((prow < 5'd4)  ? 5'd0  : prow - 5'd4) : prow;
    wire [5:0] dist_to_player = absdiff({1'b0, ccol}, {1'b0, pcol}) +
                                absdiff({1'b0, crow}, {1'b0, prow});

    // speed for this enemy: half when frightened, none while waiting in the pen
    wire [4:0] c_speed = !released[cur] ? 5'd0 : c_scared ? {1'b0, speed[4:1]} : speed;
    wire [5:0] c_acc_sum = {3'd0, acc[cur]} + {1'b0, c_speed};

    wire [9:0] my_corner = corner(cur[1:0]);

    integer i;
    always @(posedge clk) begin
        if (rst || respawn) begin
            for (i = 0; i < N; i = i + 1) begin
                ex[i]   <= {start_col(i), 4'd0};
                ey[i]   <= {start_row(i), 4'd0};
                edir[i] <= start_dir(i);
                acc[i]  <= 3'd0;
            end
            released   <= {N{1'b0}};
            not_scared <= {N{1'b0}};
            frames     <= 10'd0;
            state      <= S_IDLE;
        end else begin
            // frightened time over: everyone can be frightened again next time
            if (mode != 2'd2) not_scared <= {N{1'b0}};

            // once per frame: release timers and enemy 2's random target
            if (frame_tick && !freeze) begin
                if (frames != 10'h3FF) frames <= frames + 10'd1;
                for (i = 0; i < N; i = i + 1)
                    if (frames >= release_at(i)) released[i] <= 1'b1;
                if (frames[6:0] == 7'd0) begin
                    rand_col <= (rnd[4:0] > 5'd27) ? rnd[4:0] - 5'd4 : rnd[4:0];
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
                    if (c_aligned) begin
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
                        end else if (mode == 2'd0) begin
                            tcol <= my_corner[4:0];  trow <= my_corner[9:5];
                        end else begin
                            case (cur[1:0])
                                2'd0: begin tcol <= pcol;      trow <= prow;      end
                                2'd1: begin tcol <= ahead_col; trow <= ahead_row; end
                                2'd2: begin tcol <= rand_col;  trow <= rand_row;  end
                                default:
                                    if (dist_to_player > 6'd8) begin
                                        tcol <= pcol; trow <= prow;
                                    end else begin
                                        tcol <= my_corner[4:0]; trow <= my_corner[9:5];
                                    end
                            endcase
                        end
                        rnd_off   <= rnd[1:0];
                        k         <= 2'd0;
                        found     <= 1'b0;
                        best_dist <= 6'd63;
                        state     <= S_ADDR;
                    end else
                        state <= S_MOVE;

                S_ADDR: begin                    // look up neighbour k
                    raddr_e <= next_tile(crow, ccol, cand);
                    cand_r  <= cand;
                    state   <= S_CHECK;
                end

                S_CHECK: begin                   // judge neighbour k
                    if (n_open && !n_back) begin
                        if (use_random) begin
                            if (!found) begin best_dir <= cand_r; found <= 1'b1; end
                        end else if (!found || n_dist < best_dist ||
                                     (n_dist == best_dist && cand_r == cd)) begin   // tie: keep straight
                            best_dir  <= cand_r;
                            best_dist <= n_dist;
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
                        LEFT:  ex[cur] <= (cx == 9'd0)  ? X_MAX : cx - 9'd1;
                        RIGHT: ex[cur] <= (cx == X_MAX) ? 9'd0  : cx + 9'd1;
                    endcase
                    steps <= steps - 3'd1;
                    state <= (steps == 3'd1) ? S_NEXT : S_ALIGN;
                end

                S_NEXT:
                    if (cur == N - 1) state <= S_IDLE;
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
