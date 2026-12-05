`timescale 1ns / 1ps
// tb_pixel_mixer: sweeps whole screens in each game state and compares every
// output pixel (3 clks later) with a model made from screens.mem / font.mem,
// with a fake maze (blue inside the maze area) and a fake 16x16 green sprite
// arriving 2 clks after px/py like sprite_engine's. Also spot-checks a few
// pixels by hand: the menu title, a life heart, a score digit, the black box
// behind a banner, the sprite over the maze and black outside video_on.
module tb_pixel_mixer;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [9:0]  px = 0, py = 0;
    reg         video_on = 0;
    reg  [2:0]  state = 0;
    reg  [1:0]  lives = 2'd2;
    reg  [15:0] score = 16'd120;
    reg  [3:0]  level = 4'd3;
    reg  [1:0]  menu_sel = 2'd0;
    wire        in_maze = video_on && px >= 96 && px < 544 && py >= 16 && py < 464;
    wire [11:0] maze_rgb = in_maze ? 12'h22D : 12'h000;

    // fake sprite at screen (300..315, 300..315), 2 clks of latency
    reg        spr_d1 = 0, spr_d2 = 0;
    always @(posedge clk) begin
        spr_d1 <= video_on && px >= 300 && px < 316 && py >= 300 && py < 316;
        spr_d2 <= spr_d1;
    end

    wire [3:0] r, g, b;
    pixel_mixer dut (
        .clk(clk), .video_on(video_on), .sprite_on(spr_d2), .in_maze(in_maze),
        .sprite_rgb(12'h0F0), .maze_rgb(maze_rgb), .game_state(state), .lives(lives),
        .px(px), .py(py), .score(score), .level(level), .menu_sel(menu_sel),
        .vga_r(r), .vga_g(g), .vga_b(b)
    );

    reg [7:0] scr  [0:16383];
    reg [7:0] font [0:511];
    initial begin
        $readmemh("screens.mem", scr);
        $readmemb("font.mem", font);
    end

    function [11:0] colour(input [1:0] c);
        case (c) 0: colour = 12'hEEE; 1: colour = 12'hFE4; 2: colour = 12'h4DF; default: colour = 12'hF44; endcase
    endfunction

    function [11:0] model(input integer x, input integer y, input vid);
        integer page, code, code_in, d;
        reg [7:0] tcell, row;
        reg ink, maze, sprite, door, menu;
        begin
            page = (state == 0) ? 0 : (state == 1) ? 1 : (state == 2) ? 3 :
                   (state == 5) ? 4 : (state == 6) ? 5 : 2;
            tcell = scr[page * 2048 + (y / 16) * 64 + (x / 16)];
            code_in = tcell[5:0];
            code = code_in;
            if (code_in >= 48 && code_in <= 52) begin
                d = score;
                repeat (52 - code_in) d = d / 10;
                code = 27 + d % 10;
            end
            if (code_in == 53) code = 27 + level;
            if (code_in >= 54 && code_in <= 56) code = (lives >= code_in - 53) ? 43 : 63;
            if (code_in >= 57 && code_in <= 60) code = (menu_sel == code_in - 57) ? 37 : 63;
            row  = font[code * 8 + (y % 16) / 2];
            ink  = (code_in != 0) && row[7 - (x % 16) / 2];
            maze = x >= 96 && x < 544 && y >= 16 && y < 464;
            sprite = x >= 300 && x < 316 && y >= 300 && y < 316;
            door = maze && (y - 16) / 16 == 11 && x >= 96 + 13*16 && x < 96 + 15*16 &&
                   ((y - 16) % 16 == 7 || (y - 16) % 16 == 8);
            menu = (state == 0 || state == 1);
            if (!vid)                             model = 12'h000;
            else if (menu)                        model = ink ? colour(tcell[7:6]) : 12'h000;
            else if (code_in != 0 && maze)        model = ink ? colour(tcell[7:6]) : 12'h000;
            else if (sprite)                      model = 12'h0F0;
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
        // cursor '>' on the STANDARD line (text row 13, col 14), first glyph row
        spot(14 * 16 + 4, 13 * 16, 12'hFE4, "menu cursor");
        state = 1; sweep;
        spot(15 * 16 + 4, 13 * 16, 12'hFE4, "difficulty cursor");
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
        state = 5; sweep;
        state = 6; sweep;
        spot(13 * 16 + 4, 17 * 16 + 4, 12'h000, "game over box");

        if (errors == 0) $display("tb_pixel_mixer: PASS");
        else             $display("tb_pixel_mixer: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
