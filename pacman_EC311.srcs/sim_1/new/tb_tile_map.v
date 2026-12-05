`timescale 1ns / 1ps
// tb_tile_map: power-up load, async read ports, pellets_left counting on writes,
// eating every pellet down to 0, writes ignored during load_level, and reload.
module tb_tile_map;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg        rst = 1'b0, load = 1'b0, we = 1'b0;
    reg  [9:0] waddr = 10'd0;
    reg  [1:0] wdata = 2'd0;
    reg  [9:0] ra_r = 10'd0, ra_p = 10'd0, ra_e = 10'd0;
    wire [1:0] rd_r, rd_p, rd_e;
    wire [9:0] pl;

    tile_map dut (
        .clk(clk), .rst(rst), .load_level(load),
        .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(ra_r), .rdata_r(rd_r),
        .raddr_p(ra_p), .rdata_p(rd_p),
        .raddr_e(ra_e), .rdata_e(rd_e),
        .pellets_left(pl)
    );

    reg [1:0] golden [0:1023];
    integer i, total, errors = 0;
    integer a_pellet, a_power, a_wall, a_empty;

    task check(input [255:0] what, input integer got, input integer want);
        if (got !== want) begin
            $display("ERROR: %0s = %0d (want %0d)", what, got, want);
            errors = errors + 1;
        end
    endtask

    task write_tile(input [9:0] a, input [1:0] d);
        begin
            @(negedge clk); we = 1'b1; waddr = a; wdata = d;
            @(negedge clk); we = 1'b0;
        end
    endtask

    task wait_load;   // a load takes 1024 clks
        repeat (1030) @(posedge clk);
    endtask

    task check_all_reads;
        for (i = 0; i < 1024; i = i + 1) begin
            ra_r = i; ra_p = 1023 - i; ra_e = i; #1;
            if (rd_r !== golden[i] || rd_p !== golden[1023 - i] || rd_e !== golden[i]) begin
                $display("ERROR: read mismatch at %0d", i); errors = errors + 1;
            end
        end
    endtask

    initial begin
        $readmemh("maze.mem", golden);
        total = 0; a_pellet = -1; a_power = -1; a_wall = -1; a_empty = -1;
        for (i = 0; i < 1024; i = i + 1) begin
            if (golden[i][1]) total = total + 1;
            if (golden[i] == 2'd2 && a_pellet < 0) a_pellet = i;
            if (golden[i] == 2'd3 && a_power  < 0) a_power  = i;
            if (golden[i] == 2'd1 && a_wall   < 0) a_wall   = i;
            if (golden[i] == 2'd0 && a_empty  < 0) a_empty  = i;
        end
        $display("maze.mem: %0d pellet tiles", total);

        // 1) power-up load runs by itself; pellets_left is held at 1023 meanwhile
        #1 check("pellets_left during power-up load", pl, 1023);
        wait_load;
        check("pellets_left after power-up load", pl, total);
        check_all_reads;

        // 2) single writes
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
        for (i = 0; i < 1024; i = i + 1)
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

        if (errors == 0) $display("tb_tile_map PASS");
        else             $display("tb_tile_map FAIL: %0d errors", errors);
        $finish;
    end
endmodule
