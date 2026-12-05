`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tile_map.v  --  1024 x 2-bit maze tile memory (Role 1)
//
// Address = {row[4:0], col[4:0]}  (row*32 + col). Only rows/cols 0..27 are used.
// Tile codes (shared by every role):
//     2'd0  EMPTY         2'd2  PELLET
//     2'd1  WALL          2'd3  POWER PELLET
//   A tile "has a pellet" when bit 1 is set (codes 2 and 3).
//
// Storage is distributed (LUT) RAM with asynchronous reads: rdata_* is valid
// in the same cycle as raddr_*. One synchronous write port (we/waddr/wdata),
// used by Role 3 to clear eaten pellets.
//
// Level load: a second copy of maze.mem is kept in a LUT ROM. Pulsing
// load_level (or rst) copies the ROM into the RAM, one tile per clk
// (1024 clks = ~10 us at 100 MHz) and recounts the pellets. It also runs
// once by itself at power-up. During a load:
//   * writes on we/waddr/wdata are ignored;
//   * pellets_left reads 1023 (never 0), so a level-clear check cannot fire.
//
// pellets_left = number of tiles with code 2 or 3. A write that replaces a
// pellet with a non-pellet decrements it; a write that puts a pellet on a
// non-pellet tile increments it. Level is clear when it reaches 0.
// -----------------------------------------------------------------------------
module tile_map #(
    parameter MEM_FILE = "maze.mem"
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       load_level,
    input  wire       we,
    input  wire [9:0] waddr,
    input  wire [1:0] wdata,
    input  wire [9:0] raddr_r,
    output wire [1:0] rdata_r,
    input  wire [9:0] raddr_p,
    output wire [1:0] rdata_p,
    input  wire [9:0] raddr_e,
    output wire [1:0] rdata_e,
    output wire [9:0] pellets_left
);
    (* ram_style = "distributed" *) reg [1:0] ram [0:1023];
    (* rom_style = "distributed" *) reg [1:0] rom [0:1023];

    initial begin
        $readmemh(MEM_FILE, rom);
        $readmemh(MEM_FILE, ram);
    end

    // ---- level load sequencer (runs once at power-up) ----
    reg       loading = 1'b1;
    reg [9:0] ld_addr = 10'd0;
    reg [9:0] count   = 10'd0;

    wire [1:0] ld_data  = rom[ld_addr];
    wire [1:0] old_data = ram[waddr];          // tile being overwritten

    always @(posedge clk) begin
        if (rst || load_level) begin
            loading <= 1'b1;
            ld_addr <= 10'd0;
            count   <= 10'd0;
        end else if (loading) begin
            ld_addr <= ld_addr + 10'd1;
            count   <= count + {9'd0, ld_data[1]};
            if (ld_addr == 10'd1023)
                loading <= 1'b0;
        end else if (we) begin
            if (old_data[1] && !wdata[1])
                count <= count - 10'd1;
            else if (!old_data[1] && wdata[1])
                count <= count + 10'd1;
        end
    end

    // ---- single write port: the loader while loading, else Role 3 ----
    wire       ram_we    = loading | we;
    wire [9:0] ram_waddr = loading ? ld_addr : waddr;
    wire [1:0] ram_wdata = loading ? ld_data : wdata;

    always @(posedge clk)
        if (ram_we)
            ram[ram_waddr] <= ram_wdata;

    // ---- asynchronous read ports ----
    assign rdata_r = ram[raddr_r];
    assign rdata_p = ram[raddr_p];
    assign rdata_e = ram[raddr_e];

    assign pellets_left = loading ? 10'd1023 : count;
endmodule
