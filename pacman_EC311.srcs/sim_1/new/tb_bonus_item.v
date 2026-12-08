`timescale 1ns / 1ps
// tb_bonus_item: tile_map (Mrs. Munch maze A, slot 6: tunnel rows 3 and 23,
// or maze C, slot 8: rows 2 and 19) + bonus_item, with a fast frame_tick and
// a fake player. Checked every frame while an item is out: it never overlaps a
// wall or the pen door, moves exactly 1 px per frame (0 while frozen), and
// draw_y is 0..3 px above item_y (the bounce, which must really bounce).
//   1. 40 items on level 1 with the player out of the way: each enters at a
//      tunnel mouth (row 3 / 23, x 0 or 432, heading into the maze), passes
//      above and below the pen, and leaves at a tunnel mouth different from
//      the one it came in by (always at a mouth: the routes never get lost);
//      every mouth is used for entry and for exit
//   2. kind and points per level: levels 1..7 -> kinds 0..6 = 100, 200, 500,
//      700, 1000, 2000, 5000; level 8+ -> random kinds, at least 5 different
//   3. eaten: the player steps onto the item -> one eaten pulse with the
//      item's points, the item is gone
//   4. a second request while an item is out waits, then comes out
//   5. respawn removes the item but keeps a waiting request; load_level and
//      en = 0 clear everything; freeze stops it
//   6. maze C (other tunnel rows): entries on rows 2 / 19 only
module tb_bonus_item;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;
    reg [6:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 7'd127);

    reg        en = 1'b1, freeze = 1'b0, respawn = 1'b0, load_level = 1'b0, spawn = 1'b0;
    reg [3:0]  level = 4'd1;
    reg [3:0]  maze_sel = 4'd6;
    reg [4:0]  tun_a = 5'd3, tun_b = 5'd23;
    reg [9:0]  plx = 0;
    reg [8:0]  ply = 0;                  // row 0 is wall: the player is "away"
    wire        active, eaten;
    wire [9:0]  ix;
    wire [8:0]  iy, dy;
    wire [2:0]  kind;
    wire [12:0] points;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(load_level), .maze_sel(maze_sel),
        .we(1'b0), .waddr(11'd0), .wdata(2'd0),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(11'd0), .rdata_p(),
        .raddr_e(11'd0), .rdata_e(), .pellets_left()
    );
    bonus_item dut (
        .clk(clk), .rst(rst), .en(en), .frame_tick(frame_tick), .freeze(freeze),
        .respawn(respawn), .load_level(load_level), .spawn(spawn), .level(level),
        .maze_sel(maze_sel), .tun_a(tun_a), .tun_b(tun_b), .player_x(plx), .player_y(ply),
        .active(active), .item_x(ix), .item_y(iy), .draw_y(dy), .kind(kind),
        .eaten(eaten), .points(points)
    );

    integer errors = 0;
    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 64 + (c % 28)];
    endfunction
    function bad_tile(input integer r, input integer c);
        bad_tile = tile(r, c) == 1 || (r == 11 && (c % 28 == 13 || c % 28 == 14));
    endfunction
    function integer step(input integer a, input integer b);
        integer d;
        begin d = (a > b) ? a - b : b - a; step = (d > 224) ? 448 - d : d; end
    endfunction

    // ---- per-frame checks ----
    integer lx = 0, ly = 0, r0, r1, c0, c1, lifts = 0, n_eaten = 0;
    reg     was_active = 1'b0, fz_seen = 1'b0;
    // freeze as bonus_item saw it on the last frame_tick (posedge frame_tick
    // comes one clk before the clk edge that acts on it)
    always @(posedge clk) if (frame_tick) fz_seen <= freeze;
    reg     above = 1'b0, below = 1'b0;     // passed above / below the pen this trip
    reg [12:0] last_points = 0;
    always @(negedge clk) if (eaten) begin n_eaten = n_eaten + 1; last_points = points; end
    always @(posedge frame_tick) begin
        if (active && !u_tiles.loading) begin
            r0 = iy >> 4; r1 = (iy + 15) >> 4; c0 = ix >> 4; c1 = (ix + 15) >> 4;
            if (bad_tile(r0, c0) || bad_tile(r0, c1) || bad_tile(r1, c0) || bad_tile(r1, c1)) begin
                $display("ERROR %0t: item at x=%0d y=%0d overlaps a wall or the door", $time, ix, iy);
                errors = errors + 1;
            end
            if (iy - dy > 3 || dy > iy) begin
                $display("ERROR %0t: draw_y %0d for item_y %0d", $time, dy, iy); errors = errors + 1;
            end
            if (iy != dy) lifts = lifts + 1;
            if (was_active && step(ix, lx) + step(iy, ly) != (fz_seen ? 0 : 1)) begin
                $display("ERROR %0t: item moved %0d px in a frame (frozen %b)", $time,
                         step(ix, lx) + step(iy, ly), fz_seen);
                errors = errors + 1;
            end
            if (iy == 10 * 16 && ix >= 12 * 16 && ix <= 15 * 16) above = 1'b1;
            if (iy == 15 * 16 && ix >= 12 * 16 && ix <= 15 * 16) below = 1'b1;
        end
        was_active = active;
        lx = ix; ly = iy;
    end

    task frames(input integer n);
        repeat (n) @(posedge frame_tick);
    endtask
    task pulse_spawn; begin @(negedge clk); spawn = 1; @(negedge clk); spawn = 0; end endtask
    // request an item and wait until it is out (it comes out on a frame_tick)
    task spawn_wait;
        begin
            pulse_spawn;
            fork : w
                begin wait (active); disable w; end
                begin frames(3); disable w; end
            join
            @(negedge clk);
        end
    endtask
    // mouth number of an item position: {row is tun_b, right side}; 4 = not a mouth
    function integer mouth(input integer x, input integer y);
        if (y == tun_a * 16 && x == 0) mouth = 0;
        else if (y == tun_a * 16 && x == 432) mouth = 1;
        else if (y == tun_b * 16 && x == 0) mouth = 2;
        else if (y == tun_b * 16 && x == 432) mouth = 3;
        else mouth = 4;
    endfunction

    integer n, f, m_in, m_out, max_life = 0, min_life = 99999, kinds;
    reg [3:0] entries, exits = 4'b0000;
    reg [7:0] kinds_seen;
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        frames(2);
        if (active) begin $display("ERROR: item out without a request"); errors = errors + 1; end

        // ---- 1. trips ----
        entries = 0;
        for (n = 0; n < 40; n = n + 1) begin
            spawn_wait;
            m_in = mouth(ix, iy);
            if (!active || m_in == 4 || dut.dir != ((m_in & 1) ? 2'd3 : 2'd1)) begin
                $display("ERROR trip %0d: did not enter at a tunnel mouth heading in (x=%0d y=%0d)", n, ix, iy);
                errors = errors + 1;
            end
            if (m_in < 4) entries[m_in] = 1'b1;
            above = 0; below = 0; f = 0;
            while (active && f < 6000) begin
                @(posedge frame_tick); f = f + 1;
            end
            @(negedge clk);
            m_out = mouth(lx, ly);
            if (f > max_life) max_life = f;
            if (f < min_life) min_life = f;
            if (m_out < 4) exits[m_out] = 1'b1;
            if (active || !above || !below) begin
                $display("ERROR trip %0d: still out %b, above the pen %b, below %b", n, active, above, below);
                errors = errors + 1;
            end
            if (m_out == 4) begin
                $display("ERROR trip %0d: left away from a tunnel mouth, x=%0d y=%0d", n, lx, ly);
                errors = errors + 1;
            end else if (m_out == m_in) begin
                $display("ERROR trip %0d: left by the mouth it came in by (%0d)", n, m_in);
                errors = errors + 1;
            end
            if (n < 3)
                $display("trip %0d: in at mouth %0d, out at mouth %0d (x=%0d y=%0d), %0d frames", n, m_in, m_out, lx, ly, f);
        end
        $display("40 trips: entry mouths used %b, exit mouths used %b, trips took %0d..%0d frames, bounce on %0d frames",
                 entries, exits, min_life, max_life, lifts);
        if (entries != 4'b1111 || exits != 4'b1111) begin
            $display("ERROR: not every tunnel mouth used for entry and exit"); errors = errors + 1;
        end
        if (lifts < 100) begin $display("ERROR: the item does not bounce"); errors = errors + 1; end

        // ---- 2. kinds and points per level, 3. eaten ----
        for (n = 1; n <= 7; n = n + 1) begin
            level = n;
            spawn_wait; frames(2); @(negedge clk);
            if (kind != n - 1) begin $display("ERROR: level %0d gave kind %0d", n, kind); errors = errors + 1; end
            f = n_eaten;
            plx = ix; ply = iy;                     // the player steps onto it
            frames(2); @(negedge clk);
            plx = 0; ply = 0;
            if (active || n_eaten != f + 1 ||
                last_points != ((n == 1) ? 100 : (n == 2) ? 200 : (n == 3) ? 500 : (n == 4) ? 700 :
                                (n == 5) ? 1000 : (n == 6) ? 2000 : 5000)) begin
                $display("ERROR: level %0d item eaten: active %b, pulses %0d, points %0d", n, active, n_eaten - f, last_points);
                errors = errors + 1;
            end
        end
        kinds_seen = 0;
        for (n = 0; n < 24; n = n + 1) begin
            level = 8 + (n % 8);
            spawn_wait;
            kinds_seen[kind] = 1'b1;
            if (kind > 6) begin $display("ERROR: kind %0d", kind); errors = errors + 1; end
            plx = ix; ply = iy; frames(2); plx = 0; ply = 0;
            if (active) begin $display("ERROR: level %0d item not eaten", level); errors = errors + 1; end
        end
        kinds = 0;
        for (n = 0; n < 8; n = n + 1) kinds = kinds + kinds_seen[n];
        $display("levels 8+: kinds seen %b", kinds_seen);
        if (kinds < 5) begin $display("ERROR: level 8+ items are not random"); errors = errors + 1; end
        level = 1;

        // ---- 4. a second request waits ----
        pulse_spawn; frames(10);
        pulse_spawn; frames(5);
        if (!active || dut.pending != 1) begin $display("ERROR: second request should wait"); errors = errors + 1; end
        f = 0; while (active && f < 6000) begin frames(1); f = f + 1; end
        frames(2);
        if (!active || dut.pending != 0) begin $display("ERROR: waiting item did not come out"); errors = errors + 1; end

        // ---- 5. freeze, respawn, load_level, en ----
        @(negedge clk); freeze = 1; frames(20);           // (the per-frame check wants 0 px)
        @(negedge clk); freeze = 0; frames(3);
        pulse_spawn; frames(2);
        @(negedge clk); respawn = 1; @(negedge clk); respawn = 0;
        if (active || dut.pending != 1) begin $display("ERROR: respawn: item should go, request stay"); errors = errors + 1; end
        frames(2);
        if (!active) begin $display("ERROR: waiting request after respawn did not come out"); errors = errors + 1; end
        pulse_spawn;
        @(negedge clk); load_level = 1; @(negedge clk); load_level = 0;
        wait (!u_tiles.loading); frames(3);
        if (active || dut.pending != 0) begin $display("ERROR: load_level should clear everything"); errors = errors + 1; end
        en = 0; pulse_spawn; frames(3);
        if (active) begin $display("ERROR: item while en = 0"); errors = errors + 1; end
        en = 1; frames(3);
        if (active) begin $display("ERROR: request made while en = 0 was kept"); errors = errors + 1; end

        // ---- 6. maze C ----
        maze_sel = 4'd8; tun_a = 5'd2; tun_b = 5'd19;
        @(negedge clk); load_level = 1; @(negedge clk); load_level = 0;
        wait (!u_tiles.loading); frames(2);
        entries = 0;
        for (n = 0; n < 12; n = n + 1) begin
            spawn_wait;
            m_in = mouth(ix, iy);
            if (m_in == 4) begin $display("ERROR maze C: entry x=%0d y=%0d", ix, iy); errors = errors + 1; end
            else entries[m_in] = 1'b1;
            f = 0; while (active && f < 6000) begin frames(1); f = f + 1; end
            if (active) begin $display("ERROR maze C: item never left"); errors = errors + 1; end
        end
        $display("maze C: entry mouths used %b", entries);

        if (errors == 0) $display("tb_bonus_item: PASS");
        else             $display("tb_bonus_item: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
