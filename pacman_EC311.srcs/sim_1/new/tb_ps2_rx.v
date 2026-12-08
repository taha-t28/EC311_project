`timescale 1ns / 1ps
// tb_ps2_rx: sends PS/2 frames like a keyboard does and checks ps2_rx.
//   every byte value 00..FF arrives intact and once; a bad parity, a bad stop
//   bit and a frame cut off half-way are thrown away, and the receiver still
//   reads the next good frame; short glitches on the clock line are ignored.
module tb_ps2_rx;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg ps2_clk = 1'b1, ps2_data = 1'b1;
    wire [7:0] data;
    wire       valid;
    ps2_rx #(.FILTER(8), .TIMEOUT(2000)) dut (
        .clk(clk), .rst(rst), .ps2_clk(ps2_clk), .ps2_data(ps2_data),
        .data(data), .valid(valid)
    );

    integer errors = 0, got = 0;
    reg [7:0] last = 8'd0;
    always @(posedge clk) if (valid) begin got = got + 1; last = data; end

    localparam HALF = 2000;     // ns: 250 kHz in the test (real keyboards ~15 kHz)

    // one bit: data set while the clock is high, then a falling edge
    task bit_out(input b);
        begin
            ps2_data = b;
            #(HALF) ps2_clk = 1'b0;
            #(HALF) ps2_clk = 1'b1;
        end
    endtask

    // a full frame; flip_parity / bad_stop make a broken one; nb < 11 cuts it short
    task frame(input [7:0] b, input flip_parity, input bad_stop, input integer nb);
        reg [10:0] f;
        integer i;
        begin
            f = {~bad_stop, ~(^b) ^ flip_parity, b, 1'b0};
            for (i = 0; i < nb; i = i + 1) bit_out(f[i]);
            ps2_data = 1'b1;
            #(HALF * 4);
        end
    endtask

    task expect_byte(input [7:0] b, input integer n_before);
        begin
            if (got != n_before + 1 || last !== b) begin
                $display("ERROR: sent %h, received %0d bytes, last %h", b, got - n_before, last);
                errors = errors + 1;
            end
        end
    endtask

    task expect_none(input integer n_before, input [8*20-1:0] what);
        begin
            if (got != n_before) begin
                $display("ERROR: %0s frame was accepted", what);
                errors = errors + 1;
            end
        end
    endtask

    integer v, n;
    initial begin
        #100 rst = 1'b0;
        #1000;

        for (v = 0; v < 256; v = v + 1) begin
            n = got;
            frame(v[7:0], 1'b0, 1'b0, 11);
            expect_byte(v[7:0], n);
        end

        n = got; frame(8'h1D, 1'b1, 1'b0, 11); expect_none(n, "bad parity");
        n = got; frame(8'h1D, 1'b0, 1'b1, 11); expect_none(n, "bad stop");
        n = got; frame(8'h1D, 1'b0, 1'b0, 5);
        #(30000);                                  // longer than TIMEOUT
        expect_none(n, "cut-off");
        n = got; frame(8'hE0, 1'b0, 1'b0, 11); expect_byte(8'hE0, n);

        // glitches (3 clks low) on the clock line between and inside frames
        n = got;
        ps2_clk = 1'b0; #30 ps2_clk = 1'b1; #(HALF);
        bit_out(1'b0);                             // start
        ps2_clk = 1'b0; #30 ps2_clk = 1'b1;        // glitch mid-frame
        begin : rest
            reg [10:0] f;
            integer i;
            f = {1'b1, ~(^8'h76), 8'h76, 1'b0};
            for (i = 1; i < 11; i = i + 1) bit_out(f[i]);
        end
        ps2_data = 1'b1;
        #(HALF * 4);
        expect_byte(8'h76, n);

        if (errors == 0) $display("tb_ps2_rx: PASS (%0d bytes received)", got);
        else             $display("tb_ps2_rx: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
