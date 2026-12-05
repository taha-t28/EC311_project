`timescale 1ns / 1ps
// tb_bin2bcd: every value 0..65535 must convert to the right 5 BCD digits.
module tb_bin2bcd;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg  [15:0] bin = 16'd0;
    wire [19:0] bcd;
    bin2bcd dut (.clk(clk), .bin(bin), .bcd(bcd));

    integer errors = 0, v;
    reg [19:0] want;
    initial begin
        for (v = 0; v < 65536; v = v + 1) begin
            bin = v;
            repeat (36) @(posedge clk);       // two full conversions
            want = ((v / 10000) % 10) << 16 | ((v / 1000) % 10) << 12 |
                   ((v / 100) % 10) << 8 | ((v / 10) % 10) << 4 | (v % 10);
            if (bcd !== want) begin
                if (errors < 10) $display("ERROR: %0d -> %h, expected %h", v, bcd, want);
                errors = errors + 1;
            end
        end
        if (errors == 0) $display("tb_bin2bcd: PASS (all 65536 values)");
        else             $display("tb_bin2bcd: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
