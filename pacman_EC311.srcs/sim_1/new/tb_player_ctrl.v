`timescale 1ns / 1ps
// tb_player_ctrl: tile_map (the real maze) + player_ctrl, fast frame_tick.
//   1. no button: the player stays on its start tile (row 21, col 13)
//   2. hold LEFT: eats cols 13..9 (5 pellets, 5 eat_pellet pulses), stops at the wall
//   3. pre-turn buffering: going right from col 9, UP is pressed early; the
//      player keeps going and turns up at the first opening (col 18)
//   4. turning around between tiles
//   5. tunnel (second player starting in the tunnel, row 13 col 3): holding
//      LEFT it wraps x 0 -> 447 and stops against the wall at col 21
//   6. 20000 frames of random buttons: never inside a wall or the pen door,
//      pellets_left always matches the map, every eaten pellet gave one pulse
module tb_player_ctrl;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [4:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 5'd31);

    reg up = 0, down = 0, left = 0, right = 0;
    reg respawn = 0, freeze = 1;      // frozen while the maze loads, like the real game

    // ---- player A on the normal start tile ----
    wire [9:0] raddr_p, waddr, pellets_left;
    wire [1:0] rdata_p, wdata;
    wire       we, eat_pellet, eat_power, anim, moving;
    wire [8:0] x, y;
    wire [1:0] dir;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(1'b0), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(10'd0), .rdata_r(), .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(10'd0), .rdata_e(), .pellets_left(pellets_left)
    );
    player_ctrl dut (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .btn_up(up), .btn_down(down), .btn_left(left), .btn_right(right),
        .raddr_p(raddr_p), .rdata_p(rdata_p), .we(we), .waddr(waddr), .wdata(wdata),
        .player_x(x), .player_y(y), .player_dir(dir), .anim_frame(anim),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .moving(moving)
    );

    // ---- player B starting in the tunnel ----
    reg tleft = 0;
    wire [9:0] raddr_b, waddr_b, pellets_b;
    wire [1:0] rdata_b, wdata_b;
    wire       we_b, moving_b;
    wire [8:0] xb, yb;
    tile_map u_tiles_b (
        .clk(clk), .rst(rst), .load_level(1'b0), .we(we_b), .waddr(waddr_b), .wdata(wdata_b),
        .raddr_r(10'd0), .rdata_r(), .raddr_p(raddr_b), .rdata_p(rdata_b),
        .raddr_e(10'd0), .rdata_e(), .pellets_left(pellets_b)
    );
    player_ctrl #(.START_ROW(5'd13), .START_COL(5'd3)) dut_b (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(1'b0), .btn_left(tleft), .btn_right(1'b0),
        .raddr_p(raddr_b), .rdata_p(rdata_b), .we(we_b), .waddr(waddr_b), .wdata(wdata_b),
        .player_x(xb), .player_y(yb), .player_dir(), .anim_frame(),
        .eat_pellet(), .eat_power(), .moving(moving_b)
    );

    integer errors = 0;
    integer pulses = 0;
    always @(posedge clk) if (eat_pellet || eat_power) pulses = pulses + 1;

    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 32 + (c % 28)];
    endfunction
    function is_door(input integer r, input integer c);
        is_door = (r == 11) && (c == 13 || c == 14);
    endfunction

    // check every frame, after the player has finished its moves
    integer r0, c0, r1, c1, k, cnt, start_pellets;
    always @(posedge clk) begin
        if (div == 5'd20 && !rst && !u_tiles.loading) begin
            r0 = y >> 4;  r1 = (y + 15) >> 4;
            c0 = x >> 4;  c1 = ((x + 15) >> 4) % 28;     // wraps in the tunnel
            if (tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1 ||
                is_door(r0, c0) || is_door(r0, c1) || is_door(r1, c0) || is_door(r1, c1)) begin
                $display("ERROR %0t: player at x=%0d y=%0d overlaps a wall or the door", $time, x, y);
                errors = errors + 1;
            end
            if (x[3:0] != 0 && y[3:0] != 0) begin
                $display("ERROR %0t: off the grid in both axes x=%0d y=%0d", $time, x, y);
                errors = errors + 1;
            end
            cnt = 0;
            for (k = 0; k < 1024; k = k + 1) cnt = cnt + u_tiles.ram[k][1];
            if (cnt != pellets_left) begin
                $display("ERROR %0t: pellets_left=%0d but the map has %0d", $time, pellets_left, cnt);
                errors = errors + 1;
            end
        end
    end

    task frames(input integer n);
        repeat (n) begin @(posedge frame_tick); repeat (12) @(posedge clk); end
    endtask

    integer seed = 311, f, b, wrapped = 0;
    reg [8:0] last_xb;
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        freeze = 0;
        start_pellets = pellets_left;
        $display("start: row %0d col %0d, pellets_left=%0d", y >> 4, x >> 4, pellets_left);

        // 1
        frames(10);
        if (x != 13 * 16 || y != 21 * 16 || moving) begin
            $display("ERROR: moved with no button"); errors = errors + 1;
        end
        // the start tile's pellet is eaten even standing still
        if (pellets_left != start_pellets - 1) begin
            $display("ERROR: start tile pellet not eaten"); errors = errors + 1;
        end

        // 2
        left = 1; frames(40); left = 0;
        $display("after LEFT: row %0d col %0d moving=%0d eaten=%0d pulses=%0d",
                 y >> 4, x >> 4, moving, start_pellets - pellets_left, pulses);
        if (x != 9 * 16 || y != 21 * 16 || moving) begin
            $display("ERROR: expected to stop at row 21 col 9"); errors = errors + 1;
        end
        if (start_pellets - pellets_left != 5 || pulses != 5) begin
            $display("ERROR: expected 5 pellets and 5 pulses"); errors = errors + 1;
        end

        // 3
        right = 1; frames(1); right = 0;
        frames(2);
        up = 1; frames(1); up = 0;            // pressed early, between tiles
        frames(100);
        $display("after RIGHT then early UP: row %0d col %0d (x=%0d y=%0d)", y >> 4, x >> 4, x, y);
        if (x != 18 * 16 || y >= 21 * 16) begin
            $display("ERROR: buffered UP should turn at col 18"); errors = errors + 1;
        end

        // 4
        down = 1; frames(1); down = 0;
        frames(3);
        if (dir != 2'd2 || y[3:0] == 0) begin
            $display("ERROR: expected moving down between tiles, y=%0d dir=%0d", y, dir); errors = errors + 1;
        end
        up = 1; frames(1); up = 0;
        if (dir != 2'd0) begin $display("ERROR: did not turn around between tiles"); errors = errors + 1; end
        frames(20);

        // 5
        last_xb = xb;
        tleft = 1;
        for (f = 0; f < 200; f = f + 1) begin
            frames(1);
            if (last_xb < 16 && xb > 400) wrapped = 1;
            last_xb = xb;
        end
        tleft = 0;
        $display("tunnel: wrapped=%0d, stopped at row %0d col %0d moving=%0d", wrapped, yb >> 4, xb >> 4, moving_b);
        if (!wrapped || xb != 21 * 16 || yb != 13 * 16 || moving_b) begin
            $display("ERROR: tunnel player should wrap and stop at row 13 col 21"); errors = errors + 1;
        end

        // freeze: nothing moves
        right = 1; freeze = 1; frames(10); right = 0;
        b = x;
        frames(10);
        if (x != b) begin $display("ERROR: moved while frozen"); errors = errors + 1; end
        freeze = 0;

        // 6
        pulses = start_pellets - pellets_left;
        for (f = 0; f < 20000; f = f + 1) begin
            if (($random(seed) & 15) == 0) begin
                b = $random(seed) & 3;
                {up, down, left, right} = 4'b1000 >> b;
            end else
                {up, down, left, right} = 4'b0000;
            frames(1);
        end
        $display("random walk: ate %0d of %0d pellets, %0d eat pulses",
                 start_pellets - pellets_left, start_pellets, pulses);
        if (pulses != start_pellets - pellets_left) begin
            $display("ERROR: eat pulses do not match pellets eaten"); errors = errors + 1;
        end

        // respawn
        @(negedge clk); respawn = 1; @(negedge clk); respawn = 0;
        if (x != 13 * 16 || y != 21 * 16 || moving) begin $display("ERROR: respawn"); errors = errors + 1; end

        if (errors == 0) $display("tb_player_ctrl: PASS");
        else             $display("tb_player_ctrl: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
