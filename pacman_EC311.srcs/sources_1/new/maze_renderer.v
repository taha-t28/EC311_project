`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// maze_renderer.v  --  draws the tile maze (Role 1)
//
// Tiles are 16x16 pixels. Two layouts (xl picks one):
//   standard  28 x 28 tiles = 448 x 448 px at screen x  96..543, y 16..463
//   XL        39 x 28 tiles = 624 x 448 px at screen x   8..631, y 32..479
//             (the 32 px strip above it holds the HUD)
// Screen pixel -> tile:  col = (px-X0)/16,  row = (py-Y0)/16
// raddr_r = {row[4:0], col[5:0]} goes to tile_map; rdata_r comes back in the
// same cycle (async LUT RAM). The tile and the pixel's place in it are
// registered, so (for timing at 100 MHz):
//   in_maze   is combinational: valid for the current px/py (stage 0)
//   maze_rgb  is 1 clk later (stage 1): the colour of the px/py of one clk ago
//
//   WALL          filled tile
//   PELLET        2x2 dot at the tile centre (pixels 7..8)
//   POWER PELLET  6x6 dot at the tile centre (pixels 5..10), corners rounded
//   EMPTY         black
//
// Walls are blue, except in the MRS. MUNCH mazes (maze_sel 6..9 = A..D),
// which each have their own colour: A coral, B teal, C orange, D violet.
//
// maze_rgb = {R[3:0], G[3:0], B[3:0]}; it is 0 when that pixel was not in the
// maze.
// -----------------------------------------------------------------------------
module maze_renderer (
    input  wire        clk,
    input  wire        xl,
    input  wire [3:0]  maze_sel,
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire        video_on,
    output wire [10:0] raddr_r,
    input  wire [1:0]  rdata_r,
    output wire        in_maze,
    output reg  [11:0] maze_rgb
);
    localparam [1:0] T_EMPTY = 2'd0, T_WALL = 2'd1, T_PELLET = 2'd2, T_POWER = 2'd3;

    localparam [11:0] C_BLACK  = 12'h000;
    localparam [11:0] C_WALL   = 12'h22D;   // blue
    reg [11:0] wall_rgb = C_WALL;           // registered: maze_sel only changes per level
    always @(posedge clk) begin
        case (maze_sel)
            4'd6:    wall_rgb <= 12'hE45;    // Mrs. Munch A: coral
            4'd7:    wall_rgb <= 12'h2AA;    //            B: teal
            4'd8:    wall_rgb <= 12'hD72;    //            C: orange
            4'd9:    wall_rgb <= 12'h83D;    //            D: violet
            default: wall_rgb <= C_WALL;
        endcase
    end
    localparam [11:0] C_PELLET = 12'hFCA;   // peach

    wire [9:0] x0 = xl ? 10'd8   : 10'd96;
    wire [9:0] y0 = xl ? 10'd32  : 10'd16;
    wire [9:0] w  = xl ? 10'd624 : 10'd448;

    // pixel position relative to the maze's top-left corner
    wire [9:0] mx = px - x0;
    wire [9:0] my = py - y0;

    assign in_maze = video_on
                  && (px >= x0) && (px < x0 + w)
                  && (py >= y0) && (py < y0 + 10'd448);

    wire [5:0] col = mx[9:4];
    wire [4:0] row = my[8:4];
    wire [3:0] tx  = mx[3:0];   // pixel inside the tile
    wire [3:0] ty  = my[3:0];

    assign raddr_r = {row, col};

    wire small_dot = (tx >= 4'd7) && (tx <= 4'd8) && (ty >= 4'd7) && (ty <= 4'd8);
    wire big_box   = (tx >= 4'd5) && (tx <= 4'd10) && (ty >= 4'd5) && (ty <= 4'd10);
    wire big_crnr  = ((tx == 4'd5) || (tx == 4'd10)) && ((ty == 4'd5) || (ty == 4'd10));
    wire big_dot   = big_box && !big_crnr;

    // stage 1: the tile and the pixel's place in it
    reg [1:0] tile_1 = T_EMPTY;
    reg       in_1 = 1'b0, small_1 = 1'b0, big_1 = 1'b0;
    always @(posedge clk) begin
        tile_1  <= rdata_r;
        in_1    <= in_maze;
        small_1 <= small_dot;
        big_1   <= big_dot;
    end

    always @* begin
        maze_rgb = C_BLACK;
        if (in_1) begin
            case (tile_1)
                T_WALL:   maze_rgb = wall_rgb;
                T_PELLET: if (small_1) maze_rgb = C_PELLET;
                T_POWER:  if (big_1)   maze_rgb = C_PELLET;
                default:  maze_rgb = C_BLACK;
            endcase
        end
    end
endmodule
