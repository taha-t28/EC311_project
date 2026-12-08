`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// seven_seg.v  --  lives, level and score on the 8-digit display (Role 5)
//
//   digit:  7    6    5    4  3  2  1  0
//   shows:  n.   v.   -    s  s  s  s  s       e.g.  "3.1.-  120"
//
//   n      lives left (0..5), decimal point on
//   v      level (1..9; higher levels show 9), decimal point on
//   -      a dash between the level and the score
//   sssss  score, 0..65535, leading zeros blanked
//   TIMED (timed = 1): the score digits show the clock instead, "  M.SS"
//   (digit 2 = minutes with its decimal point as the colon, 1..0 = seconds),
//   e.g. "3.1.-  3.45"
//
// Multiplexed: one digit lit at a time for 2^(SCAN_BITS-3) clks
// (SCAN_BITS = 20: 1.3 ms per digit, ~95 Hz refresh, no flicker).
// All Nexys A7 segment, decimal point and anode pins are active low.
//   seg[0] = CA (top) ... seg[6] = CG (middle)
// -----------------------------------------------------------------------------
module seven_seg #(
    parameter SCAN_BITS = 20
) (
    input  wire        clk,
    input  wire [15:0] score,
    input  wire [3:0]  level,
    input  wire [2:0]  lives,
    input  wire        timed,
    input  wire [11:0] clock_mss,      // TIMED clock {M, S tens, S ones} BCD
    output reg  [6:0]  seg = 7'h7F,   // {CG, CF, CE, CD, CC, CB, CA}
    output reg         dp  = 1'b1,
    output reg  [7:0]  an  = 8'hFF
);
    wire [19:0] bcd;
    bin2bcd u_bcd (.clk(clk), .bin(score), .bcd(bcd));

    wire [3:0] d4 = bcd[19:16], d3 = bcd[15:12], d2 = bcd[11:8],
               d1 = bcd[7:4],   d0 = bcd[3:0];
    wire [3:0] level_digit = (level > 4'd9) ? 4'd9 : level;

    // symbol codes: 0-9 digits, 10 = dash, 15 = blank
    localparam [3:0] SYM_DASH = 4'd10, SYM_BLANK = 4'd15;

    reg [SCAN_BITS-1:0] scan = 0;
    always @(posedge clk) scan <= scan + 1'b1;
    wire [2:0] digit = scan[SCAN_BITS-1 -: 3];

    reg [3:0] sym;
    reg       dot;
    always @* begin
        dot = 1'b0;
        case (digit)
            3'd7: begin sym = {1'b0, lives}; dot = 1'b1; end
            3'd6: begin sym = level_digit;    dot = 1'b1; end
            3'd5: sym = SYM_DASH;
            3'd4: sym = timed ? SYM_BLANK : (d4 != 0)             ? d4 : SYM_BLANK;
            3'd3: sym = timed ? SYM_BLANK : (d4 != 0 || d3 != 0)  ? d3 : SYM_BLANK;
            3'd2: if (timed) begin sym = clock_mss[11:8]; dot = 1'b1; end
                  else sym = (d4 != 0 || d3 != 0 || d2 != 0)      ? d2 : SYM_BLANK;
            3'd1: sym = timed ? clock_mss[7:4] :
                        (d4 != 0 || d3 != 0 || d2 != 0 || d1 != 0) ? d1 : SYM_BLANK;
            default: sym = timed ? clock_mss[3:0] : d0;
        endcase
    end

    // segment patterns, active high here: {g, f, e, d, c, b, a}
    reg [6:0] pat;
    always @* begin
        case (sym)
            4'd0: pat = 7'b0111111;
            4'd1: pat = 7'b0000110;
            4'd2: pat = 7'b1011011;
            4'd3: pat = 7'b1001111;
            4'd4: pat = 7'b1100110;
            4'd5: pat = 7'b1101101;
            4'd6: pat = 7'b1111101;
            4'd7: pat = 7'b0000111;
            4'd8: pat = 7'b1111111;
            4'd9: pat = 7'b1101111;
            SYM_DASH: pat = 7'b1000000;
            default:  pat = 7'b0000000;
        endcase
    end

    always @(posedge clk) begin
        seg <= ~pat;
        dp  <= ~dot;
        an  <= ~(8'b1 << digit);
    end
endmodule
