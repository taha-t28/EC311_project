`timescale 1ns / 1ps
// tb_sprite_engine: sweeps every screen pixel with known sprite positions and
// compares sprite_on / sprite_rgb (2 clks later) with a model built from the
// same .mem files. Checks: sprite_on only inside each 16x16 box and never on a
// transparent pixel, player drawn over an overlapping enemy, a frightened
// enemy drawn blue, an enemy in the tunnel drawn on both edges of the maze,
// nothing outside the maze.
module tb_sprite_engine;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [9:0]  px = 0, py = 0;
    reg  [8:0]  plx, ply;
    reg  [1:0]  pdir;
    reg         anim;
    reg  [35:0] ex_all, ey_all;
    reg  [3:0]  scared;
    wire        on;
    wire [11:0] rgb;

    sprite_engine dut (
        .clk(clk), .px(px), .py(py), .player_x(plx), .player_y(ply), .player_dir(pdir),
        .anim_frame(anim), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(scared), .sprite_on(on), .sprite_rgb(rgb)
    );

    reg [1:0] prom [0:2047];
    reg [1:0] erom [0:1023];
    initial begin
        $readmemh("sprite_player.mem", prom);
        $readmemh("sprite_enemy.mem", erom);
    end

    function [11:0] body(input integer s);       // s = 0 player, 1..4 enemy
        case (s) 0: body = 12'hFA0; 1: body = 12'hF33; 2: body = 12'hC5F; 3: body = 12'h5E3; default: body = 12'h4CF; endcase
    endfunction

    // model: {on, rgb} for screen pixel (sx, sy)
    function [12:0] model(input integer sx, input integer sy);
        integer s, x, y, dx, dy, pix;
        reg found;
        begin
            model = 0; found = 0;
            if (sx >= 96 && sx < 544 && sy >= 16 && sy < 464) begin
                for (s = 0; s < 5 && !found; s = s + 1) begin
                    if (s == 0) begin x = plx; y = ply; end
                    else begin x = ex_all[9*(s-1) +: 9]; y = ey_all[9*(s-1) +: 9]; end
                    dx = (sx - 96 - x + 448) % 448;
                    dy = sy - 16 - y;
                    if (dx < 16 && dy >= 0 && dy < 16) begin
                        if (s == 0) pix = prom[pdir * 512 + anim * 256 + dy * 16 + dx];
                        else        pix = erom[scared[s-1] * 512 + anim * 256 + dy * 16 + dx];
                        if (pix != 0) begin
                            found = 1;
                            model = {1'b1, pix == 1 ? ((s > 0 && scared[s-1]) ? 12'h33F : body(s))
                                         : pix == 2 ? 12'hFFF : 12'h000};
                        end
                    end
                end
            end
        end
    endfunction

    integer errors = 0, pass, x, y, on_count, wrap_left, wrap_right;
    reg [12:0] want [0:2];           // model results for the last 3 inputs
    task sweep;
        begin
            on_count = 0; wrap_left = 0; wrap_right = 0;
            for (y = 0; y < 480; y = y + 1)
                for (x = 0; x < 642; x = x + 1) begin
                    @(negedge clk);
                    // output now belongs to the input of 2 clks ago
                    if (x >= 2 || y > 0) begin
                        if ({on, on ? rgb : 12'h000} !== want[1]) begin
                            if (errors < 10)
                                $display("ERROR pass %0d at (%0d,%0d): on=%b rgb=%h, expected on=%b rgb=%h",
                                         pass, (x >= 2) ? x - 2 : x + 640, (x >= 2) ? y : y - 1,
                                         on, rgb, want[1][12], want[1][11:0]);
                            errors = errors + 1;
                        end
                        if (on) begin
                            on_count = on_count + 1;
                            if (y >= 13 * 16 + 16 && y < 14 * 16 + 16 && x - 2 < 104) wrap_left = wrap_left + 1;
                            if (y >= 13 * 16 + 16 && y < 14 * 16 + 16 && x - 2 > 530) wrap_right = wrap_right + 1;
                        end
                    end
                    want[1] = want[0];
                    px = (x < 640) ? x : 0;
                    py = y;
                    want[0] = (x < 640) ? model(x, y) : 13'd0;
                end
            $display("pass %0d: %0d sprite pixels, tunnel enemy pixels left edge %0d / right edge %0d",
                     pass, on_count, wrap_left, wrap_right);
        end
    endtask

    initial begin
        want[0] = 0; want[1] = 0;
        // pass 0: player facing right, enemy 1 overlapping it, enemy 2 in the tunnel
        pass = 0;
        plx = 32; ply = 48; pdir = 2'd1; anim = 0;
        ex_all = {9'd300, 9'd440, 9'd38, 9'd100};
        ey_all = {9'd300, 9'd208, 9'd52, 9'd200};
        scared = 4'b1000;
        sweep;
        if (wrap_left == 0 || wrap_right == 0) begin
            $display("ERROR: tunnel enemy not drawn on both edges"); errors = errors + 1;
        end
        // pass 1: other frame / direction, enemies frightened
        pass = 1;
        plx = 0; ply = 0; pdir = 2'd0; anim = 1;
        ex_all = {9'd432, 9'd447, 9'd200, 9'd16};
        ey_all = {9'd432, 9'd208, 9'd200, 9'd16};
        scared = 4'b0110;
        sweep;

        if (errors == 0) $display("tb_sprite_engine: PASS");
        else             $display("tb_sprite_engine: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
