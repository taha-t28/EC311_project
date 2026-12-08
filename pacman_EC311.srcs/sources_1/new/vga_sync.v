`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// vga_sync.v  --  640x480 @ 60 Hz VGA timing (Role 1)
//
// clk is the 100 MHz board clock. pix_en is a 1-cycle-wide enable every 4th
// clk (25 MHz pixel rate); every counter in the design should advance only
// when pix_en is high, so the whole system stays on one clock domain.
//
//            visible  front  sync  back   total
//   H (px)     640     16     96    48     800
//   V (lines)  480     10      2    33     525
//
// hsync / vsync are active low. px / py keep counting through the blanking
// interval (px 0..799, py 0..524); video_on is high only for px<640, py<480.
// frame_tick is a single clk-cycle pulse once per frame, when the beam enters
// vertical blanking (px==0, py==480): the safe moment for game logic to update.
// px_e / py_e ("early") are px / py one clk ahead: they always hold the value
// px / py will have in the next clk (wheel.v reads its ROM a clk early with
// them, for timing at 100 MHz).
// -----------------------------------------------------------------------------
module vga_sync (
    input  wire       clk,
    input  wire       rst,
    output wire       pix_en,
    output wire       hsync,
    output wire       vsync,
    output wire       video_on,
    output wire [9:0] px,
    output wire [9:0] py,
    output wire [9:0] px_e,
    output wire [9:0] py_e,
    output wire       frame_tick
);
    localparam H_VIS  = 640, H_FP = 16, H_SYNC = 96, H_BP = 48;
    localparam V_VIS  = 480, V_FP = 10, V_SYNC = 2,  V_BP = 33;
    localparam H_TOT  = H_VIS + H_FP + H_SYNC + H_BP;   // 800
    localparam V_TOT  = V_VIS + V_FP + V_SYNC + V_BP;   // 525

    // 100 MHz / 4 = 25 MHz pixel enable
    reg [1:0] div = 2'd0;
    always @(posedge clk)
        if (rst) div <= 2'd0;
        else     div <= div + 2'd1;
    assign pix_en = (div == 2'd3);

    reg [9:0] hc = 10'd0, vc = 10'd0;
    always @(posedge clk) begin
        if (rst) begin
            hc <= 10'd0;
            vc <= 10'd0;
        end else if (pix_en) begin
            if (hc == H_TOT - 1) begin
                hc <= 10'd0;
                vc <= (vc == V_TOT - 1) ? 10'd0 : vc + 10'd1;
            end else begin
                hc <= hc + 10'd1;
            end
        end
    end

    // the same counters, stepped one clk earlier (when div == 2)
    reg [9:0] hc_e = 10'd0, vc_e = 10'd0;
    always @(posedge clk) begin
        if (rst) begin
            hc_e <= 10'd0;
            vc_e <= 10'd0;
        end else if (div == 2'd2) begin
            if (hc_e == H_TOT - 1) begin
                hc_e <= 10'd0;
                vc_e <= (vc_e == V_TOT - 1) ? 10'd0 : vc_e + 10'd1;
            end else begin
                hc_e <= hc_e + 10'd1;
            end
        end
    end
    assign px_e = hc_e;
    assign py_e = vc_e;

    assign px         = hc;
    assign py         = vc;
    assign video_on   = (hc < H_VIS) && (vc < V_VIS);
    assign hsync      = ~((hc >= H_VIS + H_FP) && (hc < H_VIS + H_FP + H_SYNC));
    assign vsync      = ~((vc >= V_VIS + V_FP) && (vc < V_VIS + V_FP + V_SYNC));
    assign frame_tick = pix_en && (hc == 10'd0) && (vc == V_VIS);
endmodule
