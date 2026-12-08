`timescale 1ns / 1ps
// tb_seven_seg: checks every digit (and decimal point) of seven_seg for a few
// score / level / lives values. Fast scan: 4 clks per digit.
// TIMED (timed = 1): the score digits show "  M.SS" from clock_mss (decimal
// point on the minutes digit as the colon), whatever the score is.
module tb_seven_seg;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [15:0] score = 16'd0;
    reg  [3:0]  level = 4'd1;
    reg  [2:0]  lives = 3'd3;
    reg         timed = 1'b0;
    reg  [11:0] mss = 12'h000;
    wire [6:0]  seg;
    wire [7:0]  an;
    wire        dp;
    seven_seg #(.SCAN_BITS(5)) dut (
        .clk(clk), .score(score), .level(level), .lives(lives),
        .timed(timed), .clock_mss(mss),
        .seg(seg), .dp(dp), .an(an)
    );

    // active-low segment patterns {g..a}
    localparam [6:0] BL = 7'b1111111, DASH = 7'b0111111;
    function [6:0] num(input integer d);
        case (d)
            0: num = 7'b1000000; 1: num = 7'b1111001; 2: num = 7'b0100100;
            3: num = 7'b0110000; 4: num = 7'b0011001; 5: num = 7'b0010010;
            6: num = 7'b0000010; 7: num = 7'b1111000; 8: num = 7'b0000000;
            default: num = 7'b0010000;
        endcase
    endfunction

    integer errors = 0, d, k, on;
    reg [6:0] seen [0:7];
    reg [7:0] seen_dp;

    task capture;
        begin
            repeat (60) @(posedge clk);          // let bin2bcd and the scan settle
            for (k = 0; k < 32; k = k + 1) begin
                @(negedge clk);
                on = 0;
                for (d = 0; d < 8; d = d + 1) begin
                    if (an == ~(8'b1 << d)) begin seen[d] = seg; seen_dp[d] = dp; end
                    on = on + !an[d];
                end
                if (on != 1) begin $display("ERROR: %0d digits on, an=%b", on, an); errors = errors + 1; end
            end
        end
    endtask

    task expect_all(input [6:0] e7, e6, e5, e4, e3, e2, e1, e0);
        reg [6:0] e [0:7];
        begin
            e[7] = e7; e[6] = e6; e[5] = e5; e[4] = e4;
            e[3] = e3; e[2] = e2; e[1] = e1; e[0] = e0;
            capture;
            for (d = 0; d < 8; d = d + 1) begin
                if (seen[d] !== e[d]) begin
                    $display("ERROR score=%0d level=%0d lives=%0d digit %0d: seg=%b expected %b",
                             score, level, lives, d, seen[d], e[d]);
                    errors = errors + 1;
                end
                if (seen_dp[d] !== ((d >= 6 || (timed && d == 2)) ? 1'b0 : 1'b1)) begin
                    $display("ERROR: decimal point wrong on digit %0d", d); errors = errors + 1;
                end
            end
        end
    endtask

    initial begin
        score = 120;   level = 1;  lives = 3;
        expect_all(num(3), num(1), DASH, BL, BL, num(1), num(2), num(0));
        score = 0;     level = 2;  lives = 0;
        expect_all(num(0), num(2), DASH, BL, BL, BL, BL, num(0));
        score = 65535; level = 12; lives = 2;        // level shows 9
        expect_all(num(2), num(9), DASH, num(6), num(5), num(5), num(3), num(5));
        score = 10070; level = 9;  lives = 1;
        expect_all(num(1), num(9), DASH, num(1), num(0), num(0), num(7), num(0));
        score = 500;   level = 3;  lives = 5;      // Easy: 5 lives
        expect_all(num(5), num(3), DASH, BL, BL, num(5), num(0), num(0));
        // TIMED: the clock instead of the score
        timed = 1'b1;
        score = 4321;  level = 1;  lives = 3;  mss = 12'h400;   // 4:00
        expect_all(num(3), num(1), DASH, BL, BL, num(4), num(0), num(0));
        score = 0;     level = 8;  lives = 1;  mss = 12'h029;   // 0:29
        expect_all(num(1), num(8), DASH, BL, BL, num(0), num(2), num(9));
        mss = 12'h305;                                           // 3:05
        expect_all(num(1), num(8), DASH, BL, BL, num(3), num(0), num(5));
        timed = 1'b0; score = 120; mss = 12'h305;                // back to the score
        expect_all(num(1), num(8), DASH, BL, BL, num(1), num(2), num(0));
        if (errors == 0) $display("tb_seven_seg: PASS");
        else             $display("tb_seven_seg: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
