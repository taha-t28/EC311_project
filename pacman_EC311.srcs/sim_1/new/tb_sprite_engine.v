`timescale 1ns / 1ps
// tb_sprite_engine: sweeps every screen pixel with known sprite positions and
// compares sprite_on / sprite_rgb (2 clks later) with a model built from the
// same .mem files. Checks: sprite_on only inside each 16x16 box and never on a
// transparent pixel, player drawn over an overlapping enemy, a frightened
// enemy drawn blue, an enemy in the tunnel drawn on both edges of the maze,
// nothing outside the maze, the player's body drawn white during the
// power-up ending flash (player_white). Enemy 4 is hidden while enemy_on[4]
// is 0 (standard maze). XL passes (xl = 1): the maze is at (8,32) and 624 px
// wide, the tunnel wraps at 624, and enemy 4 is drawn in the colour of enemy
// e4_kind. MRS. MUNCH passes (mrs = 1): the player drawn from
// sprite_mrs.mem (pink body, red bow, white when flashing), the bonus item
// from sprite_item.mem in its own colours, under the enemies and the player,
// also across the tunnel edge, and hidden while item_on is 0.
// SUPER SPECIAL passes: ice (enemies BEF / FFF / 48A, frame 0 even when
// anim_frame is 1), see_through (sprite_blend set on enemy pixels only, not
// on the player over them), and the portal swirl from swirl.mem at a spot,
// on top of the player, for several swirl_phase values.
module tb_sprite_engine;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [9:0]  px = 0, py = 0;
    reg  [9:0]  plx;
    reg  [8:0]  ply;
    reg  [1:0]  pdir;
    reg         pwhite = 1'b0;
    reg         anim;
    reg         xl = 1'b0;
    reg  [49:0] ex_all;
    reg  [44:0] ey_all;
    reg  [4:0]  scared;
    reg  [4:0]  en_on = 5'b01111;
    reg  [1:0]  e4_kind = 2'd0;
    reg         mrs = 1'b0, item_on = 1'b0;
    reg  [9:0]  itx = 10'd0;
    reg  [8:0]  ity = 9'd0;
    reg  [2:0]  ikind = 3'd0;
    reg         ice = 1'b0, see = 1'b0, sw_on = 1'b0;
    reg  [1:0]  sw_spot = 2'd0;
    reg  [3:0]  sw_ph = 4'd0;
    wire        on, blend;
    wire [11:0] rgb;

    sprite_engine dut (
        .ice(ice), .see_through(see), .swirl_on(sw_on), .swirl_spot(sw_spot), .swirl_phase(sw_ph),
        .sprite_blend(blend),
        .clk(clk), .xl(xl), .px(px), .py(py), .player_x(plx), .player_y(ply), .player_dir(pdir),
        .player_white(pwhite), .anim_frame(anim), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(scared), .enemy_on(en_on), .e4_kind(e4_kind),
        .mrs(mrs), .item_on(item_on), .item_x(itx), .item_y(ity), .item_kind(ikind),
        .sprite_on(on), .sprite_rgb(rgb)
    );

    integer X0, Y0, W;
    always @* begin
        X0 = xl ? 8 : 96;  Y0 = xl ? 32 : 16;  W = xl ? 624 : 448;
    end

    reg [1:0] prom [0:2047];
    reg [1:0] erom [0:1023];
    reg [2:0] mrom [0:2047];
    reg [1:0] irom [0:2047];
    reg [8:0] swrom [0:255];
    initial begin
        $readmemh("swirl.mem", swrom);
        $readmemh("sprite_player.mem", prom);
        $readmemh("sprite_enemy.mem", erom);
        $readmemh("sprite_mrs.mem", mrom);
        $readmemh("sprite_item.mem", irom);
    end
    // item colours, as listed in tools/preview_sprites.py
    function [11:0] icol(input integer k, input integer p);
        reg [35:0] pal;
        begin
            case (k)
                0: pal = 36'h93E_3B3_FFF;  1: pal = 36'hF4A_FFF_DB8;  2: pal = 36'hF9C_DA5_B22;
                3: pal = 36'hDA6_F6B_FFF;  4: pal = 36'hF33_2A2_000;  5: pal = 36'h7FC_DA5_F48;
                default: pal = 36'h4DF_FFF_26F;
            endcase
            icol = pal[12 * (3 - p) +: 12];
        end
    endfunction

    function [11:0] body(input integer s);       // s = 0 player, 1..5 enemy (5 = enemy 4)
        integer k;
        begin
            k = (s == 5) ? e4_kind + 1 : s;
            case (k) 0: body = pwhite ? 12'hFFF : 12'hFA0; 1: body = 12'hF33; 2: body = 12'hC5F; 3: body = 12'h5E3; default: body = 12'h4CF; endcase
        end
    endfunction

    // model: {blend, on, rgb} for screen pixel (sx, sy)
    function [13:0] model(input integer sx, input integer sy);
        integer s, x, y, dx, dy, pix, sw, arm;
        reg found;
        begin
            model = 0; found = 0;
            if (sx >= X0 && sx < X0 + W && sy >= Y0 && sy < Y0 + 448) begin
                for (s = 0; s < 7 && !found; s = s + 1) begin   // 6 = bonus item
                    if (s == 0) begin x = plx; y = ply; end
                    else if (s == 6) begin x = itx; y = ity; end
                    else begin x = ex_all[10*(s-1) +: 10]; y = ey_all[9*(s-1) +: 9]; end
                    dx = (sx - X0 - x + W) % W;
                    dy = sy - Y0 - y;
                    if (dx < 16 && dy >= 0 && dy < 16 &&
                        (s == 0 || (s == 6 && item_on) || (s > 0 && s < 6 && en_on[s-1]))) begin
                        if (s == 0) pix = mrs ? mrom[pdir * 512 + anim * 256 + dy * 16 + dx]
                                              : prom[pdir * 512 + anim * 256 + dy * 16 + dx];
                        else if (s == 6) pix = irom[ikind * 256 + dy * 16 + dx];
                        else        pix = erom[scared[s-1] * 512 + (ice ? 0 : anim) * 256 + dy * 16 + dx];
                        if (pix != 0) begin
                            found = 1;
                            if (s == 6)
                                model = {1'b1, icol(ikind, pix)};
                            else if (s == 0 && mrs)
                                model = {1'b1, pix == 4 ? 12'hF22 : pix == 1 ? (pwhite ? 12'hFFF : 12'hF7C)
                                             : pix == 2 ? 12'hFFF : 12'h000};
                            else if (s > 0 && ice)
                                model = {see, 1'b1, pix == 1 ? 12'hBEF : pix == 2 ? 12'hFFF : 12'h48A};
                            else
                                model = {s > 0 && see, 1'b1,
                                         pix == 1 ? ((s > 0 && scared[s-1]) ? 12'h33F : body(s))
                                             : pix == 2 ? 12'hFFF : 12'h000};
                        end
                    end
                end
                // the portal swirl, on top
                x = sw_spot[0] ? 416 : 16;  y = sw_spot[1] ? 304 : 48;
                dx = sx - X0 - x;  dy = sy - Y0 - y;
                if (sw_on && dx >= 0 && dx < 16 && dy >= 0 && dy < 16) begin
                    sw = swrom[dy * 16 + dx];
                    if (sw[8]) begin
                        arm = (2 * (sw % 32) + 4 * ((sw / 32) % 8) - 4 * sw_ph) & 31;
                        model = {2'b01, (arm < 12) ? 12'hB5F : 12'h304};
                    end
                end
            end
        end
    endfunction

    integer errors = 0, pass, x, y, on_count, wrap_left, wrap_right;
    reg [13:0] want [0:2];           // model results for the last 3 inputs
    task sweep;
        begin
            on_count = 0; wrap_left = 0; wrap_right = 0;
            for (y = 0; y < 480; y = y + 1)
                for (x = 0; x < 642; x = x + 1) begin
                    @(negedge clk);
                    // output now belongs to the input of 2 clks ago
                    if (x >= 2 || y > 0) begin
                        if ({on && blend, on, on ? rgb : 12'h000} !== want[1]) begin
                            if (errors < 10)
                                $display("ERROR pass %0d at (%0d,%0d): blend=%b on=%b rgb=%h, expected %b %b %h",
                                         pass, (x >= 2) ? x - 2 : x + 640, (x >= 2) ? y : y - 1,
                                         blend, on, rgb, want[1][13], want[1][12], want[1][11:0]);
                            errors = errors + 1;
                        end
                        if (on) begin
                            on_count = on_count + 1;
                            if (y >= 13 * 16 + Y0 && y < 14 * 16 + Y0 && x - 2 < X0 + 8)     wrap_left = wrap_left + 1;
                            if (y >= 13 * 16 + Y0 && y < 14 * 16 + Y0 && x - 2 > X0 + W - 14) wrap_right = wrap_right + 1;
                        end
                    end
                    want[1] = want[0];
                    px = (x < 640) ? x : 0;
                    py = y;
                    want[0] = (x < 640) ? model(x, y) : 14'd0;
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
        ex_all = {10'd250, 10'd300, 10'd440, 10'd38, 10'd100};   // enemy 4 is off
        ey_all = {9'd250, 9'd300, 9'd208, 9'd52, 9'd200};
        scared = 5'b01000;
        sweep;
        if (wrap_left == 0 || wrap_right == 0) begin
            $display("ERROR: tunnel enemy not drawn on both edges"); errors = errors + 1;
        end
        // pass 1: other frame / direction, enemies frightened
        pass = 1;
        plx = 0; ply = 0; pdir = 2'd0; anim = 1;
        ex_all = {10'd0, 10'd432, 10'd447, 10'd200, 10'd16};
        ey_all = {9'd0, 9'd432, 9'd208, 9'd200, 9'd16};
        scared = 5'b00110;
        sweep;
        // pass 2: power-up ending flash, the player's body is white
        pass = 2;
        pwhite = 1'b1;
        plx = 100; ply = 100; pdir = 2'd1; anim = 0;
        sweep;
        pwhite = 1'b0;
        // pass 3: XL. Enemy 4 on, copying enemy 2 (lime); enemy 0 in the XL
        // tunnel (x = 616, wraps at 624); the player at the far right
        pass = 3;
        xl = 1'b1; en_on = 5'b11111; e4_kind = 2'd2;
        plx = 600; ply = 432; pdir = 2'd3; anim = 0;
        ex_all = {10'd304, 10'd590, 10'd16, 10'd200, 10'd616};
        ey_all = {9'd192,  9'd440, 9'd0,  9'd100, 9'd208};
        scared = 5'b00000;
        sweep;
        if (wrap_left == 0 || wrap_right == 0) begin
            $display("ERROR: XL tunnel enemy not drawn on both edges"); errors = errors + 1;
        end
        // pass 4: XL, enemy 4 copies enemy 3 now and overlaps enemy 3; enemy 4 frightened
        pass = 4;
        e4_kind = 2'd3; anim = 1;
        ex_all = {10'd508, 10'd500, 10'd320, 10'd0, 10'd608};
        ey_all = {9'd300,  9'd300,  9'd0,   9'd432, 9'd16};
        scared = 5'b10001;
        sweep;
        pass = 5;
        scared = 5'b00000;
        sweep;
        // pass 6: MRS. MUNCH, standard maze. Mrs. Munch facing left; the item
        // (grapes) under enemy 0, which overlaps it
        pass = 6;
        xl = 1'b0; en_on = 5'b01111; mrs = 1'b1; item_on = 1'b1;
        plx = 200; ply = 300; pdir = 2'd3; anim = 0;
        ex_all = {10'd0, 10'd300, 10'd250, 10'd150, 10'd106};
        ey_all = {9'd0,  9'd50,  9'd250, 9'd150, 9'd98};
        itx = 100; ity = 100; ikind = 3'd0;
        sweep;
        // pass 7: Mrs. Munch flashing white, facing up, frame 1; the item
        // (diamond) in the tunnel, drawn on both edges, partly under the player
        pass = 7;
        pwhite = 1'b1; pdir = 2'd0; anim = 1;
        plx = 0; ply = 212;
        itx = 440; ity = 208; ikind = 3'd6;
        ex_all = {10'd0, 10'd300, 10'd250, 10'd150, 10'd16};
        ey_all = {9'd0,  9'd50,  9'd250, 9'd150, 9'd16};
        sweep;
        if (wrap_left == 0 || wrap_right == 0) begin
            $display("ERROR: tunnel item not drawn on both edges"); errors = errors + 1;
        end
        // pass 8: every other item kind and Mrs. Munch's other directions; then item_on = 0
        pwhite = 1'b0;
        for (pass = 8; pass < 13; pass = pass + 1) begin
            ikind = pass - 7; pdir = pass[1:0]; anim = pass[0];
            itx = 16 * pass; ity = 20 * pass; plx = 300; ply = 20 * pass;
            sweep;
        end
        pass = 13; item_on = 1'b0;
        sweep;
        mrs = 1'b0;

        // ---- SUPER SPECIAL ----
        // pass 14: Magnetic Ice, anim_frame 1 (frozen enemies still use frame 0)
        pass = 14;
        ice = 1'b1; anim = 1; scared = 5'b00000;
        plx = 100; ply = 100; pdir = 2'd1;
        ex_all = {10'd0, 10'd300, 10'd250, 10'd106, 10'd16};
        ey_all = {9'd0,  9'd50,  9'd250, 9'd98,  9'd16};
        sweep;
        ice = 1'b0;
        // pass 15: Max Munch see-through: enemy 1 under the player
        pass = 15;
        see = 1'b1; anim = 0;
        sweep;
        see = 1'b0;
        // passes 16..18: the swirl at spots 0, 3 and 1, on top of the player
        for (pass = 16; pass < 19; pass = pass + 1) begin
            sw_on = 1'b1;
            sw_spot = (pass == 16) ? 2'd0 : (pass == 17) ? 2'd3 : 2'd1;
            sw_ph = (pass - 16) * 6 + 1;
            plx = sw_spot[0] ? 418 : 18;  ply = sw_spot[1] ? 304 : 50;
            sweep;
        end
        sw_on = 1'b0;

        if (errors == 0) $display("tb_sprite_engine: PASS");
        else             $display("tb_sprite_engine: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
