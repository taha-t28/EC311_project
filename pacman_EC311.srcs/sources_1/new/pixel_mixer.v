`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// pixel_mixer.v  --  final colour of each pixel: menus, HUD, banners (Role 2)
//
// Priority in the game screens: banner text, sprite, maze, HUD text, black.
// In the two menu screens only the menu text is drawn. Outside video_on: black.
//
// Text: the screen is a 40 x 30 grid of 16x16 cells, each an 8x8 glyph from
// font.mem drawn twice the size. What every cell shows comes from
// screens.mem (made by tools/gen_assets.tcl), one 40 x 30 page per screen:
//   game_state 0 START -> page 0 (game-mode menu)
//   game_state 1 DIFF  -> page 1 (difficulty menu)
//   READY 3, LEVEL_CLEAR 4, GAME_OVER 5, PLAYING / DYING 2 (HUD only),
//   PAUSED 6 (pause menu over the maze)
//   XL (xl = 1): the game pages 2..6 become 8..12, laid out for the XL maze
//   (HUD on one line across the top strip, banners one row lower)
//   TIMED (timed = 1): text row 0 and the right-hand HUD (cols 34..39, rows
//   0..9) of the game pages come from page 7 instead: 8 level dots (code 62,
//   green = level done, yellow = current, red = still to come; all green
//   once won) and TIME M:SS, where the score digits 50..52 show clock_mss.
//   GAME_OVER with won = 1 shows page 13 (YOU WIN).
//   SUPER SPECIAL's wheel (wheel_on, during READY): page 14 (title, LEVEL,
//   colour legend) drawn like a menu, with the wheel from wheel.v
//   (wheel_pix_on / wheel_rgb, 2 clks after px/py like the sprites) behind
//   the text. Text row 26 comes from page 15 row wheel_slice (the name of the
//   slice under the pointer) and row 28 from page 15 row 5 (SPIN hint) or,
//   once the wheel has stopped, row 6 (START hint). The legend rows 9, 11,
//   .. 17 are drawn in the colour of slice 0..4 and row 26 in the colour of
//   wheel_slice (code 47 is the legend's colour box).
//   Max Munch: a sprite pixel with sprite_blend is mixed 50/50 (per 4-bit
//   channel) with the maze colour under it.
// A few character codes are placeholders filled in here: the 5 score digits,
// the level digit, 5 life hearts (54..56, then 45, 46) and the menu cursor
// (57..61 = line 0..4).
// The pen door (maze row 11, cols 13-14; XL col 19) is drawn as a thin pink bar.
//
// Timing (all on clk, one result per clk):
//   px, py, video_on, in_maze            come straight from vga_sync /
//                                        maze_renderer (stage 0)
//   maze_rgb                             from maze_renderer, 1 clk later
//   sprite_on, sprite_rgb                come from sprite_engine, 2 clks later
//   vga_r/g/b                            registered: 3 clks after px/py, so
//                                        top.v delays hsync/vsync by 3 too
// -----------------------------------------------------------------------------
module pixel_mixer #(
    parameter FONT_MEM   = "font.mem",
    parameter SCREEN_MEM = "screens.mem"
) (
    input  wire        clk,
    input  wire        xl,
    input  wire        timed,
    input  wire        won,
    input  wire [11:0] clock_mss,       // TIMED clock {M, S tens, S ones} BCD
    input  wire        video_on,
    input  wire        sprite_on,
    input  wire        in_maze,
    input  wire [11:0] sprite_rgb,
    input  wire [11:0] maze_rgb,
    input  wire [2:0]  game_state,
    input  wire [2:0]  lives,
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire [15:0] score,
    input  wire [3:0]  level,
    input  wire [2:0]  menu_sel,
    input  wire        wheel_on,        // SUPER SPECIAL wheel screen
    input  wire        wheel_stopped,
    input  wire [2:0]  wheel_slice,
    input  wire        wheel_pix_on,
    input  wire [11:0] wheel_rgb,
    input  wire        sprite_blend,    // Max Munch see-through enemy pixel
    output reg  [3:0]  vga_r = 4'd0,
    output reg  [3:0]  vga_g = 4'd0,
    output reg  [3:0]  vga_b = 4'd0
);
    localparam [2:0] ST_START = 3'd0, ST_DIFF = 3'd1, ST_READY = 3'd2, ST_PLAY = 3'd3,
                     ST_DYING = 3'd4, ST_CLEAR = 3'd5, ST_OVER = 3'd6, ST_PAUSE = 3'd7;

    (* rom_style = "block" *)       reg [7:0] screen_rom [0:32767];
    (* rom_style = "distributed" *) reg [7:0] font_rom   [0:511];
    initial begin
        $readmemh(SCREEN_MEM, screen_rom);
        $readmemb(FONT_MEM,   font_rom);
    end

    // which text page, and which row of it
    reg [3:0] page;
    reg [4:0] trow;
    always @* begin
        trow = py[8:4];
        case (game_state)
            ST_START: page = 4'd0;
            ST_DIFF:  page = 4'd1;
            ST_READY: page = 4'd3;
            ST_CLEAR: page = 4'd4;
            ST_OVER:  page = won ? 4'd13 : 4'd5;
            ST_PAUSE: page = 4'd6;
            default:  page = 4'd2;
        endcase
        if (xl && page >= 4'd2) page = page + 4'd6;
        // TIMED: the top row and the right-hand HUD come from the overlay page
        if (timed && page >= 4'd2 && (py[8:4] == 5'd0 || (px[9:4] >= 6'd34 && py[8:4] <= 5'd9)))
            page = 4'd7;
        // SUPER SPECIAL wheel: page 14, the slice name and hint from page 15
        if (wheel_on) begin
            page = 4'd14;
            if (py[8:4] == 5'd26) begin
                page = 4'd15;  trow = {2'b00, wheel_slice};
            end else if (py[8:4] == 5'd28) begin
                page = 4'd15;  trow = wheel_stopped ? 5'd6 : 5'd5;
            end
        end
    end
    wire menu = (game_state == ST_START) || (game_state == ST_DIFF) || wheel_on;

    function [11:0] slice_colour(input [2:0] k);
        case (k)
            3'd0: slice_colour = 12'hFE4;  3'd1: slice_colour = 12'hF80;
            3'd2: slice_colour = 12'h8EF;  3'd3: slice_colour = 12'hB5F;
            default: slice_colour = 12'h3D3;
        endcase
    endfunction
    // wheel page text in a slice colour: the legend rows and the name row
    wire [4:0] lrow = py[8:4] - 5'd9;
    wire       wcol = wheel_on && ((py[8:4] >= 5'd9 && py[8:4] <= 5'd17 && !lrow[0]) ||
                                   py[8:4] == 5'd26);
    wire [2:0] wk   = (py[8:4] == 5'd26) ? wheel_slice : lrow[3:1];

    // score digits for the HUD (TIMED: the clock in the last three)
    wire [19:0] score_bcd;
    bin2bcd u_bcd (.clk(clk), .bin(score), .bcd(score_bcd));
    wire [19:0] hud_bcd = timed ? {8'd0, clock_mss} : score_bcd;

    // pen door bar, maze row 11 cols 13..14 (XL: col 19), pixel rows 7..8 of the tile
    wire [9:0] my = py - (xl ? 10'd32 : 10'd16);
    wire [9:0] door_x0 = xl ? 10'd8 + 19*16 : 10'd96 + 13*16;
    wire [9:0] door_x1 = xl ? 10'd8 + 20*16 : 10'd96 + 15*16;
    wire door = in_maze && (my[8:4] == 5'd11) && (px >= door_x0) &&
                (px < door_x1) && (my[3:0] == 4'd7 || my[3:0] == 4'd8);

    // ---- stage 1: page lookup (block ROM, registered read) ----
    reg [7:0]  cell_1 = 8'd0;
    reg [2:0]  gx_1 = 3'd0, gy_1 = 3'd0;
    reg [5:0]  col_1 = 6'd0;
    reg        vid_1 = 1'b0, maze_on_1 = 1'b0, menu_1 = 1'b0;
    reg        wcol_1 = 1'b0, wheel_1 = 1'b0;
    reg [2:0]  wk_1 = 3'd0;
    reg        door_1 = 1'b0;
    always @(posedge clk) begin
        cell_1    <= screen_rom[{page, trow, px[9:4]}];
        wcol_1    <= wcol;
        wk_1      <= wk;
        wheel_1   <= wheel_on;
        gx_1      <= px[3:1];
        col_1     <= px[9:4];
        gy_1      <= py[3:1];
        vid_1     <= video_on;
        maze_on_1 <= in_maze;
        door_1    <= door;
        menu_1    <= menu;
    end

    // ---- stage 2: placeholders, font lookup ----
    wire [5:0] code_in = cell_1[5:0];
    reg  [5:0] code;
    reg  [3:0] digit;
    always @* begin
        digit = 4'd0;
        code  = code_in;
        if (code_in >= 6'd48 && code_in <= 6'd52) begin          // score digit
            digit = hud_bcd[4 * (6'd52 - code_in) +: 4];
            code  = 6'd27 + {2'b00, digit};
        end else if (code_in == 6'd53) begin                     // level digit
            digit = (level > 4'd9) ? 4'd9 : level;
            code  = 6'd27 + {2'b00, digit};
        end else if (code_in >= 6'd54 && code_in <= 6'd56) begin // life heart 1..3
            code  = ({3'd0, lives} >= code_in - 6'd53) ? 6'd43 : 6'd63;
        end else if (code_in == 6'd45 || code_in == 6'd46) begin // life heart 4..5
            code  = ({3'd0, lives} >= code_in - 6'd41) ? 6'd43 : 6'd63;
        end else if (code_in >= 6'd57 && code_in <= 6'd61) begin // menu cursor
            code  = ({3'd0, menu_sel} == code_in - 6'd57) ? 6'd37 : 6'd63;
        end
    end
    wire [7:0] glyph_row = font_rom[{code, gy_1}];

    function [11:0] text_colour(input [1:0] c);
        case (c)
            2'd0: text_colour = 12'hEEE;   // white
            2'd1: text_colour = 12'hFE4;   // yellow
            2'd2: text_colour = 12'h4DF;   // cyan
            default: text_colour = 12'hF44; // red
        endcase
    endfunction

    // TIMED level dot at text col 13 + 2i is dot i (level i+1)
    wire [5:0] dot_off = col_1 - 6'd13;
    wire [3:0] dot_lvl = {1'b0, dot_off[3:1]} + 4'd1;
    wire [11:0] dot_rgb = (won || dot_lvl < level) ? 12'h3D3 :      // green: done
                          (dot_lvl == level)       ? 12'hFE4 :      // yellow: now
                                                     12'hF44;       // red: to come

    reg        txt_pix_2 = 1'b0;                       // pixel is text ink
    reg        banner_2 = 1'b0;                        // cell over the maze, opaque
    reg [11:0] txt_rgb_2 = 12'd0, maze_2 = 12'd0;
    reg        vid_2 = 1'b0, maze_on_2 = 1'b0, menu_2 = 1'b0, wheel_2 = 1'b0;
    always @(posedge clk) begin
        txt_pix_2  <= (code_in != 6'd0) && glyph_row[3'd7 - gx_1];
        banner_2   <= (code_in != 6'd0) && maze_on_1;
        txt_rgb_2  <= (code_in == 6'd62) ? dot_rgb :
                      wcol_1 ? slice_colour(wk_1) : text_colour(cell_1[7:6]);
        wheel_2    <= wheel_1;
        maze_2     <= door_1 ? 12'hF8C : maze_rgb;     // maze_rgb is stage 1
        maze_on_2  <= maze_on_1;
        vid_2      <= vid_1;
        menu_2     <= menu_1;
    end

    // ---- stage 3: mix ----
    // 50/50 mix of a see-through sprite pixel with the maze under it
    wire [11:0] under = maze_on_2 ? maze_2 : 12'h000;
    wire [4:0]  mix_r = {1'b0, sprite_rgb[11:8]} + {1'b0, under[11:8]};
    wire [4:0]  mix_g = {1'b0, sprite_rgb[7:4]}  + {1'b0, under[7:4]};
    wire [4:0]  mix_b = {1'b0, sprite_rgb[3:0]}  + {1'b0, under[3:0]};
    reg [11:0] rgb;
    always @* begin
        if (!vid_2)
            rgb = 12'h000;
        else if (menu_2)
            rgb = txt_pix_2 ? txt_rgb_2 :
                  (wheel_2 && wheel_pix_on) ? wheel_rgb : 12'h000;
        else if (banner_2)
            rgb = txt_pix_2 ? txt_rgb_2 : 12'h000;
        else if (sprite_on)
            rgb = sprite_blend ? {mix_r[4:1], mix_g[4:1], mix_b[4:1]} : sprite_rgb;
        else if (maze_on_2)
            rgb = maze_2;
        else if (txt_pix_2)
            rgb = txt_rgb_2;
        else
            rgb = 12'h000;
    end

    always @(posedge clk)
        {vga_r, vga_g, vga_b} <= rgb;
endmodule
