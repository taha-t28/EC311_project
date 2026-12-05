`timescale 1ns / 1ps
// tb_lfsr: the LFSR must never reach 0 and must come back to its seed after
// exactly 65535 steps (a maximal-length sequence).
module tb_lfsr;
    reg clk = 1'b0, rst = 1'b1, en = 1'b0;
    always #5 clk = ~clk;
    wire [15:0] q;
    lfsr #(.SEED(16'h1234)) dut (.clk(clk), .rst(rst), .en(en), .q(q));

    integer errors = 0, n, ones = 0;
    initial begin
        repeat (2) @(posedge clk);
        @(negedge clk); rst = 1'b0; en = 1'b1;
        for (n = 1; n <= 65535; n = n + 1) begin
            @(posedge clk); #1;
            ones = ones + q[0];
            if (q == 16'd0) begin $display("ERROR: reached 0"); errors = errors + 1; end
            if (q == 16'h1234 && n != 65535) begin
                $display("ERROR: period %0d, expected 65535", n); errors = errors + 1; n = 65536;
            end
        end
        if (q != 16'h1234) begin $display("ERROR: not back at the seed after 65535 steps"); errors = errors + 1; end
        $display("bit 0 was 1 in %0d of 65535 steps", ones);   // 32768 for a maximal LFSR
        if (ones != 32768) errors = errors + 1;
        if (errors == 0) $display("tb_lfsr: PASS");
        else             $display("tb_lfsr: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
