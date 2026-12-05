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
//   READY 3, LEVEL_CLEAR 4, GAME_OVER 5, PLAYING / DYING 2 (HUD only)
// A few character codes are placeholders filled in here: the 5 score digits,
// the level digit, 3 life hearts and the menu cursor.
// The pen door (maze row 11, cols 13-14) is drawn as a thin pink bar.
//
// Timing (all on clk, one result per clk):
//   px, py, video_on, in_maze, maze_rgb  come straight from vga_sync /
//                                        maze_renderer (stage 0)
//   sprite_on, sprite_rgb                come from sprite_engine, 2 clks later
//   vga_r/g/b                            registered: 3 clks after px/py, so
//                                        top.v delays hsync/vsync by 3 too
// -----------------------------------------------------------------------------
module pixel_mixer #(
    parameter FONT_MEM   = "font.mem",
    parameter SCREEN_MEM = "screens.mem"
) (
    input  wire        clk,
    input  wire        video_on,
    input  wire        sprite_on,
    input  wire        in_maze,
    input  wire [11:0] sprite_rgb,
    input  wire [11:0] maze_rgb,
    input  wire [2:0]  game_state,
    input  wire [1:0]  lives,
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire [15:0] score,
    input  wire [3:0]  level,
    input  wire [1:0]  menu_sel,
    output reg  [3:0]  vga_r = 4'd0,
    output reg  [3:0]  vga_g = 4'd0,
    output reg  [3:0]  vga_b = 4'd0
);
    localparam [2:0] ST_START = 3'd0, ST_DIFF = 3'd1, ST_READY = 3'd2, ST_PLAY = 3'd3,
                     ST_DYING = 3'd4, ST_CLEAR = 3'd5, ST_OVER = 3'd6;

    (* rom_style = "block" *)       reg [7:0] screen_rom [0:16383];
    (* rom_style = "distributed" *) reg [7:0] font_rom   [0:511];
    initial begin
        $readmemh(SCREEN_MEM, screen_rom);
        $readmemb(FONT_MEM,   font_rom);
    end

    // which text page
    reg [2:0] page;
    always @* begin
        case (game_state)
            ST_START: page = 3'd0;
            ST_DIFF:  page = 3'd1;
            ST_READY: page = 3'd3;
            ST_CLEAR: page = 3'd4;
            ST_OVER:  page = 3'd5;
            default:  page = 3'd2;
        endcase
    end
    wire menu = (game_state == ST_START) || (game_state == ST_DIFF);

    // score digits for the HUD
    wire [19:0] score_bcd;
    bin2bcd u_bcd (.clk(clk), .bin(score), .bcd(score_bcd));

    // pen door bar, maze row 11 cols 13..14, pixel rows 7..8 of the tile
    wire [9:0] my = py - 10'd16;
    wire door = in_maze && (my[8:4] == 5'd11) && (px >= 10'd96 + 13*16) &&
                (px < 10'd96 + 15*16) && (my[3:0] == 4'd7 || my[3:0] == 4'd8);

    // ---- stage 1: page lookup (block ROM, registered read) ----
    reg [7:0]  cell_1 = 8'd0;
    reg [2:0]  gx_1 = 3'd0, gy_1 = 3'd0;
    reg        vid_1 = 1'b0, maze_on_1 = 1'b0, menu_1 = 1'b0;
    reg [11:0] maze_1 = 12'd0;
    always @(posedge clk) begin
        cell_1    <= screen_rom[{page, py[8:4], px[9:4]}];
        gx_1      <= px[3:1];
        gy_1      <= py[3:1];
        vid_1     <= video_on;
        maze_on_1 <= in_maze;
        maze_1    <= door ? 12'hF8C : maze_rgb;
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
            digit = score_bcd[4 * (6'd52 - code_in) +: 4];
            code  = 6'd27 + {2'b00, digit};
        end else if (code_in == 6'd53) begin                     // level digit
            digit = (level > 4'd9) ? 4'd9 : level;
            code  = 6'd27 + {2'b00, digit};
        end else if (code_in >= 6'd54 && code_in <= 6'd56) begin // life heart
            code  = ({4'd0, lives} >= code_in - 6'd53) ? 6'd43 : 6'd63;
        end else if (code_in >= 6'd57 && code_in <= 6'd60) begin // menu cursor
            code  = ({4'd0, menu_sel} == code_in - 6'd57) ? 6'd37 : 6'd63;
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

    reg        txt_pix_2 = 1'b0;                       // pixel is text ink
    reg        banner_2 = 1'b0;                        // cell over the maze, opaque
    reg [11:0] txt_rgb_2 = 12'd0, maze_2 = 12'd0;
    reg        vid_2 = 1'b0, maze_on_2 = 1'b0, menu_2 = 1'b0;
    always @(posedge clk) begin
        txt_pix_2  <= (code_in != 6'd0) && glyph_row[3'd7 - gx_1];
        banner_2   <= (code_in != 6'd0) && maze_on_1;
        txt_rgb_2  <= text_colour(cell_1[7:6]);
        maze_2     <= maze_1;
        maze_on_2  <= maze_on_1;
        vid_2      <= vid_1;
        menu_2     <= menu_1;
    end

    // ---- stage 3: mix ----
    reg [11:0] rgb;
    always @* begin
        if (!vid_2)
            rgb = 12'h000;
        else if (menu_2)
            rgb = txt_pix_2 ? txt_rgb_2 : 12'h000;
        else if (banner_2)
            rgb = txt_pix_2 ? txt_rgb_2 : 12'h000;
        else if (sprite_on)
            rgb = sprite_rgb;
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
