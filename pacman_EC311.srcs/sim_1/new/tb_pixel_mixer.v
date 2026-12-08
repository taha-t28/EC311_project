`timescale 1ns / 1ps
// tb_pixel_mixer: sweeps whole screens in each game state and compares every
// output pixel (3 clks later) with a model made from screens.mem / font.mem,
// with a fake maze (blue inside the maze area) and a fake 16x16 green sprite
// arriving 2 clks after px/py like sprite_engine's. Also spot-checks a few
// pixels by hand: the menu title, a life heart, a score digit, the black box
// behind a banner, the sprite over the maze and black outside video_on.
// XL (xl = 1): the maze area moves to (8,32) and is 624 px wide, game pages
// 2..6 become 8..12 (HUD across the top, banners one row lower), the menus
// stay on pages 0 and 1, and the door bar moves to XL col 19.
// TIMED (timed = 1): row 0 and the right-hand HUD come from page 7 (level dots
// coloured green / yellow / red by level, TIME with clock_mss in the score
// digits 50..52); GAME_OVER with won shows page 13 (YOU WIN), dots all green.
// SUPER SPECIAL: the wheel page (wheel_on in READY): page 14 drawn like a
// menu, a fake wheel (a 100 x 100 square, 2 clks late like wheel.v) behind
// the text, the slice name row from page 15 row wheel_slice in that slice's
// colour, the legend rows in the slice colours, the hint SPIN / START; and
// Max Munch's sprite_blend: the fake sprite mixed 50/50 with the maze.
module tb_pixel_mixer;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [9:0]  px = 0, py = 0;
    reg         video_on = 0;
    reg  [2:0]  state = 0;
    reg  [2:0]  lives = 3'd2;
    reg  [15:0] score = 16'd120;
    reg  [3:0]  level = 4'd3;
    reg  [2:0]  menu_sel = 3'd0;
    reg         xl = 1'b0;
    reg         timed = 1'b0, won = 1'b0;
    reg  [11:0] mss = 12'h345;
    reg         wheel_on = 1'b0, w_stop = 1'b0, blend_t = 1'b0;
    reg  [2:0]  w_slice = 3'd0;
    integer     X0, Y0, MW;
    always @* begin X0 = xl ? 8 : 96;  Y0 = xl ? 32 : 16;  MW = xl ? 624 : 448; end
    wire        in_maze = video_on && px >= X0 && px < X0 + MW && py >= Y0 && py < Y0 + 448;
    // maze_renderer gives maze_rgb 1 clk after px / py (in_maze at once)
    reg  [11:0] maze_rgb = 12'h000;
    always @(posedge clk) maze_rgb <= in_maze ? 12'h22D : 12'h000;

    // fake sprite at screen (300..315, 300..315), 2 clks of latency
    reg        spr_d1 = 0, spr_d2 = 0, whl_d1 = 0, whl_d2 = 0;
    always @(posedge clk) begin
        spr_d1 <= video_on && px >= 300 && px < 316 && py >= 300 && py < 316;
        spr_d2 <= spr_d1;
        // fake wheel at screen (150..249, 150..249)
        whl_d1 <= video_on && px >= 150 && px < 250 && py >= 150 && py < 250;
        whl_d2 <= whl_d1;
    end

    wire [3:0] r, g, b;
    pixel_mixer dut (
        .wheel_on(wheel_on), .wheel_stopped(w_stop), .wheel_slice(w_slice), .wheel_pix_on(whl_d2),
        .wheel_rgb(12'h812), .sprite_blend(blend_t && spr_d2),
        .clk(clk), .xl(xl), .timed(timed), .won(won), .clock_mss(mss), .video_on(video_on), .sprite_on(spr_d2), .in_maze(in_maze),
        .sprite_rgb(12'h0F0), .maze_rgb(maze_rgb), .game_state(state), .lives(lives),
        .px(px), .py(py), .score(score), .level(level), .menu_sel(menu_sel),
        .vga_r(r), .vga_g(g), .vga_b(b)
    );

    reg [7:0] scr  [0:32767];
    reg [7:0] font [0:511];
    initial begin
        $readmemh("screens.mem", scr);
        $readmemb("font.mem", font);
    end

    function [11:0] colour(input [1:0] c);
        case (c) 0: colour = 12'hEEE; 1: colour = 12'hFE4; 2: colour = 12'h4DF; default: colour = 12'hF44; endcase
    endfunction

    function [11:0] slice_colour(input integer k);
        case (k) 0: slice_colour = 12'hFE4; 1: slice_colour = 12'hF80; 2: slice_colour = 12'h8EF;
                 3: slice_colour = 12'hB5F; default: slice_colour = 12'h3D3; endcase
    endfunction

    function [11:0] model(input integer x, input integer y, input vid);
        integer page, code, code_in, d, trow, wk;
        reg [7:0] tcell, row;
        reg ink, maze, sprite, door, menu, wcol, whl;
        begin
            page = (state == 0) ? 0 : (state == 1) ? 1 : (state == 2) ? 3 :
                   (state == 5) ? 4 : (state == 6) ? (won ? 13 : 5) : (state == 7) ? 6 : 2;
            if (xl && page >= 2) page = page + 6;
            if (timed && page >= 2 && (y / 16 == 0 || (x / 16 >= 34 && y / 16 <= 9))) page = 7;
            trow = y / 16;
            if (wheel_on) begin
                page = 14;
                if (y / 16 == 26) begin page = 15; trow = w_slice; end
                else if (y / 16 == 28) begin page = 15; trow = w_stop ? 6 : 5; end
            end
            wcol = wheel_on && ((y / 16 >= 9 && y / 16 <= 17 && (y / 16 - 9) % 2 == 0) || y / 16 == 26);
            wk = (y / 16 == 26) ? w_slice : (y / 16 - 9) / 2;
            whl = x >= 150 && x < 250 && y >= 150 && y < 250;
            tcell = scr[page * 2048 + trow * 64 + (x / 16)];
            code_in = tcell[5:0];
            code = code_in;
            if (code_in >= 48 && code_in <= 52) begin
                if (timed)
                    d = (code_in == 52) ? mss[3:0] : (code_in == 51) ? mss[7:4] :
                        (code_in == 50) ? mss[11:8] : 0;
                else begin
                    d = score;
                    repeat (52 - code_in) d = d / 10;
                end
                code = 27 + d % 10;
            end
            if (code_in == 53) code = 27 + level;
            if (code_in >= 54 && code_in <= 56) code = (lives >= code_in - 53) ? 43 : 63;
            if (code_in == 45 || code_in == 46) code = (lives >= code_in - 41) ? 43 : 63;
            if (code_in >= 57 && code_in <= 61) code = (menu_sel == code_in - 57) ? 37 : 63;
            row  = font[code * 8 + (y % 16) / 2];
            ink  = (code_in != 0) && row[7 - (x % 16) / 2];
            maze = x >= X0 && x < X0 + MW && y >= Y0 && y < Y0 + 448;
            sprite = x >= 300 && x < 316 && y >= 300 && y < 316;
            door = maze && (y - Y0) / 16 == 11 &&
                   (xl ? (x >= 8 + 19*16 && x < 8 + 20*16) : (x >= 96 + 13*16 && x < 96 + 15*16)) &&
                   ((y - Y0) % 16 == 7 || (y - Y0) % 16 == 8);
            menu = (state == 0 || state == 1 || wheel_on);
            if (!vid)                             model = 12'h000;
            else if (menu)                        model = ink ? (wcol ? slice_colour(wk) : colour(tcell[7:6])) :
                                                          (wheel_on && whl) ? 12'h812 : 12'h000;
            else if (code_in != 0 && maze)        model = ink ? colour(tcell[7:6]) : 12'h000;
            else if (code_in == 62)               model = !ink ? 12'h000 :
                                                          (won || (x / 16 - 13) / 2 + 1 < level) ? 12'h3D3 :
                                                          ((x / 16 - 13) / 2 + 1 == level)       ? 12'hFE4 : 12'hF44;
            else if (sprite)                      model = blend_t ? 12'h186 : 12'h0F0;
            else if (maze)                        model = door ? 12'hF8C : 12'h22D;
            else if (ink)                         model = colour(tcell[7:6]);
            else                                  model = 12'h000;
        end
    endfunction

    integer errors = 0, x, y, k;
    reg [11:0] want [0:3];
    reg [11:0] img  [0:640*480-1];

    task sweep;
        begin
            for (k = 0; k < 4; k = k + 1) want[k] = 0;
            for (y = 0; y < 482; y = y + 1)
                for (x = 0; x < 800; x = x + 1) begin
                    @(negedge clk);
                    // output now belongs to the input of 3 clks ago
                    if (y > 0 || x >= 3) begin
                        if ({r, g, b} !== want[2]) begin
                            if (errors < 10)
                                $display("ERROR state %0d near (%0d,%0d): got %h expected %h",
                                         state, x - 3, y, {r, g, b}, want[2]);
                            errors = errors + 1;
                        end
                        if (x >= 3 && x - 3 < 640 && y < 480) img[y * 640 + x - 3] = {r, g, b};
                    end
                    want[2] = want[1]; want[1] = want[0];
                    px = x; py = (y < 480) ? y : 0;
                    video_on = (x < 640) && (y < 480);
                    want[0] = model(x, py, video_on);
                end
        end
    endtask

    task spot(input integer x, input integer y, input [11:0] c, input [8*40-1:0] what);
        if (img[y * 640 + x] !== c) begin
            $display("ERROR state %0d: %0s at (%0d,%0d) is %h, expected %h", state, what, x, y, img[y * 640 + x], c);
            errors = errors + 1;
        end
    endtask

    initial begin
        // START menu: 'M' of MAZE MUNCHER at text row 4, col 14 (yellow)
        state = 0; sweep;
        spot(14 * 16 + 2, 4 * 16, 12'hFE4, "menu title");
        spot(300, 300, 12'h000, "no sprite in the menu");
        // cursor '>' on the STANDARD line (text row 12, col 13), first glyph row;
        // menu lines are 2 text rows apart
        spot(13 * 16 + 4, 12 * 16, 12'hFE4, "menu cursor");
        spot(13 * 16 + 4, 20 * 16, 12'h000, "no cursor on SUPER SPECIAL");
        menu_sel = 3'd4; sweep;
        spot(13 * 16 + 4, 20 * 16, 12'hFE4, "cursor on SUPER SPECIAL (5th line)");
        state = 1; menu_sel = 3'd1; sweep;
        spot(14 * 16 + 4, 14 * 16, 12'hFE4, "difficulty cursor on NORMAL");
        // PLAYING: hearts for 2 lives, score 00120, sprite over maze
        state = 3; sweep;
        spot(1 * 16, 4 * 16 + 2, 12'hF44, "life heart 1");
        spot(3 * 16, 4 * 16 + 2, 12'h000, "life slot 3 empty");
        spot(36 * 16 + 6, 4 * 16, 12'hEEE, "score digit '1'");
        spot(300, 300, 12'h0F0, "sprite over maze");
        spot(200, 100, 12'h22D, "maze");
        spot(96 + 13 * 16 + 4, 16 + 11 * 16 + 7, 12'hF8C, "pen door");
        // READY banner: black box behind the text, over the maze
        state = 2; sweep;
        spot(16 * 16 + 4, 18 * 16 + 4, 12'h000, "banner box");
        // 5 lives (Easy): hearts 1..5 at text cols 1..5
        state = 3; lives = 3'd5; sweep;
        spot(5 * 16, 4 * 16 + 2, 12'hF44, "life heart 5");
        lives = 3'd4; sweep;
        spot(4 * 16, 4 * 16 + 2, 12'hF44, "life heart 4");
        spot(5 * 16, 4 * 16 + 2, 12'h000, "life slot 5 empty");
        lives = 3'd2;
        // PAUSED: menu over the maze, cursor on RESUME (text row 18, col 13)
        state = 7; menu_sel = 3'd0; sweep;
        spot(13 * 16 + 4, 18 * 16, 12'hFE4, "pause cursor on RESUME");
        menu_sel = 3'd1; sweep;
        spot(13 * 16 + 4, 19 * 16, 12'hFE4, "pause cursor on QUIT");
        state = 5; sweep;
        state = 6; sweep;
        spot(13 * 16 + 4, 17 * 16 + 4, 12'h000, "game over box");

        // ---- TIMED ----
        timed = 1'b1; xl = 1'b0; lives = 3'd2; level = 4'd3; score = 16'd999; mss = 12'h345;
        state = 3; sweep;
        spot(13 * 16 + 6, 6, 12'h3D3, "TIMED dot 1 green (done)");
        spot(15 * 16 + 6, 6, 12'h3D3, "TIMED dot 2 green (done)");
        spot(17 * 16 + 6, 6, 12'hFE4, "TIMED dot 3 yellow (current)");
        spot(27 * 16 + 6, 6, 12'hF44, "TIMED dot 8 red (to come)");
        spot(34 * 16 + 2, 2 * 16, 12'h4DF, "TIMED 'T' of TIME");
        spot(34 * 16 + 2, 7 * 16, 12'h4DF, "TIMED 'L' of LEVEL");
        spot(1 * 16, 4 * 16 + 2, 12'hF44, "TIMED life heart 1 (left HUD unchanged)");
        state = 2; sweep;
        spot(16 * 16 + 4, 18 * 16 + 4, 12'h000, "TIMED READY box");
        state = 7; sweep;
        level = 4'd8; state = 6; won = 1'b1; mss = 12'h012; sweep;
        spot(16 * 16 + 2, 18 * 16 + 2, 12'hFE4, "YOU WIN 'Y'");
        spot(27 * 16 + 6, 6, 12'h3D3, "won: dot 8 green");
        won = 1'b0; sweep;                       // lost: GAME OVER page
        spot(15 * 16 + 2, 18 * 16 + 2, 12'hF44, "TIMED GAME OVER 'G'");
        state = 0; sweep;                        // the menu is not affected
        timed = 1'b0; level = 4'd3; score = 16'd120;

        // ---- XL ----
        xl = 1'b1;
        state = 0; menu_sel = 3'd1; sweep;
        spot(13 * 16 + 4, 14 * 16, 12'hFE4, "XL: mode menu unchanged, cursor on XL");
        state = 3; lives = 3'd5; score = 16'd4321; level = 4'd7; sweep;
        spot(7 * 16, 0 * 16 + 2, 12'hF44, "XL HUD heart 1");
        spot(11 * 16, 0 * 16 + 2, 12'hF44, "XL HUD heart 5");
        spot(1 * 16 + 2, 0 * 16, 12'h4DF, "XL HUD 'L' of LIVES");
        spot(5, 40, 12'h000, "left of the XL maze");
        spot(10, 40, 12'h22D, "XL maze left edge");
        spot(629, 470, 12'h22D, "XL maze right edge");
        spot(634, 470, 12'h000, "right of the XL maze");
        spot(8 + 19 * 16 + 4, 32 + 11 * 16 + 7, 12'hF8C, "XL pen door");
        spot(96 + 13 * 16 + 4, 32 + 11 * 16 + 7, 12'h22D, "no door at the standard place in XL");
        spot(300, 300, 12'h0F0, "XL sprite over maze");
        lives = 3'd2; sweep;
        spot(9 * 16, 0 * 16 + 2, 12'h000, "XL life slot 3 empty");
        state = 2; sweep;
        spot(16 * 16 + 4, 19 * 16 + 4, 12'h000, "XL READY box (row 19)");
        state = 7; menu_sel = 3'd1; sweep;
        spot(13 * 16 + 4, 20 * 16, 12'hFE4, "XL pause cursor on QUIT (row 20)");
        state = 5; sweep;
        state = 6; sweep;
        state = 4; sweep;

        // ---- SUPER SPECIAL ----
        xl = 1'b0; lives = 3'd3; level = 4'd4;
        state = 2; wheel_on = 1'b1; w_slice = 3'd2; w_stop = 1'b0; sweep;
        spot(200, 200, 12'h812, "wheel drawn behind the text");
        spot(300, 300, 12'h000, "no sprite on the wheel page");
        spot(23 * 16 + 4,  9 * 16 + 4, 12'hFE4, "legend box NORMAL");
        spot(23 * 16 + 4, 11 * 16 + 4, 12'hF80, "legend box MAX MUNCH");
        spot(23 * 16 + 4, 13 * 16 + 4, 12'h8EF, "legend box MAGNETIC ICE");
        spot(23 * 16 + 4, 15 * 16 + 4, 12'hB5F, "legend box PORTAL");
        spot(23 * 16 + 4, 17 * 16 + 4, 12'h3D3, "legend box COMBO");
        spot(29 * 16 + 2, 28 * 16, 12'h000, "hint SPIN (no 5th letter)");
        k = 0;
        for (y = 26 * 16; y < 27 * 16; y = y + 1)
            for (x = 0; x < 640; x = x + 1) if (img[y * 640 + x] == 12'h8EF) k = k + 1;
        if (k < 50) begin $display("ERROR: slice name row not in the ICE colour (%0d px)", k); errors = errors + 1; end
        w_stop = 1'b1; w_slice = 3'd3; sweep;
        spot(29 * 16 + 2, 28 * 16, 12'hEEE, "hint START (its last T)");
        w_slice = 3'd4; sweep;
        wheel_on = 1'b0;
        state = 3; blend_t = 1'b1; sweep;
        spot(300, 300, 12'h186, "see-through sprite mixed with the maze");
        blend_t = 1'b0;

        if (errors == 0) $display("tb_pixel_mixer: PASS");
        else             $display("tb_pixel_mixer: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
