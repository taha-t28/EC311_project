`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// sprite_engine.v  --  draws the player and 5 enemies from ROM bitmaps (Role 2)
//
// Sprites are 16x16, 2 bits per pixel: 0 = transparent, 1 = body colour,
// 2 = white, 3 = dark. Bitmaps (all original art) come from
//   sprite_player.mem  {dir[1:0], frame, row[3:0], col[3:0]}  4 dirs x 2 frames
//   sprite_enemy.mem   {frightened, frame, row[3:0], col[3:0]}
// made by tools/gen_assets.tcl. Enemies are coloured per enemy; frightened
// enemies are all blue. player_white (from powerup_flash) draws the player's
// body white instead of amber: the power-up ending warning.
//
// Sprite positions are in maze pixels. The maze's top-left is screen (96,16)
// and it is 448 px wide, or with xl (XL mode) (8,32) and 624 px wide.
// Horizontal distance is taken modulo the width, so a sprite in the side
// tunnel is drawn partly on the right edge and partly on the left edge of the
// maze. Nothing is drawn outside the maze.
//
// MRS. MUNCH (mrs = 1): the player is Mrs. Munch instead, from
//   sprite_mrs.mem     {dir[1:0], frame, row[3:0], col[3:0]}, 3 bits a pixel:
//                      0 transparent, 1 body (pink), 2 white, 3 dark, 4 bow
// and the bonus item is drawn when item_on, at (item_x, item_y), from
//   sprite_item.mem    {item[2:0], row[3:0], col[3:0]}: 0 transparent,
//                      1..3 the item's own three colours (item_colour below)
// The item is drawn under the enemies.
//
// enemy_on[i] = 0 hides enemy i (enemy 4 only plays in XL). Enemy 4 has no
// colour of its own: it is drawn in the colour of enemy e4_kind, whose
// personality it copies.
//
// SUPER SPECIAL (game_fsm drives these; all 0 in the other modes):
//   ice        enemies are drawn icy (body BEF, eye FFF, pupil 48A) and do not
//              animate (frame 0)
//   see_through Max Munch: when an enemy pixel is on top, sprite_blend = 1 and
//              pixel_mixer mixes it 50/50 with the maze colour under it
//   swirl_on   the portal swirl at power-up spot swirl_spot (0 row 3 col 1,
//              1 row 3 col 26, 2 row 19 col 1, 3 row 19 col 26), on top of
//              everything, from swirl.mem (tools/gen_wheel.py, same rule as
//              its preview): two purple (B5F) spiral arms on dark purple (304)
//              that turn as swirl_phase counts the frames of the wait
//
// Pipeline: 2 clks from px/py to sprite_on/sprite_rgb (stage 1: box test,
// stage 2: ROM + colour). pixel_mixer expects exactly this latency.
// Priority: player on top, then enemy 0, 1, 2, 3, 4, then the bonus item.
// -----------------------------------------------------------------------------
module sprite_engine #(
    parameter PLAYER_MEM = "sprite_player.mem",
    parameter ENEMY_MEM  = "sprite_enemy.mem",
    parameter MRS_MEM    = "sprite_mrs.mem",
    parameter ITEM_MEM   = "sprite_item.mem",
    parameter SWIRL_MEM  = "swirl.mem"
) (
    input  wire        clk,
    input  wire        xl,
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire [9:0]  player_x,
    input  wire [8:0]  player_y,
    input  wire [1:0]  player_dir,
    input  wire        player_white,
    input  wire        anim_frame,
    input  wire [49:0] enemy_x_all,      // 10 bits per enemy
    input  wire [44:0] enemy_y_all,      //  9 bits per enemy
    input  wire [4:0]  enemy_frightened,
    input  wire [4:0]  enemy_on,
    input  wire [1:0]  e4_kind,
    input  wire        mrs,
    input  wire        item_on,
    input  wire [9:0]  item_x,
    input  wire [8:0]  item_y,
    input  wire [2:0]  item_kind,
    input  wire        ice,              // SUPER (see above)
    input  wire        see_through,
    input  wire        swirl_on,
    input  wire [1:0]  swirl_spot,
    input  wire [3:0]  swirl_phase,
    output reg         sprite_blend = 1'b0,
    output reg         sprite_on = 1'b0,
    output reg  [11:0] sprite_rgb = 12'h000
);

    (* rom_style = "distributed" *) reg [1:0] player_rom [0:2047];
    (* rom_style = "distributed" *) reg [1:0] enemy_rom  [0:1023];
    (* rom_style = "distributed" *) reg [2:0] mrs_rom    [0:2047];
    (* rom_style = "distributed" *) reg [1:0] item_rom   [0:2047];
    (* rom_style = "distributed" *) reg [8:0] swirl_rom  [0:255];
    initial begin
        $readmemh(SWIRL_MEM,  swirl_rom);
        $readmemh(PLAYER_MEM, player_rom);
        $readmemh(ENEMY_MEM,  enemy_rom);
        $readmemh(MRS_MEM,    mrs_rom);
        $readmemh(ITEM_MEM,   item_rom);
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
    // Mrs. Munch: body pink, bow and lips red
    localparam [11:0] C_MRS = 12'hF7C, C_BOW = 12'hF22;
    // SUPER SPECIAL: frozen enemies, portal swirl
    localparam [11:0] C_ICE = 12'hBEF, C_ICE_EYE = 12'hFFF, C_ICE_DARK = 12'h48A,
                      C_SWIRL = 12'hB5F, C_SWIRL_BG = 12'h304;
    // bonus item k: colours 1, 2, 3 (tools/preview_sprites.py uses the same)
    function [11:0] item_colour(input [2:0] k, input [1:0] pix);
        case ({k, pix})
            {3'd0, 2'd1}: item_colour = 12'h93E;  {3'd0, 2'd2}: item_colour = 12'h3B3;  // grapes
            {3'd0, 2'd3}: item_colour = 12'hFFF;
            {3'd1, 2'd1}: item_colour = 12'hF4A;  {3'd1, 2'd2}: item_colour = 12'hFFF;  // lollipop
            {3'd1, 2'd3}: item_colour = 12'hDB8;
            {3'd2, 2'd1}: item_colour = 12'hF9C;  {3'd2, 2'd2}: item_colour = 12'hDA5;  // cupcake
            {3'd2, 2'd3}: item_colour = 12'hB22;
            {3'd3, 2'd1}: item_colour = 12'hDA6;  {3'd3, 2'd2}: item_colour = 12'hF6B;  // donut
            {3'd3, 2'd3}: item_colour = 12'hFFF;
            {3'd4, 2'd1}: item_colour = 12'hF33;  {3'd4, 2'd2}: item_colour = 12'h2A2;  // melon
            {3'd4, 2'd3}: item_colour = 12'h000;
            {3'd5, 2'd1}: item_colour = 12'h7FC;  {3'd5, 2'd2}: item_colour = 12'hDA5;  // ice cream
            {3'd5, 2'd3}: item_colour = 12'hF48;
            {3'd6, 2'd1}: item_colour = 12'h4DF;  {3'd6, 2'd2}: item_colour = 12'hFFF;  // diamond
            {3'd6, 2'd3}: item_colour = 12'h26F;
            default:      item_colour = 12'h000;
        endcase
    endfunction

    // is screen pixel (px, py) inside the sprite at maze position (x, y)?
    // returns {hit, row[3:0], col[3:0]}
    wire [9:0] X0 = xl ? 10'd8   : 10'd96;
    wire [9:0] Y0 = xl ? 10'd32  : 10'd16;
    wire [9:0] W  = xl ? 10'd624 : 10'd448;

    function [8:0] box(input [9:0] sx_scr, input [9:0] sy_scr, input [9:0] x, input [8:0] y,
                       input [9:0] x0, input [9:0] y0, input [9:0] w);
        reg [10:0] dx;
        reg [9:0]  my, dy;
        reg        in_maze;
        begin
            in_maze = (sx_scr >= x0) && (sx_scr < x0 + w) && (sy_scr >= y0) && (sy_scr < y0 + 10'd448);
            dx = {1'b0, sx_scr - x0} - {1'b0, x};
            if (dx[10]) dx = dx + {1'b0, w};          // wrap round the tunnel
            my = sy_scr - y0;
            dy = my - {1'b0, y};
            box = {in_maze && (dx < 11'd16) && (dy < 10'd16), dy[3:0], dx[3:0]};
        end
    endfunction

    // ---- stage 1: box tests ----
    reg [8:0] hit_p = 9'd0;
    reg [8:0] hit_e [0:4];
    reg [1:0] dir_1 = 2'd0;
    reg       white_1 = 1'b0;
    reg       anim_1 = 1'b0;
    reg [4:0] scared_1 = 5'd0;
    reg [1:0] kind4_1 = 2'd0;
    reg [8:0] hit_i = 9'd0;
    reg       mrs_1 = 1'b0;
    reg [2:0] ikind_1 = 3'd0;
    reg [8:0] hit_s = 9'd0;
    reg       ice_1 = 1'b0, see_1 = 1'b0;
    reg [3:0] sph_1 = 4'd0;
    integer i;
    always @(posedge clk) begin
        hit_p <= box(px, py, player_x, player_y, X0, Y0, W);
        hit_i <= box(px, py, item_x, item_y, X0, Y0, W) & {item_on, 8'hFF};
        mrs_1   <= mrs;
        ikind_1 <= item_kind;
        for (i = 0; i < 5; i = i + 1)
            hit_e[i] <= box(px, py, enemy_x_all[10*i +: 10], enemy_y_all[9*i +: 9], X0, Y0, W)
                        & {enemy_on[i], 8'hFF};
        dir_1    <= player_dir;
        white_1  <= player_white;
        anim_1   <= anim_frame;
        scared_1 <= enemy_frightened;
        kind4_1  <= e4_kind;
        hit_s    <= box(px, py, swirl_spot[0] ? 10'd416 : 10'd16, swirl_spot[1] ? 9'd304 : 9'd48,
                        X0, Y0, W) & {swirl_on, 8'hFF};
        ice_1    <= ice;
        see_1    <= see_through;
        sph_1    <= swirl_phase;
    end

    // ---- stage 2: ROM lookups, colours, priority ----
    wire [1:0] p_pix0 = player_rom[{dir_1, anim_1, hit_p[7:0]}];
    wire [2:0] m_pix  = mrs_rom[{dir_1, anim_1, hit_p[7:0]}];
    wire [2:0] p_pix  = mrs_1 ? m_pix : {1'b0, p_pix0};
    wire [1:0] i_pix  = item_rom[{ikind_1, hit_i[7:0]}];
    reg  [1:0] e_pix [0:4];
    always @* begin
        for (i = 0; i < 5; i = i + 1)
            e_pix[i] = enemy_rom[{scared_1[i], anim_1 && !ice_1, hit_e[i][7:0]}];
    end
    wire [8:0] sw_e = swirl_rom[hit_s[7:0]];
    wire [4:0] sw_s = {sw_e[3:0], 1'b0} + {sw_e[7:5], 2'b00} - {sph_1[2:0], 2'b00};
    function [11:0] ice_colour(input [1:0] pix);
        case (pix)
            2'd1:    ice_colour = C_ICE;
            2'd2:    ice_colour = C_ICE_EYE;
            default: ice_colour = C_ICE_DARK;
        endcase
    endfunction

    function [11:0] colour(input [1:0] pix, input [11:0] body);
        case (pix)
            2'd1:    colour = body;
            2'd2:    colour = C_WHITE;
            default: colour = C_DARK;
        endcase
    endfunction

    reg        on_n, blend_n;
    reg [11:0] rgb_n;
    always @* begin
        on_n    = 1'b0;
        blend_n = 1'b0;
        rgb_n   = 12'h000;
        if (hit_i[8] && i_pix != 2'd0) begin
            on_n  = 1'b1;
            rgb_n = item_colour(ikind_1, i_pix);
        end
        for (i = 4; i >= 0; i = i - 1)               // lowest number wins
            if (hit_e[i][8] && e_pix[i] != 2'd0) begin
                on_n    = 1'b1;
                blend_n = see_1;
                rgb_n   = ice_1 ? ice_colour(e_pix[i]) :
                          colour(e_pix[i], scared_1[i] ? C_SCARED
                                         : enemy_colour((i == 4) ? kind4_1 : i));
            end
        if (hit_p[8] && p_pix != 3'd0) begin
            on_n  = 1'b1;
            blend_n = 1'b0;
            rgb_n = (p_pix == 3'd4) ? C_BOW :
                    colour(p_pix[1:0], white_1 ? C_WHITE : mrs_1 ? C_MRS : C_PLAYER);
        end
        if (hit_s[8] && sw_e[8]) begin                 // portal swirl on top
            on_n    = 1'b1;
            blend_n = 1'b0;
            rgb_n   = (sw_s < 5'd12) ? C_SWIRL : C_SWIRL_BG;
        end
    end

    always @(posedge clk) begin
        sprite_on    <= on_n;
        sprite_rgb   <= rgb_n;
        sprite_blend <= blend_n;
    end
endmodule
