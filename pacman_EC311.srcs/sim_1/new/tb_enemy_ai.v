`timescale 1ns / 1ps
// tb_enemy_ai: tile_map (the real maze) + enemy_ai (N = 4) with a fake player.
// Checked every frame: no enemy ever overlaps a wall, and once an enemy has
// left the pen it never walks back in (only enemy_eaten puts it there).
//   1. chase: the player stands still on row 21 col 13; enemy 0 must reach it
//   2. the player moves to the top-left corner; enemy 0 must find it again
//   3. scatter: each enemy must visit its own corner quadrant
//   4. frightened: all enemies flagged, half speed; eating enemy 1 sends it
//      home unfrightened, and it comes out of the pen again
module tb_enemy_ai;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [7:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 8'd255);

    reg  [1:0] mode = 2'd1;
    reg  [3:0] eaten = 4'd0;
    reg  [8:0] px = 13 * 16, py = 21 * 16;
    reg  [1:0] pdir = 2'd3;
    reg        freeze = 1'b0, respawn = 1'b0;

    wire [9:0]  raddr_e, pellets_left;
    wire [1:0]  rdata_e;
    wire [35:0] ex_all, ey_all;
    wire [3:0]  scared;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(1'b0), .we(1'b0), .waddr(10'd0), .wdata(2'd0),
        .raddr_r(10'd0), .rdata_r(), .raddr_p(10'd0), .rdata_p(),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left(pellets_left)
    );
    enemy_ai #(.N(4), .RELEASE1(10), .RELEASE2(20), .RELEASE3(30)) dut (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .mode(mode), .enemy_eaten(eaten),
        .player_x(px), .player_y(py), .player_dir(pdir), .speed(5'd14),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(scared)
    );

    integer errors = 0;
    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 32 + (c % 28)];
    endfunction
    function in_pen(input integer r, input integer c);
        in_pen = (r >= 11 && r <= 14 && c >= 9 && c <= 18);
    endfunction

    integer i, ex, ey, r0, r1, c0, c1, wraps = 0;
    reg [3:0] left_pen = 4'b0000;
    reg [8:0] last_x [0:3];
    always @(posedge clk) begin
        if (div == 8'd200 && !rst && !u_tiles.loading) begin
            for (i = 0; i < 4; i = i + 1) begin
                ex = ex_all[9*i +: 9];  ey = ey_all[9*i +: 9];
                r0 = ey >> 4;  r1 = (ey + 15) >> 4;
                c0 = ex >> 4;  c1 = ((ex + 15) >> 4) % 28;
                if (tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1) begin
                    $display("ERROR %0t: enemy %0d at x=%0d y=%0d overlaps a wall", $time, i, ex, ey);
                    errors = errors + 1;
                end
                if (ex[3:0] != 0 && ey[3:0] != 0) begin
                    $display("ERROR %0t: enemy %0d off the grid x=%0d y=%0d", $time, i, ex, ey);
                    errors = errors + 1;
                end
                if (!in_pen(r0, c0) || !in_pen(r1, c1)) left_pen[i] = 1'b1;
                else if (left_pen[i] && !eaten[i]) begin
                    $display("ERROR %0t: enemy %0d walked back into the pen", $time, i);
                    errors = errors + 1;
                    left_pen[i] = 1'b0;
                end
                if ((last_x[i] < 16 && ex > 400) || (last_x[i] > 400 && ex < 16)) wraps = wraps + 1;
                last_x[i] = ex;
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
            while (took < limit && !(dist(ex_all[9*e +: 9], px) < 8 && dist(ey_all[9*e +: 9], py) < 8)) begin
                frames(1); took = took + 1;
            end
        end
    endtask

    integer took, f, j;
    reg [3:0] visited;
    reg [35:0] snap;
    initial begin
        for (j = 0; j < 4; j = j + 1) last_x[j] = 0;
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);

        // 1
        catch(0, 3000, took);
        $display("chase: enemy 0 reached the player (row 21, col 13) after %0d frames", took);
        if (took >= 3000) begin $display("ERROR: enemy 0 never reached the player"); errors = errors + 1; end
        // all four must be out of the pen by now
        if (left_pen != 4'b1111) begin $display("ERROR: not all enemies left the pen (%b)", left_pen); errors = errors + 1; end

        // 2
        px = 1 * 16; py = 1 * 16;
        catch(0, 3000, took);
        $display("chase: enemy 0 reached the player (row 1, col 1) after %0d frames", took);
        if (took >= 3000) begin $display("ERROR: enemy 0 never reached the top-left"); errors = errors + 1; end

        // 3
        mode = 2'd0; visited = 4'b0000;
        px = 13 * 16; py = 21 * 16;
        for (f = 0; f < 3000; f = f + 1) begin
            frames(1);
            for (j = 0; j < 4; j = j + 1) begin
                c0 = ex_all[9*j +: 9] >> 4;  r0 = ey_all[9*j +: 9] >> 4;
                case (j)
                    0: if (r0 < 9 && c0 > 18) visited[0] = 1'b1;
                    1: if (r0 < 9 && c0 < 9)  visited[1] = 1'b1;
                    2: if (r0 > 18 && c0 > 18) visited[2] = 1'b1;
                    3: if (r0 > 18 && c0 < 9)  visited[3] = 1'b1;
                endcase
            end
        end
        $display("scatter: corner quadrants visited = %b", visited);
        if (visited != 4'b1111) begin $display("ERROR: an enemy did not go to its corner"); errors = errors + 1; end

        // 4
        mode = 2'd2;
        frames(2);
        if (scared != 4'b1111) begin $display("ERROR: frightened flags %b", scared); errors = errors + 1; end
        @(negedge clk); eaten = 4'b0010; @(negedge clk); eaten = 4'b0000;
        if (ex_all[17:9] != 13 * 16 || ey_all[17:9] != 12 * 16 || scared[1]) begin
            $display("ERROR: eaten enemy 1 not home / still frightened"); errors = errors + 1;
        end
        left_pen[1] = 1'b0;
        for (f = 0; f < 3000; f = f + 1) frames(1);
        if (!left_pen[1]) begin $display("ERROR: eaten enemy did not leave the pen again"); errors = errors + 1; end
        mode = 2'd1;
        frames(2);
        if (scared != 4'b0000) begin $display("ERROR: still frightened after mode change"); errors = errors + 1; end

        // freeze and respawn
        freeze = 1; snap = ex_all; frames(20);
        if (ex_all != snap) begin $display("ERROR: moved while frozen"); errors = errors + 1; end
        freeze = 0;
        @(negedge clk); respawn = 1; @(negedge clk); respawn = 0;
        if (ex_all[8:0] != 13 * 16 || ey_all[8:0] != 10 * 16) begin $display("ERROR: respawn"); errors = errors + 1; end

        $display("tunnel trips seen: %0d", wraps);
        if (errors == 0) $display("tb_enemy_ai: PASS");
        else             $display("tb_enemy_ai: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
