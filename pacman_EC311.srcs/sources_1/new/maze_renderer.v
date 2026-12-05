`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// maze_renderer.v  --  draws the 28x28 tile maze (Role 1), purely combinational
//
// Tiles are 16x16 pixels, so the maze is 448x448, centred on the 640x480 screen:
//     x: 96 .. 543      y: 16 .. 463
// Screen pixel -> tile:  col = (px-96)/16,  row = (py-16)/16
// raddr_r = {row, col} goes to tile_map; rdata_r comes back in the same cycle
// (async LUT RAM), so maze_rgb is valid for the current px/py.
//
//   WALL          filled tile
//   PELLET        2x2 dot at the tile centre (pixels 7..8)
//   POWER PELLET  6x6 dot at the tile centre (pixels 5..10), corners rounded
//   EMPTY         black
//
// maze_rgb = {R[3:0], G[3:0], B[3:0]}; it is 0 whenever in_maze is 0.
// Other roles can use these localparams to convert between pixels and tiles.
// -----------------------------------------------------------------------------
module maze_renderer (
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire        video_on,
    output wire [9:0]  raddr_r,
    input  wire [1:0]  rdata_r,
    output wire        in_maze,
    output reg  [11:0] maze_rgb
);
    localparam X0 = 96, Y0 = 16, TILE = 16, N = 28;

    localparam [1:0] T_EMPTY = 2'd0, T_WALL = 2'd1, T_PELLET = 2'd2, T_POWER = 2'd3;

    localparam [11:0] C_BLACK  = 12'h000;
    localparam [11:0] C_WALL   = 12'h22D;   // blue
    localparam [11:0] C_PELLET = 12'hFCA;   // peach

    // pixel position relative to the maze's top-left corner
    wire [9:0] mx = px - X0;
    wire [9:0] my = py - Y0;

    assign in_maze = video_on
                  && (px >= X0) && (px < X0 + N * TILE)
                  && (py >= Y0) && (py < Y0 + N * TILE);

    wire [4:0] col = mx[8:4];
    wire [4:0] row = my[8:4];
    wire [3:0] tx  = mx[3:0];   // pixel inside the tile
    wire [3:0] ty  = my[3:0];

    assign raddr_r = {row, col};

    wire small_dot = (tx >= 4'd7) && (tx <= 4'd8) && (ty >= 4'd7) && (ty <= 4'd8);
    wire big_box   = (tx >= 4'd5) && (tx <= 4'd10) && (ty >= 4'd5) && (ty <= 4'd10);
    wire big_crnr  = ((tx == 4'd5) || (tx == 4'd10)) && ((ty == 4'd5) || (ty == 4'd10));
    wire big_dot   = big_box && !big_crnr;

    always @* begin
        maze_rgb = C_BLACK;
        if (in_maze) begin
            case (rdata_r)
                T_WALL:   maze_rgb = C_WALL;
                T_PELLET: if (small_dot) maze_rgb = C_PELLET;
                T_POWER:  if (big_dot)   maze_rgb = C_PELLET;
                default:  maze_rgb = C_BLACK;
            endcase
        end
    end
endmodule
