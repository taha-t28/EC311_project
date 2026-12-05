`timescale 1ns / 1ps
// tb_debounce: a bouncing press must not change the output; a steady press
// must, after 2^CNT_BITS clks (CNT_BITS = 3 here, so 8 clks).
module tb_debounce;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg  [1:0] btn = 2'b00;
    wire [1:0] out;
    debounce #(.N(2), .CNT_BITS(3)) dut (.clk(clk), .btn_in(btn), .btn_out(out));

    integer errors = 0, k, changes = 0;
    reg [1:0] last = 2'b00;
    always @(posedge clk) begin
        if (out[0] != last[0]) changes = changes + 1;
        last <= out;
    end

    initial begin
        repeat (20) @(posedge clk);
        // bounce: toggle every 3 clks for 60 clks (never stable for 8)
        for (k = 0; k < 20; k = k + 1) begin
            btn[0] = ~btn[0];
            repeat (3) @(posedge clk);
        end
        btn[0] = 1'b0;
        repeat (20) @(posedge clk);
        if (changes != 0) begin
            $display("ERROR: output changed %0d times while bouncing", changes); errors = errors + 1;
        end
        // steady press
        btn[0] = 1'b1;
        repeat (6) @(posedge clk);
        if (out[0] !== 1'b0) begin $display("ERROR: output changed too early"); errors = errors + 1; end
        repeat (10) @(posedge clk);
        if (out[0] !== 1'b1) begin $display("ERROR: steady press not seen"); errors = errors + 1; end
        if (out[1] !== 1'b0) begin $display("ERROR: other button changed"); errors = errors + 1; end
        // steady release
        btn[0] = 1'b0;
        repeat (16) @(posedge clk);
        if (out[0] !== 1'b0) begin $display("ERROR: release not seen"); errors = errors + 1; end

        if (errors == 0) $display("tb_debounce: PASS");
        else             $display("tb_debounce: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
