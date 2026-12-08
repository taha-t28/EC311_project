`timescale 1ns / 1ps
// tb_tile_map: power-up load, async read ports, pellets_left counting on writes,
// eating every pellet down to 0, writes ignored during load_level, and reload.
// Writes are registered: in the clk after a write all three read ports already
// show the new tile (forwarded), pellets_left changes one clk after that.
// Maze slots: loading slots 1..9 (standard Easy/Impossible, XL, XL Easy/
// Impossible, Mrs. Munch A..D) gives exactly that slot of mazes.mem, and slot
// 0 again afterwards. Power-up counts: standard 4 / Easy 6 / Impossible 0,
// XL 6 / 8 / 0. Addresses are {row[4:0], col[5:0]}, 2048 tiles.
module tb_tile_map;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg        rst = 1'b0, load = 1'b0, we = 1'b0;
    reg  [3:0] sel = 4'd0;
    reg  [10:0] waddr = 11'd0;
    reg  [1:0] wdata = 2'd0;
    reg  [10:0] ra_r = 11'd0, ra_p = 11'd0, ra_e = 11'd0;
    wire [1:0] rd_r, rd_p, rd_e;
    wire [9:0] pl;

    tile_map dut (
        .clk(clk), .rst(rst), .load_level(load), .maze_sel(sel),
        .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(ra_r), .rdata_r(rd_r),
        .raddr_p(ra_p), .rdata_p(rd_p),
        .raddr_e(ra_e), .rdata_e(rd_e),
        .pellets_left(pl)
    );

    reg [1:0] golden [0:2047];
    integer i, total, errors = 0;
    reg [1:0] roms [0:32767];
    integer s;
    // golden = slot n of mazes.mem (same {row, col[5:0]} order as tile_map)
    task golden_slot(input integer n);
        integer a;
        begin
            total = 0;
            for (a = 0; a < 2048; a = a + 1) begin
                golden[a] = roms[n * 2048 + a];
                if (golden[a][1]) total = total + 1;
            end
        end
    endtask
    integer a_pellet, a_power, a_wall, a_empty;
    function integer powers(input integer n);
        integer a;
        begin
            powers = 0;
            for (a = 0; a < 2048; a = a + 1) if (roms[n * 2048 + a] == 2'd3) powers = powers + 1;
        end
    endfunction

    task check(input [255:0] what, input integer got, input integer want);
        if (got !== want) begin
            $display("ERROR: %0s = %0d (want %0d)", what, got, want);
            errors = errors + 1;
        end
    endtask

    // a write, then one more clk so pellets_left has followed it
    task write_tile(input [10:0] a, input [1:0] d);
        begin
            @(negedge clk); we = 1'b1; waddr = a; wdata = d;
            @(negedge clk); we = 1'b0;
            @(negedge clk);
        end
    endtask

    task wait_load;   // a load takes 2048 clks (+ 2 for the ROM read)
        repeat (2054) @(posedge clk);
    endtask

    task check_all_reads;
        for (i = 0; i < 2048; i = i + 1) begin
            ra_r = i; ra_p = 2047 - i; ra_e = i; #1;
            if (rd_r !== golden[i] || rd_p !== golden[2047 - i] || rd_e !== golden[i]) begin
                $display("ERROR: read mismatch at %0d", i); errors = errors + 1;
            end
        end
    endtask

    initial begin
        $readmemh("mazes.mem", roms);
        golden_slot(0);
        total = 0; a_pellet = -1; a_power = -1; a_wall = -1; a_empty = -1;
        for (i = 0; i < 2048; i = i + 1) begin
            if (golden[i][1]) total = total + 1;
            if (golden[i] == 2'd2 && a_pellet < 0) a_pellet = i;
            if (golden[i] == 2'd3 && a_power  < 0) a_power  = i;
            if (golden[i] == 2'd1 && a_wall   < 0) a_wall   = i;
            if (golden[i] == 2'd0 && a_empty  < 0) a_empty  = i;
        end
        $display("mazes.mem slot 0: %0d pellet tiles", total);

        // 1) power-up load runs by itself; pellets_left is held at 1023 meanwhile
        #1 check("pellets_left during power-up load", pl, 1023);
        wait_load;
        check("pellets_left after power-up load", pl, total);
        check_all_reads;

        // 2) single writes
        // the clk after a write: every read port forwards the new tile already,
        // pellets_left still has the old count; one clk later it follows
        ra_r = a_power; ra_p = a_power; ra_e = a_power;
        @(negedge clk); we = 1'b1; waddr = a_power; wdata = 2'd0;
        @(negedge clk); we = 1'b0;
        check("forwarded read (renderer port)", rd_r, 0);
        check("forwarded read (player port)", rd_p, 0);
        check("forwarded read (enemy port)", rd_e, 0);
        check("pellets_left the clk after a write", pl, total);
        @(negedge clk);
        check("pellets_left two clks after a write", pl, total - 1);
        check("read once written", rd_p, 0);
        write_tile(a_power, 2'd3);   check("power pellet back", pl, total);
        write_tile(a_pellet, 2'd0);  check("eat a pellet", pl, total - 1);
        ra_r = a_pellet; #1 check("async read after write", rd_r, 0);
        write_tile(a_power, 2'd0);   check("eat a power pellet", pl, total - 2);
        write_tile(a_wall, 2'd0);    check("clear a wall (no change)", pl, total - 2);
        write_tile(a_wall, 2'd1);
        write_tile(a_empty, 2'd2);   check("add a pellet", pl, total - 1);
        write_tile(a_empty, 2'd3);   check("pellet -> power (no change)", pl, total - 1);
        write_tile(a_empty, 2'd0);   check("remove it again", pl, total - 2);
        write_tile(a_pellet, 2'd0);  check("eat an already-empty tile", pl, total - 2);

        // 3) eat everything -> level clear
        for (i = 0; i < 2048; i = i + 1)
            if (golden[i][1]) write_tile(i, 2'd0);
        check("pellets_left after eating all", pl, 0);

        // 4) load_level restores the maze; writes during the load are ignored
        @(negedge clk); load = 1'b1; @(negedge clk); load = 1'b0;
        #1 check("pellets_left during load_level", pl, 1023);
        write_tile(a_wall, 2'd0);    // ignored
        wait_load;
        check("pellets_left after load_level", pl, total);
        check_all_reads;

        // 5) rst also reloads
        write_tile(a_pellet, 2'd0);
        @(negedge clk); rst = 1'b1; @(negedge clk); rst = 1'b0;
        wait_load;
        check("pellets_left after rst", pl, total);
        check_all_reads;

        // 6) other maze slots
        for (s = 1; s < 10; s = s + 1) begin
            golden_slot(s);
            @(negedge clk); sel = s; load = 1'b1; @(negedge clk); load = 1'b0;
            wait_load;
            check("pellets_left after loading a slot", pl, total);
            check_all_reads;
        end
        // power pellets per slot: Easy has 2 more, Impossible none
        check("power pellets in slot 0 (standard)",   powers(0), 4);
        check("power pellets in slot 1 (Easy)",       powers(1), 6);
        check("power pellets in slot 2 (Impossible)", powers(2), 0);
        check("power pellets in slot 3 (XL)",         powers(3), 6);
        check("power pellets in slot 4 (XL Easy)",    powers(4), 8);
        check("power pellets in slot 5 (XL Imp.)",    powers(5), 0);
        // XL is 39 columns: col 38 is used, cols 39..63 are empty
        golden_slot(3); i = 0;
        for (s = 0; s < 2048; s = s + 1) if (s % 64 == 38 && golden[s] == 2'd1) i = i + 1;
        if (i == 0) begin $display("ERROR: XL col 38 has no walls"); errors = errors + 1; end
        i = 0;
        for (s = 0; s < 2048; s = s + 1) if (s % 64 > 38 && golden[s] != 2'd0) i = i + 1;
        check("XL tiles beyond col 38", i, 0);
        // back to slot 0
        golden_slot(0);
        @(negedge clk); sel = 0; load = 1'b1; @(negedge clk); load = 1'b0;
        wait_load;
        check("pellets_left back on slot 0", pl, total);
        check_all_reads;

        if (errors == 0) $display("tb_tile_map PASS");
        else             $display("tb_tile_map FAIL: %0d errors", errors);
        $finish;
    end
endmodule
