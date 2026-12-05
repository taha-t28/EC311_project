`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// sprite_engine.v  --  draws the player and 4 enemies from ROM bitmaps (Role 2)
//
// Sprites are 16x16, 2 bits per pixel: 0 = transparent, 1 = body colour,
// 2 = white, 3 = dark. Bitmaps (all original art) come from
//   sprite_player.mem  {dir[1:0], frame, row[3:0], col[3:0]}  4 dirs x 2 frames
//   sprite_enemy.mem   {frightened, frame, row[3:0], col[3:0]}
// made by tools/gen_assets.tcl. Enemies are coloured per enemy; frightened
// enemies are all blue.
//
// Sprite positions are in maze pixels (the maze's top-left is screen 96,16).
// Horizontal distance is taken modulo 448, so a sprite in the side tunnel is
// drawn partly on the right edge and partly on the left edge of the maze.
// Nothing is drawn outside the maze.
//
// Pipeline: 2 clks from px/py to sprite_on/sprite_rgb (stage 1: box test,
// stage 2: ROM + colour). pixel_mixer expects exactly this latency.
// Priority: player on top, then enemy 0, 1, 2, 3.
// -----------------------------------------------------------------------------
module sprite_engine #(
    parameter PLAYER_MEM = "sprite_player.mem",
    parameter ENEMY_MEM  = "sprite_enemy.mem"
) (
    input  wire        clk,
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire [8:0]  player_x,
    input  wire [8:0]  player_y,
    input  wire [1:0]  player_dir,
    input  wire        anim_frame,
    input  wire [35:0] enemy_x_all,
    input  wire [35:0] enemy_y_all,
    input  wire [3:0]  enemy_frightened,
    output reg         sprite_on = 1'b0,
    output reg  [11:0] sprite_rgb = 12'h000
);
    localparam X0 = 96, Y0 = 16;

    (* rom_style = "distributed" *) reg [1:0] player_rom [0:2047];
    (* rom_style = "distributed" *) reg [1:0] enemy_rom  [0:1023];
    initial begin
        $readmemh(PLAYER_MEM, player_rom);
        $readmemh(ENEMY_MEM,  enemy_rom);
    end

    // colours: player body, enemy bodies, frightened body, white, dark
    localparam [11:0] C_PLAYER = 12'hFA0, C_SCARED = 12'h33F,
                      C_WHITE  = 12'hFFF, C_DARK   = 12'h000;
    function [11:0] enemy_colour(input [1:0] i);
        case (i)
            2'd0: enemy_colour = 12'hF33;   // red
            2'd1: enemy_colour = 12'hC5F;   // violet
            2'd2: enemy_colour = 12'h5E3;   // lime
            default: enemy_colour = 12'h4CF; // sky
        endcase
    endfunction

    // is screen pixel (px, py) inside the sprite at maze position (x, y)?
    // returns {hit, row[3:0], col[3:0]}
    function [8:0] box(input [9:0] sx_scr, input [9:0] sy_scr, input [8:0] x, input [8:0] y);
        reg [9:0] mx, my, dx, dy;
        reg       in_maze;
        begin
            in_maze = (sx_scr >= X0) && (sx_scr < X0 + 448) && (sy_scr >= Y0) && (sy_scr < Y0 + 448);
            mx = sx_scr - X0;
            my = sy_scr - Y0;
            dx = {1'b0, mx[8:0]} - {1'b0, x};
            if (dx[9]) dx = dx + 10'd448;             // wrap round the tunnel
            dy = my - {1'b0, y};
            box = {in_maze && (dx < 10'd16) && (dy < 10'd16), dy[3:0], dx[3:0]};
        end
    endfunction

    // ---- stage 1: box tests ----
    reg [8:0] hit_p = 9'd0;
    reg [8:0] hit_e [0:3];
    reg [1:0] dir_1 = 2'd0;
    reg       anim_1 = 1'b0;
    reg [3:0] scared_1 = 4'd0;
    integer i;
    always @(posedge clk) begin
        hit_p <= box(px, py, player_x, player_y);
        for (i = 0; i < 4; i = i + 1)
            hit_e[i] <= box(px, py, enemy_x_all[9*i +: 9], enemy_y_all[9*i +: 9]);
        dir_1    <= player_dir;
        anim_1   <= anim_frame;
        scared_1 <= enemy_frightened;
    end

    // ---- stage 2: ROM lookups, colours, priority ----
    wire [1:0] p_pix = player_rom[{dir_1, anim_1, hit_p[7:0]}];
    reg  [1:0] e_pix [0:3];
    always @* begin
        for (i = 0; i < 4; i = i + 1)
            e_pix[i] = enemy_rom[{scared_1[i], anim_1, hit_e[i][7:0]}];
    end

    function [11:0] colour(input [1:0] pix, input [11:0] body);
        case (pix)
            2'd1:    colour = body;
            2'd2:    colour = C_WHITE;
            default: colour = C_DARK;
        endcase
    endfunction

    reg        on_n;
    reg [11:0] rgb_n;
    always @* begin
        on_n  = 1'b0;
        rgb_n = 12'h000;
        for (i = 3; i >= 0; i = i - 1)               // lowest number wins
            if (hit_e[i][8] && e_pix[i] != 2'd0) begin
                on_n  = 1'b1;
                rgb_n = colour(e_pix[i], scared_1[i] ? C_SCARED : enemy_colour(i));
            end
        if (hit_p[8] && p_pix != 2'd0) begin
            on_n  = 1'b1;
            rgb_n = colour(p_pix, C_PLAYER);
        end
    end

    always @(posedge clk) begin
        sprite_on  <= on_n;
        sprite_rgb <= rgb_n;
    end
endmodule
