`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// player_ctrl.v  --  player movement, pre-turn buffering, walls, eating (Role 3)
//
// Shared spec: x, y are pixel positions inside the maze (top-left of the
// 16x16 sprite); the player is aligned when x[3:0] == 0 && y[3:0] == 0 and its
// tile is col = x[8:4], row = y[8:4]. Directions: 0 up, 1 right, 2 down, 3 left.
//
// Speed: SPEED is in 1/8 pixel per frame (16 = 2 px per frame). Each frame
// the player takes floor(acc / 8) single-pixel steps; every step follows the
// one-pixel rules below, so any speed works with the same wall logic.
//
// Rules, checked before every one-pixel step:
//   * Eat: when aligned on a pellet tile, write 00 to it and pulse eat_pellet
//     (or eat_power for a power pellet) for one clk.
//   * Pre-turn buffering: the last direction button pressed is remembered
//     ("want"). As soon as the player is aligned and the tile that way is
//     open, it turns. Pressing the opposite direction turns around at once,
//     even between tiles (it stays on the same line, so it is always safe).
//   * Wall check: when aligned, if the next tile in the moving direction is a
//     wall the player stops there.
//   * Tunnel: a row whose edge tiles are open wraps: x goes 0 -> 447 moving
//     left and 447 -> 0 moving right (the sprite is drawn on both edges).
//   * The enemy pen door (DOOR_ROW, DOOR_COL0..DOOR_COL1) counts as a wall
//     for the player, so only enemies use it.
//
// Tile reads go through raddr_p / rdata_p (tile_map's async read port, so the
// data is valid in the same clk). One frame's work takes under 20 clks.
// freeze stops movement (buttons are still remembered); respawn puts the
// player back on the start tile and forgets the buffered button.
// -----------------------------------------------------------------------------
module player_ctrl #(
    parameter [4:0] START_COL = 5'd13,
    parameter [4:0] START_ROW = 5'd21,
    parameter [1:0] START_DIR = 2'd3,    // facing left
    parameter [4:0] SPEED     = 5'd16,   // 1/8 px per frame: 16 = 2 px/frame
    parameter [4:0] DOOR_ROW  = 5'd11,
    parameter [4:0] DOOR_COL0 = 5'd13,
    parameter [4:0] DOOR_COL1 = 5'd14
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       frame_tick,
    input  wire       freeze,
    input  wire       respawn,
    input  wire       btn_up,
    input  wire       btn_down,
    input  wire       btn_left,
    input  wire       btn_right,
    output reg  [9:0] raddr_p,
    input  wire [1:0] rdata_p,
    output wire       we,
    output wire [9:0] waddr,
    output wire [1:0] wdata,
    output reg  [8:0] player_x = {START_COL, 4'd0},
    output reg  [8:0] player_y = {START_ROW, 4'd0},
    output reg  [1:0] player_dir = START_DIR,
    output wire       anim_frame,
    output wire       eat_pellet,
    output wire       eat_power,
    output reg        moving = 1'b0
);
    localparam [1:0] UP = 2'd0, RIGHT = 2'd1, DOWN = 2'd2, LEFT = 2'd3;
    localparam [1:0] T_WALL = 2'd1;
    localparam [8:0] X_MAX = 9'd447;

    localparam [2:0] S_IDLE = 3'd0, S_EAT = 3'd1, S_WANT = 3'd2,
                     S_CUR  = 3'd3, S_MOVE = 3'd4;
    reg [2:0] state = S_IDLE;

    // ---- buffered button ("want") ----
    reg [3:0] btn_prev = 4'd0;           // {up, right, down, left}
    wire [3:0] btn_now = {btn_up, btn_right, btn_down, btn_left};
    wire [3:0] pressed = btn_now & ~btn_prev;
    reg        want_valid = 1'b0;
    reg [1:0]  want = START_DIR;

    // ---- position helpers ----
    wire [4:0] col = player_x[8:4];
    wire [4:0] row = player_y[8:4];
    wire aligned = (player_x[3:0] == 4'd0) && (player_y[3:0] == 4'd0);

    // address of the tile next to (row, col) in direction d; columns wrap
    function [9:0] next_tile(input [4:0] r, input [4:0] c, input [1:0] d);
        case (d)
            UP:    next_tile = {r - 5'd1, c};
            DOWN:  next_tile = {r + 5'd1, c};
            LEFT:  next_tile = {r, (c == 5'd0)  ? 5'd27 : c - 5'd1};
            default: next_tile = {r, (c == 5'd27) ? 5'd0  : c + 5'd1};
        endcase
    endfunction

    function is_door(input [9:0] a);
        is_door = (a[9:5] == DOOR_ROW) && (a[4:0] >= DOOR_COL0) && (a[4:0] <= DOOR_COL1);
    endfunction

    // the tile looked up in each state (async read: rdata_p is valid now)
    always @* begin
        case (state)
            S_WANT:  raddr_p = next_tile(row, col, want);
            S_CUR:   raddr_p = next_tile(row, col, player_dir);
            default: raddr_p = {row, col};
        endcase
    end
    wire blocked = (rdata_p == T_WALL) || is_door(raddr_p);

    // ---- eating: combinational pulses during the one-clk S_EAT state ----
    wire eat_now = (state == S_EAT) && aligned && rdata_p[1];
    assign we         = eat_now;
    assign waddr      = {row, col};
    assign wdata      = 2'd0;
    assign eat_pellet = eat_now && (rdata_p == 2'd2);
    assign eat_power  = eat_now && (rdata_p == 2'd3);

    // ---- speed: fractional accumulator ----
    reg  [2:0] acc = 3'd0;
    reg  [2:0] steps = 3'd0;
    wire [5:0] acc_sum = {3'd0, acc} + {1'b0, SPEED};

    // ---- animation: toggles every 4 frames while moving ----
    reg [2:0] anim_cnt = 3'd0;
    assign anim_frame = anim_cnt[2];

    always @(posedge clk) begin
        btn_prev <= btn_now;

        if (rst || respawn) begin
            player_x   <= {START_COL, 4'd0};
            player_y   <= {START_ROW, 4'd0};
            player_dir <= START_DIR;
            moving     <= 1'b0;
            want_valid <= 1'b0;
            acc        <= 3'd0;
            anim_cnt   <= 3'd0;
            state      <= S_IDLE;
        end else begin
            // remember the newest button press (also while frozen)
            if      (pressed[3]) begin want <= UP;    want_valid <= 1'b1; end
            else if (pressed[2]) begin want <= RIGHT; want_valid <= 1'b1; end
            else if (pressed[1]) begin want <= DOWN;  want_valid <= 1'b1; end
            else if (pressed[0]) begin want <= LEFT;  want_valid <= 1'b1; end
            else if (!want_valid && btn_now != 4'd0) begin
                // a button already held when the buffer was cleared
                want_valid <= 1'b1;
                want <= btn_now[3] ? UP : btn_now[2] ? RIGHT : btn_now[1] ? DOWN : LEFT;
            end

            case (state)
                S_IDLE:
                    if (frame_tick && !freeze) begin
                        steps <= acc_sum[5:3];
                        acc   <= acc_sum[2:0];
                        if (moving) anim_cnt <= anim_cnt + 3'd1;
                        state <= S_EAT;
                    end

                S_EAT:          // eating happens combinationally in this clk
                    state <= S_WANT;

                S_WANT: begin
                    if (want_valid) begin
                        if (aligned) begin
                            if (!blocked) begin
                                player_dir <= want;
                                moving     <= 1'b1;
                            end
                        end else if (want == (player_dir ^ 2'd2)) begin
                            player_dir <= want;      // turn around between tiles
                        end
                    end
                    state <= S_CUR;
                end

                S_CUR: begin
                    if (aligned && blocked)
                        moving <= 1'b0;              // wall ahead: stop
                    state <= S_MOVE;
                end

                S_MOVE: begin
                    if (moving && steps != 3'd0) begin
                        case (player_dir)
                            UP:    player_y <= player_y - 9'd1;
                            DOWN:  player_y <= player_y + 9'd1;
                            LEFT:  player_x <= (player_x == 9'd0)  ? X_MAX : player_x - 9'd1;
                            RIGHT: player_x <= (player_x == X_MAX) ? 9'd0  : player_x + 9'd1;
                        endcase
                        steps <= steps - 3'd1;
                        state <= (steps == 3'd1) ? S_IDLE : S_EAT;
                    end else
                        state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
