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
//   XL (xl = 1, maze slot 3, 39 columns), alongside the above:
//   7. player C gets the same buttons as A: starts on (21,19), never inside a
//      wall or the XL door (11,19), pellets_left matches, pulses match, and a
//      respawn puts it back on (21,19)
//   8. player D starts in the XL tunnel (row 13, col 3): holding LEFT it wraps
//      x 0 -> 623 and stops at the first wall west of col 38
//   Mrs. Munch maze A (slot 6), two tunnel rows:
//   9. player E starts on row 3 col 1 and holds LEFT: wraps x 0 -> 447 and
//      stops at col 26; player F starts on row 23 col 26 and holds RIGHT:
//      wraps x 447 -> 0 and stops at col 1
//   SUPER SPECIAL (standard maze), player G from row 1 col 1 holding DOWN:
//  10. no_power: walks over the power-up at (3,1) without eating it
//  11. hold: no steps while held, moves on after
//  12. tp_go to spot 3: lands on (19,26), same direction, power-up kept
//  13. magnet: the 5 x 5 tiles round (19,26) are swept clean, one pulse per
//      pellet / power-up, pellets_left matches
module tb_player_ctrl;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [4:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 5'd31);

    reg up = 0, down = 0, left = 0, right = 0;
    reg respawn = 0, freeze = 1;      // frozen while the maze loads, like the real game

    // ---- player A on the normal start tile ----
    wire [10:0] raddr_p, waddr;
    wire [9:0] pellets_left;
    wire [1:0] rdata_p, wdata;
    wire       we, eat_pellet, eat_power, anim, moving;
    wire [9:0] x;
    wire [8:0] y;
    wire [1:0] dir;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .maze_sel(4'd0), .load_level(1'b0), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(11'd0), .rdata_e(), .pellets_left(pellets_left)
    );
    player_ctrl dut (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b0), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .btn_up(up), .btn_down(down), .btn_left(left), .btn_right(right),
        .raddr_p(raddr_p), .rdata_p(rdata_p), .we(we), .waddr(waddr), .wdata(wdata),
        .player_x(x), .player_y(y), .player_dir(dir), .anim_frame(anim),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .moving(moving)
    );

    // ---- player B starting in the tunnel ----
    reg tleft = 0;
    wire [10:0] raddr_b, waddr_b;
    wire [9:0] pellets_b;
    wire [1:0] rdata_b, wdata_b;
    wire       we_b, moving_b;
    wire [9:0] xb;
    wire [8:0] yb;
    tile_map u_tiles_b (
        .clk(clk), .rst(rst), .maze_sel(4'd0), .load_level(1'b0), .we(we_b), .waddr(waddr_b), .wdata(wdata_b),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_b), .rdata_p(rdata_b),
        .raddr_e(11'd0), .rdata_e(), .pellets_left(pellets_b)
    );
    player_ctrl #(.START_ROW(5'd13), .START_COL(6'd3)) dut_b (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b0), .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(1'b0), .btn_left(tleft), .btn_right(1'b0),
        .raddr_p(raddr_b), .rdata_p(rdata_b), .we(we_b), .waddr(waddr_b), .wdata(wdata_b),
        .player_x(xb), .player_y(yb), .player_dir(), .anim_frame(),
        .eat_pellet(), .eat_power(), .moving(moving_b)
    );

    // ---- player C: XL maze, same buttons as A ----
    wire [10:0] raddr_c, waddr_c;
    wire [9:0] pellets_c;
    wire [1:0] rdata_c, wdata_c;
    wire       we_c, eat_c, eatp_c, moving_c;
    wire [9:0] xc;
    wire [8:0] yc;
    tile_map u_tiles_c (
        .clk(clk), .rst(rst), .maze_sel(4'd3), .load_level(1'b0), .we(we_c), .waddr(waddr_c), .wdata(wdata_c),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_c), .rdata_p(rdata_c),
        .raddr_e(11'd0), .rdata_e(), .pellets_left(pellets_c)
    );
    player_ctrl dut_c (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b1), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .btn_up(up), .btn_down(down), .btn_left(left), .btn_right(right),
        .raddr_p(raddr_c), .rdata_p(rdata_c), .we(we_c), .waddr(waddr_c), .wdata(wdata_c),
        .player_x(xc), .player_y(yc), .player_dir(), .anim_frame(),
        .eat_pellet(eat_c), .eat_power(eatp_c), .moving(moving_c)
    );

    // ---- player D: XL tunnel ----
    wire [10:0] raddr_d, waddr_d;
    wire [1:0] rdata_d, wdata_d;
    wire       we_d, moving_d;
    wire [9:0] xd;
    wire [8:0] yd;
    tile_map u_tiles_d (
        .clk(clk), .rst(rst), .maze_sel(4'd3), .load_level(1'b0), .we(we_d), .waddr(waddr_d), .wdata(wdata_d),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_d), .rdata_p(rdata_d),
        .raddr_e(11'd0), .rdata_e(), .pellets_left()
    );
    player_ctrl #(.START_ROW(5'd13), .XL_START_COL(6'd3)) dut_d (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b1), .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(1'b0), .btn_left(tleft), .btn_right(1'b0),
        .raddr_p(raddr_d), .rdata_p(rdata_d), .we(we_d), .waddr(waddr_d), .wdata(wdata_d),
        .player_x(xd), .player_y(yd), .player_dir(), .anim_frame(),
        .eat_pellet(), .eat_power(), .moving(moving_d)
    );

    // ---- players E and F: Mrs. Munch maze A, tunnel rows 3 and 23 ----
    wire [10:0] raddr_e, waddr_e, raddr_f, waddr_f;
    wire [1:0]  rdata_e, wdata_e, rdata_f, wdata_f;
    wire        we_e, we_f, moving_e, moving_f;
    wire [9:0]  xe, xf;
    wire [8:0]  ye, yf;
    tile_map u_tiles_e (
        .clk(clk), .rst(rst), .maze_sel(4'd6), .load_level(1'b0), .we(we_e), .waddr(waddr_e), .wdata(wdata_e),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_e), .rdata_p(rdata_e),
        .raddr_e(11'd0), .rdata_e(), .pellets_left()
    );
    player_ctrl #(.START_ROW(5'd3), .START_COL(6'd1)) dut_e (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b0), .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(1'b0), .btn_left(tleft), .btn_right(1'b0),
        .raddr_p(raddr_e), .rdata_p(rdata_e), .we(we_e), .waddr(waddr_e), .wdata(wdata_e),
        .player_x(xe), .player_y(ye), .player_dir(), .anim_frame(),
        .eat_pellet(), .eat_power(), .moving(moving_e)
    );
    tile_map u_tiles_f (
        .clk(clk), .rst(rst), .maze_sel(4'd6), .load_level(1'b0), .we(we_f), .waddr(waddr_f), .wdata(wdata_f),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_f), .rdata_p(rdata_f),
        .raddr_e(11'd0), .rdata_e(), .pellets_left()
    );
    player_ctrl #(.START_ROW(5'd23), .START_COL(6'd26)) dut_f (
        .no_power(1'b0), .hold(1'b0), .tp_go(1'b0), .tp_spot(2'd0), .magnet(1'b0),
        .clk(clk), .rst(rst), .xl(1'b0), .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(1'b0), .btn_left(1'b0), .btn_right(tleft),
        .raddr_p(raddr_f), .rdata_p(rdata_f), .we(we_f), .waddr(waddr_f), .wdata(wdata_f),
        .player_x(xf), .player_y(yf), .player_dir(), .anim_frame(),
        .eat_pellet(), .eat_power(), .moving(moving_f)
    );

    // ---- player G: SUPER SPECIAL inputs ----
    reg         g_down = 0, g_nopow = 1, g_hold = 0, g_tp = 0, g_mag = 0;
    reg  [1:0]  g_spot = 2'd0;
    wire [10:0] raddr_g, waddr_g;
    wire [9:0]  pellets_g;
    wire [1:0]  rdata_g, wdata_g, dir_g;
    wire        we_g, eat_g, eatp_g;
    wire [9:0]  xg;
    wire [8:0]  yg;
    tile_map u_tiles_g (
        .clk(clk), .rst(rst), .maze_sel(4'd0), .load_level(1'b0), .we(we_g), .waddr(waddr_g), .wdata(wdata_g),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_g), .rdata_p(rdata_g),
        .raddr_e(11'd0), .rdata_e(), .pellets_left(pellets_g)
    );
    player_ctrl #(.START_ROW(5'd1), .START_COL(6'd1)) dut_g (
        .no_power(g_nopow), .hold(g_hold), .tp_go(g_tp), .tp_spot(g_spot), .magnet(g_mag),
        .clk(clk), .rst(rst), .xl(1'b0), .frame_tick(frame_tick), .freeze(freeze), .respawn(1'b0),
        .btn_up(1'b0), .btn_down(g_down), .btn_left(1'b0), .btn_right(1'b0),
        .raddr_p(raddr_g), .rdata_p(rdata_g), .we(we_g), .waddr(waddr_g), .wdata(wdata_g),
        .player_x(xg), .player_y(yg), .player_dir(dir_g), .anim_frame(),
        .eat_pellet(eat_g), .eat_power(eatp_g), .moving()
    );
    integer g_pel = 0, g_pow = 0;
    always @(posedge clk) begin
        if (eat_g) g_pel = g_pel + 1;
        if (eatp_g) g_pow = g_pow + 1;
    end
    reg g_done = 1'b0;

    integer errors = 0;
    integer pulses = 0, pulses_c = 0;
    always @(posedge clk) if (eat_pellet || eat_power) pulses = pulses + 1;
    always @(posedge clk) if (eat_c || eatp_c) pulses_c = pulses_c + 1;

    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 64 + (c % 28)];
    endfunction
    function [1:0] tile_xl(input integer r, input integer c);
        tile_xl = u_tiles_c.ram[r * 64 + (c % 39)];
    endfunction
    function is_door_xl(input integer r, input integer c);
        is_door_xl = (r == 11) && (c == 19);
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
            for (k = 0; k < 2048; k = k + 1) cnt = cnt + u_tiles.ram[k][1];
            if (cnt != pellets_left) begin
                $display("ERROR %0t: pellets_left=%0d but the map has %0d", $time, pellets_left, cnt);
                errors = errors + 1;
            end
            // XL player C
            r0 = yc >> 4;  r1 = (yc + 15) >> 4;
            c0 = xc >> 4;  c1 = ((xc + 15) >> 4) % 39;
            if (tile_xl(r0, c0) == 1 || tile_xl(r0, c1) == 1 || tile_xl(r1, c0) == 1 || tile_xl(r1, c1) == 1 ||
                is_door_xl(r0, c0) || is_door_xl(r0, c1) || is_door_xl(r1, c0) || is_door_xl(r1, c1)) begin
                $display("ERROR %0t: XL player at x=%0d y=%0d overlaps a wall or the door", $time, xc, yc);
                errors = errors + 1;
            end
            if (xc > 623 || (xc[3:0] != 0 && yc[3:0] != 0)) begin
                $display("ERROR %0t: XL player off the grid x=%0d y=%0d", $time, xc, yc);
                errors = errors + 1;
            end
            cnt = 0;
            for (k = 0; k < 2048; k = k + 1) cnt = cnt + u_tiles_c.ram[k][1];
            if (cnt != pellets_c) begin
                $display("ERROR %0t: XL pellets_left=%0d but the map has %0d", $time, pellets_c, cnt);
                errors = errors + 1;
            end
            // XL tunnel player D: only ever on row 13, inside the maze
            if (yd != 13 * 16 || xd > 623 || tile_xl(13, xd >> 4) == 1) begin
                $display("ERROR %0t: XL tunnel player at x=%0d y=%0d", $time, xd, yd);
                errors = errors + 1;
            end
        end
    end

    task frames(input integer n);
        repeat (n) begin @(posedge frame_tick); repeat (12) @(posedge clk); end
    endtask

    // ---- player G's own test, alongside the others ----
    integer gr, gc, g_n2, g_n3, g_y0, g_cnt, g_left0;
    initial begin
        wait (!rst);
        wait (!u_tiles_g.loading && !freeze);
        g_down = 1;
        frames(40);                                  // (1,1) down past (3,1) to (8,1)
        if (u_tiles_g.ram[3 * 64 + 1] != 2'd3 || g_pow != 0 || xg != 16 || yg <= 3 * 16) begin
            $display("ERROR: no_power: power-up at (3,1) eaten (tile %0d, %0d pulses, y=%0d)",
                     u_tiles_g.ram[3 * 64 + 1], g_pow, yg);
            errors = errors + 1;
        end
        // back up the column, hold half way
        g_down = 0; @(negedge clk); g_down = 1;
        g_y0 = yg;
        @(negedge clk); g_hold = 1;
        frames(1); g_y0 = yg; frames(5);
        if (yg != g_y0) begin $display("ERROR: hold: moved %0d -> %0d", g_y0, yg); errors = errors + 1; end
        g_hold = 0; frames(3);
        // moving down when it jumps (or stopped at the bottom: give it a fresh down)
        @(negedge clk); g_spot = 2'd3; g_tp = 1; @(negedge clk); g_tp = 0;
        @(negedge clk);
        if (xg != 416 || yg != 304 || dir_g != 2'd2) begin
            $display("ERROR: tp_go: at x=%0d y=%0d dir=%0d, expected (416,304) down", xg, yg, dir_g);
            errors = errors + 1;
        end
        frames(4);
        if (xg != 416 || yg != 304 || u_tiles_g.ram[19 * 64 + 26] != 2'd3) begin
            $display("ERROR: after tp: x=%0d y=%0d (wall below), power-up tile %0d",
                     xg, yg, u_tiles_g.ram[19 * 64 + 26]);
            errors = errors + 1;
        end
        // magnet round (19,26): rows 17..21, cols 24..28
        g_n2 = 0; g_n3 = 0;
        for (gr = 17; gr <= 21; gr = gr + 1)
            for (gc = 24; gc <= 28; gc = gc + 1) begin
                if (u_tiles_g.ram[gr * 64 + gc] == 2'd2) g_n2 = g_n2 + 1;
                if (u_tiles_g.ram[gr * 64 + gc] == 2'd3) g_n3 = g_n3 + 1;
            end
        g_pel = 0; g_pow = 0; g_left0 = pellets_g;
        g_nopow = 0; g_mag = 1;
        frames(2);
        g_mag = 0;
        g_cnt = 0;
        for (gr = 17; gr <= 21; gr = gr + 1)
            for (gc = 24; gc <= 28; gc = gc + 1)
                if (u_tiles_g.ram[gr * 64 + gc][1]) g_cnt = g_cnt + 1;
        if (g_cnt != 0 || g_pel != g_n2 || g_pow != g_n3 || pellets_g != g_left0 - g_n2 - g_n3 ||
            g_n2 < 5) begin
            $display("ERROR: magnet: %0d left in the square, pulses %0d/%0d for %0d/%0d, pellets_left %0d",
                     g_cnt, g_pel, g_pow, g_n2, g_n3, pellets_g);
            errors = errors + 1;
        end
        $display("SUPER player: magnet ate %0d pellets and %0d power-up", g_n2, g_n3);
        g_done = 1'b1;
    end

    integer seed = 311, f, b, wrapped = 0, wrapped_d = 0, wrapped_e = 0, wrapped_f = 0, start_c, stop_c;
    reg [9:0] last_xb, last_xd, last_xe, last_xf;
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        freeze = 0;
        start_pellets = pellets_left;
        start_c = pellets_c;
        $display("start: row %0d col %0d, pellets_left=%0d", y >> 4, x >> 4, pellets_left);
        $display("XL start: row %0d col %0d, pellets_left=%0d", yc >> 4, xc >> 4, pellets_c);
        if (xc != 19 * 16 || yc != 21 * 16) begin
            $display("ERROR: XL player should start on row 21 col 19"); errors = errors + 1;
        end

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
        last_xb = xb; last_xd = xd; last_xe = xe; last_xf = xf;
        tleft = 1;
        for (f = 0; f < 300; f = f + 1) begin
            frames(1);
            if (last_xb < 16 && xb > 400) wrapped = 1;
            if (last_xd < 16 && xd > 600) wrapped_d = 1;
            if (last_xe < 16 && xe > 400) wrapped_e = 1;
            if (last_xf > 400 && xf < 16) wrapped_f = 1;
            if (ye != 3 * 16 || yf != 23 * 16) begin
                $display("ERROR %0t: Mrs. Munch tunnel players left their rows (y %0d, %0d)", $time, ye, yf);
                errors = errors + 1;
            end
            last_xb = xb; last_xd = xd; last_xe = xe; last_xf = xf;
        end
        tleft = 0;
        $display("Mrs. Munch tunnels: row 3 wrapped=%0d stopped at col %0d; row 23 wrapped=%0d stopped at col %0d",
                 wrapped_e, xe >> 4, wrapped_f, xf >> 4);
        if (!wrapped_e || xe != 26 * 16 || moving_e || !wrapped_f || xf != 1 * 16 || moving_f) begin
            $display("ERROR: Mrs. Munch tunnel rows 3 / 23 should wrap (stop at col 26 / col 1)"); errors = errors + 1;
        end
        // first wall west of col 38 on row 13
        stop_c = 38;
        while (tile_xl(13, stop_c - 1) != 1) stop_c = stop_c - 1;
        $display("XL tunnel: wrapped=%0d, stopped at row %0d col %0d (expected col %0d) moving=%0d",
                 wrapped_d, yd >> 4, xd >> 4, stop_c, moving_d);
        if (!wrapped_d || xd != stop_c * 16 || yd != 13 * 16 || moving_d) begin
            $display("ERROR: XL tunnel player should wrap and stop at col %0d", stop_c); errors = errors + 1;
        end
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
        $display("XL random walk: ate %0d of %0d pellets, %0d eat pulses",
                 start_c - pellets_c, start_c, pulses_c);
        if (pulses_c != start_c - pellets_c || pulses_c < 20) begin
            $display("ERROR: XL eat pulses do not match pellets eaten (or too few)"); errors = errors + 1;
        end

        // respawn
        @(negedge clk); respawn = 1; @(negedge clk); respawn = 0;
        if (x != 13 * 16 || y != 21 * 16 || moving) begin $display("ERROR: respawn"); errors = errors + 1; end
        if (xc != 19 * 16 || yc != 21 * 16 || moving_c) begin $display("ERROR: XL respawn"); errors = errors + 1; end

        wait (g_done);
        if (errors == 0) $display("tb_player_ctrl: PASS");
        else             $display("tb_player_ctrl: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
