`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// maze_test_top.v  --  Role 1 bring-up top for the Nexys A7-100T
//
// Shows the maze from maze.mem on the VGA port and the pellet count on LED[9:0]
// (270 = 0b01_0000_1110 for the shipped maze). No player or enemies yet:
// the tile_map write port is tied off. The integrated top replaces this file.
//
// Output path: vga_sync counters -> async tile read -> renderer -> one register
// stage; hsync/vsync go through the same register so they stay aligned with RGB.
// -----------------------------------------------------------------------------
module maze_test_top (
    input  wire        CLK100MHZ,
    input  wire        CPU_RESETN,    // red button, active low
    output reg  [3:0]  VGA_R,
    output reg  [3:0]  VGA_G,
    output reg  [3:0]  VGA_B,
    output reg         VGA_HS,
    output reg         VGA_VS,
    output wire [9:0]  LED
);
    wire clk = CLK100MHZ;

    // synchronise the reset button
    reg [1:0] rst_sync = 2'b11;
    always @(posedge clk) rst_sync <= {rst_sync[0], ~CPU_RESETN};
    wire rst = rst_sync[1];

    wire       pix_en, hsync, vsync, video_on, frame_tick;
    wire [9:0] px, py;

    vga_sync u_sync (
        .clk(clk), .rst(rst),
        .pix_en(pix_en), .hsync(hsync), .vsync(vsync), .video_on(video_on),
        .px(px), .py(py), .frame_tick(frame_tick)
    );

    wire [9:0] raddr_r;
    wire [1:0] rdata_r;
    wire [9:0] pellets_left;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(1'b0),
        .we(1'b0), .waddr(10'd0), .wdata(2'd0),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .raddr_p(10'd0),   .rdata_p(),
        .raddr_e(10'd0),   .rdata_e(),
        .pellets_left(pellets_left)
    );

    wire        in_maze;
    wire [11:0] maze_rgb;

    maze_renderer u_render (
        .px(px), .py(py), .video_on(video_on),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .in_maze(in_maze), .maze_rgb(maze_rgb)
    );

    always @(posedge clk) begin
        VGA_HS <= hsync;
        VGA_VS <= vsync;
        {VGA_R, VGA_G, VGA_B} <= in_maze ? maze_rgb : 12'h000;
    end

    assign LED = pellets_left;
endmodule
