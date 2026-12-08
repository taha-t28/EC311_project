`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tile_map.v  --  2048 x 2-bit maze tile memory (Role 1)
//
// Address = {row[4:0], col[5:0]}  (row*64 + col). Rows 0..27 are used, and
// cols 0..27 (standard and Mrs. Munch mazes) or 0..38 (XL).
// Tile codes (shared by every role):
//     2'd0  EMPTY         2'd2  PELLET
//     2'd1  WALL          2'd3  POWER PELLET
//   A tile "has a pellet" when bit 1 is set (codes 2 and 3).
//
// Storage is distributed (LUT) RAM with asynchronous reads: rdata_* is valid
// in the same cycle as raddr_*. One synchronous write port (we/waddr/wdata),
// used by Role 3 to clear eaten pellets.
//
// Writes are registered (for timing at 100 MHz: the eat decision comes from a
// tile read in the same clk): a write given in clk n is "pending" in clk n+1
// and reaches the RAM at the end of it. The read ports forward a pending
// write, so from clk n+1 on every read already sees the new tile, as before;
// only pellets_left changes one clk later (at the end of clk n+1).
//
// Mazes: every maze the game can play is kept in one block ROM, mazes.mem
// (made by tools/gen_maze.py), 16 slots of 2048 tiles, ROM address
// {slot[3:0], row[4:0], col[5:0]}. maze_sel picks the slot (see gen_maze.py):
//   0 standard, 1 standard Easy, 2 standard Impossible, 3..5 XL (same
//   three), 6..9 Mrs. Munch A..D.
//
// Level load: pulsing load_level (or rst) copies slot maze_sel of the ROM
// into the RAM, one tile per clk (2048 clks + 2 = ~20 us at 100 MHz), and
// recounts the pellets. maze_sel must be steady from the clk after the pulse
// until the load ends. It also runs once by itself at power-up (slot 0).
// During a load:
//   * writes on we/waddr/wdata are ignored;
//   * pellets_left reads 1023 (never 0), so a level-clear check cannot fire.
//
// pellets_left = number of tiles with code 2 or 3. A write that replaces a
// pellet with a non-pellet decrements it; a write that puts a pellet on a
// non-pellet tile increments it (when the write reaches the RAM). Level is
// clear when it reaches 0.
// -----------------------------------------------------------------------------
module tile_map #(
    parameter MEM_FILE = "mazes.mem"
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       load_level,
    input  wire [3:0] maze_sel,
    input  wire       we,
    input  wire [10:0] waddr,
    input  wire [1:0] wdata,
    input  wire [10:0] raddr_r,
    output wire [1:0] rdata_r,
    input  wire [10:0] raddr_p,
    output wire [1:0] rdata_p,
    input  wire [10:0] raddr_e,
    output wire [1:0] rdata_e,
    output wire [9:0] pellets_left
);
    (* ram_style = "distributed" *) reg [1:0] ram [0:2047];
    (* rom_style = "block" *)       reg [1:0] rom [0:32767];

    integer k;
    initial begin
        $readmemh(MEM_FILE, rom);
        for (k = 0; k < 2048; k = k + 1)          // slot 0 is there from the start
            ram[k] = rom[k];
    end

    // ---- level load sequencer (runs once at power-up) ----
    // ld_addr walks the 2048 RAM tiles. The block ROM answers one clk later,
    // so wr_addr / wr_on follow one clk behind and the RAM is written with
    // rom_q, the ROM word for wr_addr.
    reg       loading = 1'b1;
    reg       issuing = 1'b1;          // ROM reads still to issue
    reg [10:0] ld_addr = 11'd0;
    reg [10:0] wr_addr = 11'd0;
    reg       wr_on   = 1'b0;
    reg [1:0] rom_q   = 2'd0;
    reg [9:0] count   = 10'd0;

    always @(posedge clk)
        rom_q <= rom[{maze_sel, ld_addr}];

    // ---- the pending write (registered write port) ----
    reg        pend_we   = 1'b0;
    reg [10:0] pend_addr = 11'd0;
    reg [1:0]  pend_data = 2'd0;
    always @(posedge clk) begin
        pend_we   <= we && !loading && !rst && !load_level;   // ignored during a load
        pend_addr <= waddr;
        pend_data <= wdata;
    end

    wire [1:0] old_data = ram[pend_addr];      // tile being overwritten

    always @(posedge clk) begin
        if (rst || load_level) begin
            loading <= 1'b1;
            issuing <= 1'b1;
            wr_on   <= 1'b0;
            ld_addr <= 11'd0;
            count   <= 10'd0;
        end else if (loading) begin
            wr_on   <= issuing;
            wr_addr <= ld_addr;
            if (issuing) begin
                ld_addr <= ld_addr + 11'd1;
                if (ld_addr == 11'd2047) issuing <= 1'b0;
            end
            if (wr_on) begin
                count <= count + {9'd0, rom_q[1]};
                if (wr_addr == 11'd2047) loading <= 1'b0;
            end
        end else if (pend_we) begin
            if (old_data[1] && !pend_data[1])
                count <= count - 10'd1;
            else if (!old_data[1] && pend_data[1])
                count <= count + 10'd1;
        end
    end

    // ---- single write port: the loader while loading, else the pending write ----
    wire       ram_we    = loading ? wr_on : pend_we;
    wire [10:0] ram_waddr = loading ? wr_addr : pend_addr;
    wire [1:0] ram_wdata = loading ? rom_q : pend_data;

    always @(posedge clk)
        if (ram_we)
            ram[ram_waddr] <= ram_wdata;

    // ---- asynchronous read ports (a pending write is forwarded) ----
    wire fwd_r = pend_we && !loading && (raddr_r == pend_addr);
    wire fwd_p = pend_we && !loading && (raddr_p == pend_addr);
    wire fwd_e = pend_we && !loading && (raddr_e == pend_addr);
    assign rdata_r = fwd_r ? pend_data : ram[raddr_r];
    assign rdata_p = fwd_p ? pend_data : ram[raddr_p];
    assign rdata_e = fwd_e ? pend_data : ram[raddr_e];

    assign pellets_left = loading ? 10'd1023 : count;
endmodule
