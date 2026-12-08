`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// bonus_item.v  --  MRS. MUNCH bonus item (follows Ms. Pac-Man's fruit rules)
//
// Only runs when en = 1 (MRS. MUNCH mode, mazes A..D = maze_sel 6..9).
// spawn (a pulse from game_fsm after 64 and after 176 pellets eaten in a
// level) asks for an item. If one is already out, the request waits until it
// is gone, so a level always gets both items.
//
// Path: the item enters at the mouth of one of the maze's two tunnel rows
// (tun_a / tun_b, left or right side, chosen at random) and walks the maze at
// 1 px per frame: to the lane round the pen, twice round it (its four
// corners in turn: top-left, bottom-left, bottom-right, top-right), then to a
// tunnel mouth different from the one it came in by, where it leaves.
// The routes come from item_paths.mem (made by tools/gen_maze.py): for each
// maze, target and tile, the direction of a shortest path to the target
// (inside the maze, never through the pen door), so the item never gets lost.
// Address {maze[1:0], target[2:0], row[4:0], col[4:0]}; targets 0..3 the pen
// lane corners, 4..7 the mouths {tun_b, right side}.
//
// It bounces as it goes: draw_y = item_y minus 0..3 px (a small hop every
// 32 frames); collisions use item_y.
//
// Eaten when the player touches it (|dx| < 8, |dy| < 8, dx the short way
// round the 448 px wide maze), checked at frame_tick while not frozen:
// eaten pulses for one clk with points set to the item's value. Item kind
// and value per level (Ms. Pac-Man's 7 fruit values, original art):
//   level 1..7  kind 0..6 = 100, 200, 500, 700, 1000, 2000, 5000 points
//   level 8+    one of the 7 at random, drawn each time an item appears
//
// respawn (a life lost) removes an item that is out; a waiting request stays.
// load_level, rst or en = 0 clear everything.
// -----------------------------------------------------------------------------
module bonus_item #(
    parameter PATH_MEM = "item_paths.mem"
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    input  wire        frame_tick,
    input  wire        freeze,
    input  wire        respawn,
    input  wire        load_level,
    input  wire        spawn,
    input  wire [3:0]  level,
    input  wire [3:0]  maze_sel,
    input  wire [4:0]  tun_a,
    input  wire [4:0]  tun_b,
    input  wire [9:0]  player_x,
    input  wire [8:0]  player_y,
    output reg         active = 1'b0,
    output reg  [9:0]  item_x = 10'd0,
    output reg  [8:0]  item_y = 9'd0,
    output wire [8:0]  draw_y,
    output reg  [2:0]  kind = 3'd0,
    output reg         eaten = 1'b0,
    output reg  [12:0] points = 13'd0
);
    localparam [1:0] UP = 2'd0, RIGHT = 2'd1, DOWN = 2'd2, LEFT = 2'd3;
    localparam [9:0] X_MAX  = 10'd447;
    localparam [5:0] LAST_C = 6'd27;
    localparam [3:0] LAST_LEG = 4'd8;     // legs 0..7 round the pen, 8 to the exit

    function [12:0] value(input [2:0] k);
        case (k)
            3'd0: value = 13'd100;   3'd1: value = 13'd200;
            3'd2: value = 13'd500;   3'd3: value = 13'd700;
            3'd4: value = 13'd1000;  3'd5: value = 13'd2000;
            default: value = 13'd5000;
        endcase
    endfunction

    function [9:0] absd(input [9:0] a, input [9:0] b);
        absd = (a > b) ? a - b : b - a;
    endfunction

    (* rom_style = "block" *) reg [1:0] path_rom [0:32767];
    initial $readmemh(PATH_MEM, path_rom);

    wire [15:0] rnd;
    lfsr #(.SEED(16'h6D2B)) u_lfsr (.clk(clk), .rst(1'b0), .en(1'b1), .q(rnd));

    // ---- state ----
    reg [1:0]  pending = 2'd0;            // requests waiting
    reg [1:0]  dir = RIGHT;
    reg [3:0]  leg = 4'd0;
    reg [1:0]  exit_m = 2'd0;             // exit mouth {tun_b, right side}
    reg [4:0]  hop = 5'd0;                // bounce phase

    wire [5:0] col = item_x[9:4];
    wire [4:0] row = item_y[8:4];
    wire aligned = (item_x[3:0] == 4'd0) && (item_y[3:0] == 4'd0);

    // target of the current leg: a pen lane corner (legs 0..7), then the exit
    wire [2:0] target  = (leg == LAST_LEG) ? {1'b1, exit_m} : {1'b0, leg[1:0]};
    reg  [4:0] trow;
    reg  [5:0] tcol;
    always @* begin
        case (target)
            3'd0: begin trow = 5'd10; tcol = 6'd8;  end
            3'd1: begin trow = 5'd15; tcol = 6'd8;  end
            3'd2: begin trow = 5'd15; tcol = 6'd19; end
            3'd3: begin trow = 5'd10; tcol = 6'd19; end
            default: begin trow = target[1] ? tun_b : tun_a; tcol = target[0] ? LAST_C : 6'd0; end
        endcase
    end
    wire at_target = aligned && (row == trow) && (col == tcol);

    // route lookup (block ROM: the answer comes one clk after the address)
    wire [3:0] maze_i = maze_sel - 4'd6;
    reg  [1:0] path_q = 2'd0;
    always @(posedge clk)
        path_q <= path_rom[{maze_i[1:0], target, row, col[4:0]}];

    // bounce: up 0,1,2,3,3,2,1,0 px over 8 x 4 frames
    wire [2:0] hp = hop[4:2];
    wire [1:0] lift = hp[2] ? ~hp[1:0] : hp[1:0];
    assign draw_y = item_y - {7'd0, lift};

    // collision with the player
    wire [9:0] dx0 = absd(player_x, item_x);
    wire [9:0] dx  = (dx0 > 10'd224) ? 10'd448 - dx0 : dx0;
    wire [9:0] dy  = absd({1'b0, player_y}, {1'b0, item_y});
    // registered (timing at 100 MHz): it is only used at frame_tick, long
    // after the positions last changed
    reg  touch = 1'b0;
    always @(posedge clk) touch <= (dx < 10'd8) && (dy < 10'd8);

    // entry / exit mouths: m = {tun_b, right side}, exit != entry
    wire [1:0] m_in  = rnd[1:0];
    wire [1:0] m_off = (rnd[3:2] == 2'd3) ? 2'd1 : rnd[3:2] + 2'd1;
    wire [2:0] rnd_kind = (rnd[6:4] == 3'd7) ? {1'b0, rnd[8:7]} : rnd[6:4];

    // S_IDLE: frame_tick; S_LOOK: the ROM reads the (maybe new) target;
    // S_TURN: path_q is valid, turn if on a tile; S_MOVE: one pixel
    localparam [1:0] S_IDLE = 2'd0, S_LOOK = 2'd1, S_TURN = 2'd2, S_MOVE = 2'd3;
    reg [1:0] state = S_IDLE;

    always @(posedge clk) begin
        eaten <= 1'b0;
        if (rst || load_level || !en) begin
            active  <= 1'b0;
            pending <= 2'd0;
            state   <= S_IDLE;
        end else if (respawn) begin
            active <= 1'b0;
            state  <= S_IDLE;
            if (spawn && pending != 2'd3) pending <= pending + 2'd1;
        end else begin
            if (spawn && pending != 2'd3) pending <= pending + 2'd1;

            case (state)
                S_IDLE:
                    if (frame_tick && !freeze) begin
                        if (!active) begin
                            if (pending != 2'd0) begin
                                pending <= pending - 2'd1 + {1'b0, spawn};
                                active  <= 1'b1;
                                item_y  <= {m_in[1] ? tun_b : tun_a, 4'd0};
                                item_x  <= m_in[0] ? {LAST_C, 4'd0} : 10'd0;
                                dir     <= m_in[0] ? LEFT : RIGHT;
                                exit_m  <= m_in + m_off;
                                leg     <= 4'd0;
                                hop     <= 5'd0;
                                kind    <= (level <= 4'd7) ? level[2:0] - 3'd1 : rnd_kind;
                            end
                        end else if (touch) begin
                            active <= 1'b0;
                            eaten  <= 1'b1;
                            points <= value(kind);
                        end else if (at_target && leg == LAST_LEG) begin
                            active <= 1'b0;                   // out through the tunnel
                        end else begin
                            hop <= hop + 5'd1;
                            if (at_target) leg <= leg + 4'd1;
                            state <= S_LOOK;
                        end
                    end

                S_LOOK:
                    state <= S_TURN;

                S_TURN: begin
                    if (aligned) dir <= path_q;
                    state <= S_MOVE;
                end

                S_MOVE: begin
                    case (dir)
                        UP:    item_y <= item_y - 9'd1;
                        DOWN:  item_y <= item_y + 9'd1;
                        LEFT:  item_x <= (item_x == 10'd0) ? X_MAX : item_x - 10'd1;
                        RIGHT: item_x <= (item_x == X_MAX) ? 10'd0 : item_x + 10'd1;
                    endcase
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
