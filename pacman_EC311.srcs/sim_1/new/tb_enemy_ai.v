`timescale 1ns / 1ps
// tb_enemy_ai: tile_map (the real maze) + enemy_ai (N = 5) with a fake player,
// run twice side by side: on the standard maze (xl = 0, slot 0) and on the XL
// maze (xl = 1, slot 3). Checked every frame: no enemy ever overlaps a wall,
// and once an enemy has left the pen it never walks back in (only
// enemy_eaten puts it there).
//   1. chase: the player stands still on its start tile; enemy 0 must reach
//      it. In XL enemy 4 copies enemy 0 (e4_kind = 0) and must reach it too.
//   2. the player moves to the top-left corner; enemy 0 must find it again
//   3. scatter: each enemy must visit its own corner quadrant (XL: enemy 4
//      copies enemy 2 now, e4_kind = 2, so it goes to the bottom-right)
//   4. frightened: all enemies flagged, half speed; eating enemy 1 sends it
//      home unfrightened, and it comes out of the pen again
//   5. freeze, respawn (enemy 0 back above the door)
// Standard maze: enemy 4 is off (enemy_on[4] = 0) and never moves.
// A third run (enemy_mrs_case) uses Mrs. Munch maze A (slot 6, tunnel rows 3
// and 23) with mrs = 1:
//   6. tunnel: on a tunnel mouth tile an enemy moves at most 1 px a frame
//      (half of 1.75), elsewhere it reaches 2 px; enemy 0 is lured onto the
//      mouths of both tunnel rows, on both sides
//   7. first scatter: checked at every target decision of enemies 0 and 1
//      (outside the pen): in a normal scatter they aim at their own corner
//      and move by the distance rule at least 3 times in 4 (the 1-in-8
//      random step aside); with first_scatter = 1 every move is random.
//      Enemies 2 and 3 still reach their corners. (How long enemies 0 and 1
//      spend in their corner quadrants is printed too, but not checked: it
//      depends strongly on the random numbers, also before the timing
//      changes of step 9.)
// plus the same wall / pen checks every frame.
// A fourth run (enemy_super_case) is SUPER SPECIAL on the standard maze, the
// tile_map written by the enemies:
//   8. max_munch: enemies eat the small pellets they pass (one e_pellet per
//      pellet, pellets_left matches), never a power-up, and never write while
//      wr_busy (the player's write, toggled at random here)
//   9. portal: with spots 0 and 3 open, enemy 0 chasing a player on spot 0
//      comes out of spot 3, going the same way, and is not sent straight back
//  10. aim: aim_on at spot 2 (closer to enemy 0 than the player, who is at
//      the top right): enemy 0 heads for spot 2 instead of the player
module tb_enemy_ai;
    wire done_s, done_x, done_m, done_p;
    wire [31:0] err_s, err_x, err_m, err_p;
    enemy_case #(.XL(0)) u_std (.done(done_s), .errors(err_s));
    enemy_case #(.XL(1)) u_xl  (.done(done_x), .errors(err_x));
    enemy_mrs_case u_mrs (.done(done_m), .errors(err_m));
    enemy_super_case u_super (.done(done_p), .errors(err_p));
    initial begin
        wait (done_s && done_x && done_m && done_p);
        if (err_s == 0 && err_x == 0 && err_m == 0 && err_p == 0) $display("tb_enemy_ai: PASS");
        else $display("tb_enemy_ai: FAIL, %0d errors (standard), %0d errors (XL), %0d errors (MRS), %0d errors (SUPER)",
                      err_s, err_x, err_m, err_p);
        $finish;
    end
endmodule

module enemy_super_case (output reg done = 1'b0, output reg [31:0] errors = 0);
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;
    reg [7:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 8'd255);

    reg  [1:0]  mode = 2'd1;
    reg  [9:0]  px = 13 * 16;
    reg  [8:0]  py = 21 * 16;
    reg         respawn = 1'b0, max_munch = 1'b0, wr_busy = 1'b0, aim_on = 1'b0;
    reg  [3:0]  portal_open = 4'd0;
    reg  [1:0]  aim_spot = 2'd0;
    wire [10:0] raddr_e, waddr_e;
    wire [9:0]  pellets_left;
    wire [1:0]  rdata_e;
    wire        we_e, e_pellet;
    wire [49:0] ex_all;
    wire [44:0] ey_all;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .maze_sel(4'd0), .load_level(1'b0), .we(we_e), .waddr(waddr_e), .wdata(2'd0),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(11'd0), .rdata_p(),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left(pellets_left)
    );
    enemy_ai #(.N(5), .RELEASE1(10), .RELEASE2(20), .RELEASE3(30), .RELEASE4(40)) dut (
        .max_munch(max_munch), .wr_busy(wr_busy), .portal_open(portal_open), .aim_on(aim_on),
        .aim_spot(aim_spot), .we_e(we_e), .waddr_e(waddr_e), .e_pellet(e_pellet),
        .clk(clk), .rst(rst), .xl(1'b0), .e4_kind(2'd0),
        .frame_tick(frame_tick), .freeze(1'b0), .respawn(respawn),
        .mode(mode), .enemy_eaten(5'd0),
        .player_x(px), .player_y(py), .player_dir(2'd3), .speed(5'd14),
        .mrs(1'b0), .first_scatter(1'b0), .tun_a(5'd13), .tun_b(5'd13),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(), .enemy_on()
    );
    function integer exi(input integer e); exi = ex_all[10*e +: 10]; endfunction
    function integer eyi(input integer e); eyi = ey_all[9*e +: 9];   endfunction
    task frames(input integer n);
        repeat (n) @(posedge frame_tick);
    endtask

    // the write port: random busy, never written while busy, only pellets
    integer n_pel = 0, seed = 8;
    always @(posedge clk) begin
        wr_busy <= ($random(seed) % 4 == 0);
        if (e_pellet) n_pel = n_pel + 1;
        if (we_e && wr_busy) begin
            $display("ERROR SUPER %0t: enemy wrote while the port was busy", $time); errors = errors + 1;
        end
        if (we_e && u_tiles.ram[waddr_e] != 2'd2) begin
            $display("ERROR SUPER %0t: enemy wrote over tile %0d (not a pellet)", $time, u_tiles.ram[waddr_e]);
            errors = errors + 1;
        end
    end
    // walls, every frame
    integer i, ex, ey;
    always @(posedge clk)
        if (div == 8'd200 && !rst && !u_tiles.loading && !done)
            for (i = 0; i < 4; i = i + 1) begin
                ex = exi(i); ey = eyi(i);
                if (u_tiles.ram[(ey >> 4) * 64 + (ex >> 4)] == 2'd1 ||
                    u_tiles.ram[((ey + 15) >> 4) * 64 + (((ex + 15) >> 4) % 28)] == 2'd1) begin
                    $display("ERROR SUPER %0t: enemy %0d in a wall at %0d,%0d", $time, i, ex, ey);
                    errors = errors + 1;
                end
            end

    integer p0, f, took, last_y, k, back;
    reg jumped;
    // aim rule, checked as each decision is made (S_ADDR, first candidate)
    reg aim_check = 1'b0;
    integer n_aim = 0, n_noaim = 0, aim_bad = 0, d_spot, d_pl, er, ec;
    always @(posedge clk)
        if (aim_check && dut.state == 4'd7 && dut.k == 2'd0 && dut.cur <= 1 && !dut.c_in_pen) begin
            er = dut.crow; ec = dut.ccol;
            d_spot = ((er > 19) ? er - 19 : 19 - er) + ((ec > 1) ? ec - 1 : 1 - ec);
            d_pl   = ((er > 1) ? er - 1 : 1 - er) + ((ec > 26) ? ec - 26 : 26 - ec);
            if (d_spot < d_pl) begin
                n_aim = n_aim + 1;
                if (dut.tcol != 1 || dut.trow != 19) aim_bad = aim_bad + 1;
            end else begin
                if (dut.tcol == 1 && dut.trow == 19) aim_bad = aim_bad + 1;
                if (dut.cur == 0) begin
                    n_noaim = n_noaim + 1;
                    if (dut.mode == 1 && (dut.tcol != 26 || dut.trow != 1)) aim_bad = aim_bad + 1;
                end
            end
        end
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        // 8. Max Munch
        p0 = pellets_left;
        max_munch = 1'b1;
        frames(600);
        max_munch = 1'b0;
        frames(2);
        $display("SUPER max munch: enemies ate %0d pellets in 600 frames", p0 - pellets_left);
        if (p0 - pellets_left < 20 || n_pel != p0 - pellets_left) begin
            $display("ERROR SUPER: max munch ate %0d pellets, %0d pulses", p0 - pellets_left, n_pel);
            errors = errors + 1;
        end
        if (u_tiles.ram[3*64+1] != 3 || u_tiles.ram[3*64+26] != 3 ||
            u_tiles.ram[19*64+1] != 3 || u_tiles.ram[19*64+26] != 3) begin
            $display("ERROR SUPER: a power-up was eaten by an enemy"); errors = errors + 1;
        end
        p0 = pellets_left; frames(100);
        if (pellets_left != p0) begin $display("ERROR SUPER: ate pellets without max munch"); errors = errors + 1; end

        // 9. portal: player on spot 0, spots 0 and 3 open
        portal_open = 4'b1001;
        px = 16; py = 48;
        jumped = 1'b0; took = 0;
        while (!jumped && took < 3000) begin
            last_y = eyi(0);
            @(posedge clk);
            if (exi(0) == 416 && eyi(0) == 304 && last_y < 100) jumped = 1'b1;
            if (div == 0) took = took + 1;
        end
        $display("SUPER portal: enemy 0 jumped from spot 0 to spot 3 after %0d frames", took);
        if (!jumped) begin $display("ERROR SUPER: enemy 0 never came out of spot 3"); errors = errors + 1; end
        // it came out going down or up (as it went in, on column 1) and is
        // not sent back: for 6 frames it stays near spot 3
        k = dut.edir[0];
        if (k != 0 && k != 2) begin $display("ERROR SUPER: came out going %0d", k); errors = errors + 1; end
        back = 0;
        for (f = 0; f < 6; f = f + 1) begin
            frames(1);
            if (eyi(0) < 200) back = 1;
        end
        if (back) begin $display("ERROR SUPER: sent straight back through spot 3"); errors = errors + 1; end
        portal_open = 4'd0;

        // 10. aim: at every decision of enemy 0 or 1 (outside the pen) the
        // target is spot 2 exactly when spot 2 is closer to it than the player
        px = 26 * 16; py = 1 * 16;
        @(negedge clk) respawn = 1'b1;
        @(negedge clk) respawn = 1'b0;
        aim_on = 1'b1; aim_spot = 2'd2;
        n_aim = 0; n_noaim = 0; aim_bad = 0;
        aim_check = 1'b1;
        frames(600);
        aim_check = 1'b0;
        $display("SUPER aim: %0d decisions aimed at spot 2, %0d at the player", n_aim, n_noaim);
        if (aim_bad != 0 || n_aim < 10 || n_noaim < 10) begin
            $display("ERROR SUPER: aim rule broken %0d times (%0d / %0d decisions)", aim_bad, n_aim, n_noaim);
            errors = errors + 1;
        end
        aim_on = 1'b0;
        done = 1'b1;
    end
endmodule

module enemy_mrs_case (output reg done = 1'b0, output reg [31:0] errors = 0);
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;
    reg [7:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 8'd255);

    reg  [1:0] mode = 2'd1;
    reg  [9:0] px = 13 * 16;
    reg  [8:0] py = 21 * 16;
    reg        first_scatter = 1'b0;
    wire [10:0] raddr_e;
    wire [1:0]  rdata_e;
    wire [49:0] ex_all;
    wire [44:0] ey_all;
    wire [4:0]  scared, on;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .maze_sel(4'd6), .load_level(1'b0), .we(1'b0), .waddr(11'd0), .wdata(2'd0),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(11'd0), .rdata_p(),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left()
    );
    enemy_ai #(.N(5), .RELEASE1(10), .RELEASE2(20), .RELEASE3(30), .RELEASE4(40)) dut (
        .max_munch(1'b0), .wr_busy(1'b0), .portal_open(4'd0), .aim_on(1'b0), .aim_spot(2'd0),
        .we_e(), .waddr_e(), .e_pellet(),
        .clk(clk), .rst(rst), .xl(1'b0), .e4_kind(2'd0),
        .frame_tick(frame_tick), .freeze(1'b0), .respawn(1'b0),
        .mode(mode), .enemy_eaten(5'd0),
        .player_x(px), .player_y(py), .player_dir(2'd3), .speed(5'd14),
        .mrs(1'b1), .first_scatter(first_scatter), .tun_a(5'd3), .tun_b(5'd23),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(scared), .enemy_on(on)
    );
    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 64 + (c % 28)];
    endfunction
    function integer exi(input integer e); exi = ex_all[10*e +: 10]; endfunction

    // scatter rule, checked as each decision is made (S_ADDR, first candidate)
    reg sc_check = 1'b0;
    integer sc_n = 0, sc_greedy = 0, sc_bad = 0;
    always @(posedge clk)
        if (sc_check && dut.state == 4'd7 && dut.k == 2'd0 && dut.cur <= 1 && !dut.c_in_pen) begin
            sc_n = sc_n + 1;
            if (!dut.use_random) sc_greedy = sc_greedy + 1;
            if (first_scatter ? !dut.use_random
                              : (dut.trow != 5'd0 || dut.tcol != (dut.cur == 0 ? 6'd27 : 6'd0)))
                sc_bad = sc_bad + 1;
        end
    function integer eyi(input integer e); eyi = ey_all[9*e +: 9];   endfunction
    function integer step(input integer a, input integer b);   // pixels moved, short way round
        integer d;
        begin d = (a > b) ? a - b : b - a; step = (d > 224) ? 448 - d : d; end
    endfunction

    // every frame: walls; per-frame steps on and off the tunnel mouths
    integer i, ex, ey, r0, r1, c0, c1, mouth_frames = 0, mouth_fast = 0, max_off = 0;
    integer lx [0:4];
    integer ly [0:4];
    reg [3:0] mouths = 4'b0000;               // {row 23 right, row 23 left, row 3 right, row 3 left}
    reg started = 1'b0;
    always @(posedge frame_tick) begin
        if (!rst && !u_tiles.loading && !done) begin
            for (i = 0; i < 4; i = i + 1) begin
                ex = exi(i);  ey = eyi(i);
                if (!started) begin lx[i] = ex; ly[i] = ey; end
                r0 = ey >> 4;  r1 = (ey + 15) >> 4;
                c0 = ex >> 4;  c1 = ((ex + 15) >> 4) % 28;
                if (tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1) begin
                    $display("ERROR MRS %0t: enemy %0d at x=%0d y=%0d overlaps a wall", $time, i, ex, ey);
                    errors = errors + 1;
                end
                // lx/ly: where it was a frame ago; mouth tile = row 3 or 23, col 0 or 27
                if (!scared[i] && ((ly[i] >> 4) == 3 || (ly[i] >> 4) == 23) && ly[i][3:0] == 0 &&
                    ((lx[i] >> 4) == 0 || (lx[i] >> 4) == 27)) begin
                    mouth_frames = mouth_frames + 1;
                    mouths[{(ly[i] >> 4) == 23, (lx[i] >> 4) == 27}] = 1'b1;
                    if (step(ex, lx[i]) + step(ey, ly[i]) > 1) mouth_fast = mouth_fast + 1;
                end else if (step(ex, lx[i]) + step(ey, ly[i]) > max_off)
                    max_off = step(ex, lx[i]) + step(ey, ly[i]);
                lx[i] = ex; ly[i] = ey;
            end
            started = 1'b1;
        end
    end

    task frames(input integer n);
        repeat (n) @(posedge frame_tick);
    endtask
    // lure enemy 0 onto tile (r, c): wait until it is exactly there
    task lure(input integer r, input integer c, output integer took);
        begin
            px = c * 16; py = r * 16; took = 0;
            while (took < 4000 && !(exi(0) == px && eyi(0) == py)) begin
                frames(1); took = took + 1;
            end
            frames(3);
        end
    endtask
    // frames out of n that enemy e spends in its corner quadrant
    function in_quad(input integer e);
        integer r, c;
        begin
            r = eyi(e) >> 4; c = exi(e) >> 4;
            case (e)
                0: in_quad = r < 9 && c > 18;    1: in_quad = r < 9 && c < 9;
                2: in_quad = r > 18 && c > 18;   default: in_quad = r > 18 && c < 9;
            endcase
        end
    endfunction

    integer took, f, j, q_norm0, q_norm1, q_rand0, q_rand1;
    reg [3:0] visited;
    initial begin
        for (j = 0; j < 5; j = j + 1) begin lx[j] = 0; ly[j] = 0; end
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        frames(2);

        // 6: tunnel mouths (chase, lure enemy 0 there; it comes from inside the maze)
        lure(3, 0, took);   $display("MRS tunnel: enemy 0 at row 3 left after %0d frames", took);
        lure(3, 27, took);  $display("MRS tunnel: enemy 0 at row 3 right after %0d frames", took);
        lure(23, 27, took); $display("MRS tunnel: enemy 0 at row 23 right after %0d frames", took);
        lure(23, 0, took);  $display("MRS tunnel: enemy 0 at row 23 left after %0d frames", took);
        $display("MRS tunnel: %0d frames on mouth tiles (mouths seen %b), %0d of them faster than 1 px; elsewhere up to %0d px a frame",
                 mouth_frames, mouths, mouth_fast, max_off);
        if (mouths != 4'b1111 || mouth_frames < 20) begin
            $display("ERROR MRS: enemies did not use every tunnel mouth"); errors = errors + 1;
        end
        if (mouth_fast != 0) begin $display("ERROR MRS: full speed on a tunnel mouth"); errors = errors + 1; end
        if (max_off != 2) begin $display("ERROR MRS: normal speed should reach 2 px a frame"); errors = errors + 1; end

        // 7: scatter, normal then first scatter (enemies 0 and 1 wander)
        px = 13 * 16; py = 21 * 16;
        mode = 2'd0; first_scatter = 1'b0;
        frames(300);
        q_norm0 = 0; q_norm1 = 0;
        sc_check = 1'b1; sc_n = 0; sc_greedy = 0; sc_bad = 0;
        for (f = 0; f < 2000; f = f + 1) begin
            frames(1); q_norm0 = q_norm0 + in_quad(0); q_norm1 = q_norm1 + in_quad(1);
        end
        $display("MRS normal scatter: %0d decisions of enemies 0, 1: %0d by distance, %0d not aimed at their corner",
                 sc_n, sc_greedy, sc_bad);
        if (sc_n < 50 || sc_bad != 0 || 4 * sc_greedy < 3 * sc_n) begin
            $display("ERROR MRS: in a normal scatter enemies 0, 1 should head for their corners"); errors = errors + 1;
        end
        first_scatter = 1'b1; visited = 4'b0000;
        q_rand0 = 0; q_rand1 = 0;
        sc_n = 0; sc_greedy = 0; sc_bad = 0;
        for (f = 0; f < 2000; f = f + 1) begin
            frames(1); q_rand0 = q_rand0 + in_quad(0); q_rand1 = q_rand1 + in_quad(1);
            for (j = 2; j < 4; j = j + 1) if (in_quad(j)) visited[j] = 1'b1;
        end
        sc_check = 1'b0;
        $display("MRS first scatter: %0d decisions of enemies 0, 1, %0d not random", sc_n, sc_bad);
        $display("MRS scatter (info): frames in own corner out of 2000, normal enemy 0 %0d / enemy 1 %0d, first scatter %0d / %0d; enemies 2, 3 reached corners %b",
                 q_norm0, q_norm1, q_rand0, q_rand1, visited[3:2]);
        if (sc_n < 50 || sc_bad != 0) begin
            $display("ERROR MRS: enemies 0, 1 did not wander in the first scatter"); errors = errors + 1;
        end
        if (visited[3:2] != 2'b11) begin
            $display("ERROR MRS: enemies 2, 3 should still go to their corners"); errors = errors + 1;
        end
        done = 1'b1;
    end
endmodule

module enemy_case #(parameter XL = 0) (output reg done = 1'b0, output reg [31:0] errors = 0);
    localparam W     = XL ? 39 : 28;          // columns
    localparam MID   = XL ? 19 : 13;          // start / door / home column
    localparam PEN_C0 = XL ? 15 : 9, PEN_C1 = XL ? 23 : 18;
    localparam LEFT_Q = XL ? 14 : 9, RIGHT_Q = XL ? 24 : 18;   // corner quadrants
    localparam NE = XL ? 5 : 4;               // enemies in play
    localparam [79:0] NAME = XL ? "XL" : "standard";

    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [7:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 8'd255);

    reg  [1:0] mode = 2'd1;
    reg  [4:0] eaten = 5'd0;
    reg  [9:0] px = MID * 16;
    reg  [8:0] py = 21 * 16;
    reg  [1:0] pdir = 2'd3;
    reg  [1:0] e4_kind = 2'd0;
    reg        freeze = 1'b0, respawn = 1'b0;

    wire [10:0] raddr_e;
    wire [9:0]  pellets_left;
    wire [1:0]  rdata_e;
    wire [49:0] ex_all;
    wire [44:0] ey_all;
    wire [4:0]  scared, on;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .maze_sel(XL ? 4'd3 : 4'd0), .load_level(1'b0), .we(1'b0), .waddr(11'd0), .wdata(2'd0),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(11'd0), .rdata_p(),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left(pellets_left)
    );
    enemy_ai #(.N(5), .RELEASE1(10), .RELEASE2(20), .RELEASE3(30), .RELEASE4(40)) dut (
        .max_munch(1'b0), .wr_busy(1'b0), .portal_open(4'd0), .aim_on(1'b0), .aim_spot(2'd0),
        .we_e(), .waddr_e(), .e_pellet(),
        .clk(clk), .rst(rst), .xl(XL != 0), .e4_kind(e4_kind),
        .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .mode(mode), .enemy_eaten(eaten),
        .player_x(px), .player_y(py), .player_dir(pdir), .speed(5'd14),
        .mrs(1'b0), .first_scatter(1'b0), .tun_a(5'd13), .tun_b(5'd13),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(scared),
        .enemy_on(on)
    );

    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 64 + (c % W)];
    endfunction
    function in_pen(input integer r, input integer c);
        in_pen = (r >= 11 && r <= 14 && c >= PEN_C0 && c <= PEN_C1);
    endfunction
    function integer exi(input integer e); exi = ex_all[10*e +: 10]; endfunction
    function integer eyi(input integer e); eyi = ey_all[9*e +: 9];   endfunction

    integer i, ex, ey, r0, r1, c0, c1, wraps = 0;
    reg [4:0] left_pen = 5'b00000;
    integer last_x [0:4];
    always @(posedge clk) begin
        if (div == 8'd200 && !rst && !u_tiles.loading && !done) begin
            for (i = 0; i < 5; i = i + 1) begin
                ex = exi(i);  ey = eyi(i);
                r0 = ey >> 4;  r1 = (ey + 15) >> 4;
                c0 = ex >> 4;  c1 = ((ex + 15) >> 4) % W;
                if (tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1) begin
                    $display("ERROR %0s %0t: enemy %0d at x=%0d y=%0d overlaps a wall", NAME, $time, i, ex, ey);
                    errors = errors + 1;
                end
                if ((ex[3:0] != 0 && ey[3:0] != 0) || ex > 16 * W - 1) begin
                    $display("ERROR %0s %0t: enemy %0d off the grid x=%0d y=%0d", NAME, $time, i, ex, ey);
                    errors = errors + 1;
                end
                if (!in_pen(r0, c0) || !in_pen(r1, c1)) left_pen[i] = 1'b1;
                else if (left_pen[i] && !eaten[i]) begin
                    $display("ERROR %0s %0t: enemy %0d walked back into the pen", NAME, $time, i);
                    errors = errors + 1;
                    left_pen[i] = 1'b0;
                end
                if ((last_x[i] < 16 && ex > 16 * W - 48) || (last_x[i] > 16 * W - 48 && ex < 16)) wraps = wraps + 1;
                last_x[i] = ex;
            end
            // standard maze: enemy 4 is off and stays where it was put
            if (!XL && (exi(4) != 13 * 16 || eyi(4) != 12 * 16 || on[4])) begin
                $display("ERROR %0s %0t: enemy 4 moved or is on", NAME, $time);
                errors = errors + 1;
            end
        end
    end

    task frames(input integer n);
        repeat (n) @(posedge frame_tick);
    endtask

    function integer dist(input integer a, input integer b);
        dist = (a > b) ? a - b : b - a;
    endfunction
    // frames until enemy e touches the player (|dx| < 8 and |dy| < 8, as in game_fsm)
    task catch(input integer e, input integer limit, output integer took);
        begin
            took = 0;
            while (took < limit && !(dist(exi(e), px) < 8 && dist(eyi(e), py) < 8)) begin
                frames(1); took = took + 1;
            end
        end
    endtask

    integer took, f, j;
    reg [4:0] visited, want;
    reg [49:0] snap;
    initial begin
        for (j = 0; j < 5; j = j + 1) last_x[j] = 0;
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        if (on != (XL ? 5'b11111 : 5'b01111)) begin
            $display("ERROR %0s: enemy_on = %b", NAME, on); errors = errors + 1;
        end
        if (XL && (exi(4) != 19 * 16 || eyi(4) != 13 * 16)) begin
            $display("ERROR %0s: enemy 4 should start on row 13 col 19", NAME); errors = errors + 1;
        end

        // 1
        catch(0, 3000, took);
        $display("%0s chase: enemy 0 reached the player (row 21, col %0d) after %0d frames", NAME, MID, took);
        if (took >= 3000) begin $display("ERROR %0s: enemy 0 never reached the player", NAME); errors = errors + 1; end
        if (XL) begin
            catch(4, 3000, took);
            $display("%0s chase: enemy 4 (copying enemy 0) reached the player after %0d more frames", NAME, took);
            if (took >= 3000) begin $display("ERROR %0s: enemy 4 never reached the player", NAME); errors = errors + 1; end
        end
        // every enemy in play must be out of the pen by now
        want = XL ? 5'b11111 : 5'b01111;
        if (left_pen != want) begin $display("ERROR %0s: not all enemies left the pen (%b)", NAME, left_pen); errors = errors + 1; end

        // 2
        px = 1 * 16; py = 1 * 16;
        catch(0, 3000, took);
        $display("%0s chase: enemy 0 reached the player (row 1, col 1) after %0d frames", NAME, took);
        if (took >= 3000) begin $display("ERROR %0s: enemy 0 never reached the top-left", NAME); errors = errors + 1; end

        // 3
        mode = 2'd0; visited = 5'b00000; e4_kind = 2'd2;
        px = MID * 16; py = 21 * 16;
        for (f = 0; f < 3000; f = f + 1) begin
            frames(1);
            for (j = 0; j < NE; j = j + 1) begin
                c0 = exi(j) >> 4;  r0 = eyi(j) >> 4;
                case ((j == 4) ? 2 : j)
                    0: if (r0 < 9 && c0 > RIGHT_Q)  visited[j] = 1'b1;
                    1: if (r0 < 9 && c0 < LEFT_Q)   visited[j] = 1'b1;
                    2: if (r0 > 18 && c0 > RIGHT_Q) visited[j] = 1'b1;
                    3: if (r0 > 18 && c0 < LEFT_Q)  visited[j] = 1'b1;
                endcase
            end
        end
        $display("%0s scatter: corner quadrants visited = %b", NAME, visited);
        if (visited != want) begin $display("ERROR %0s: an enemy did not go to its corner", NAME); errors = errors + 1; end

        // 4
        mode = 2'd2;
        frames(2);
        if ((scared & want) != want) begin $display("ERROR %0s: frightened flags %b", NAME, scared); errors = errors + 1; end
        @(negedge clk); eaten = 5'b00010; @(negedge clk); eaten = 5'b00000;
        if (exi(1) != MID * 16 || eyi(1) != 12 * 16 || scared[1]) begin
            $display("ERROR %0s: eaten enemy 1 not home / still frightened", NAME); errors = errors + 1;
        end
        left_pen[1] = 1'b0;
        for (f = 0; f < 3000; f = f + 1) frames(1);
        if (!left_pen[1]) begin $display("ERROR %0s: eaten enemy did not leave the pen again", NAME); errors = errors + 1; end
        mode = 2'd1;
        frames(2);
        if (scared != 5'b00000) begin $display("ERROR %0s: still frightened after mode change", NAME); errors = errors + 1; end

        // 5 freeze and respawn
        freeze = 1; snap = ex_all; frames(20);
        if (ex_all != snap) begin $display("ERROR %0s: moved while frozen", NAME); errors = errors + 1; end
        freeze = 0;
        @(negedge clk); respawn = 1; left_pen = 5'b00000; @(negedge clk); respawn = 0;
        if (exi(0) != MID * 16 || eyi(0) != 10 * 16) begin $display("ERROR %0s: respawn", NAME); errors = errors + 1; end
        if (XL && (exi(4) != 19 * 16 || eyi(4) != 13 * 16)) begin $display("ERROR %0s: enemy 4 respawn", NAME); errors = errors + 1; end

        $display("%0s tunnel trips seen: %0d", NAME, wraps);
        done = 1'b1;
    end
endmodule
