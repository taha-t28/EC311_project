`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// bin2bcd.v  --  16-bit binary to 5 BCD digits, double dabble (Role 5)
//
// Sequential version: one shift per clk, so it needs only a handful of LUTs
// and has no long carry chain (a 16-bit combinational double dabble is too
// deep for 100 MHz). It converts continuously: bin is sampled, 16 add-3 /
// shift steps run, bcd is updated, and it starts again, every 17 clks.
// That is far faster than a score can change.
//
//   bcd = {ten-thousands, thousands, hundreds, tens, ones}, 4 bits each
// -----------------------------------------------------------------------------
module bin2bcd (
    input  wire        clk,
    input  wire [15:0] bin,
    output reg  [19:0] bcd = 20'd0
);
    reg [35:0] work = 36'd0;     // {bcd digits [35:16], binary still to shift [15:0]}
    reg [4:0]  step = 5'd0;      // 0 = load, 1..16 = shift steps

    // add 3 to every BCD digit that is 5 or more, then the shift doubles it
    reg [19:0] adj;
    integer k;
    always @* begin
        adj = work[35:16];
        for (k = 0; k < 5; k = k + 1)
            if (adj[4*k +: 4] >= 4'd5)
                adj[4*k +: 4] = adj[4*k +: 4] + 4'd3;
    end
    wire [35:0] shifted = {adj[18:0], work[15:0], 1'b0};

    always @(posedge clk) begin
        if (step == 5'd0) begin
            work <= {20'd0, bin};
            step <= 5'd1;
        end else begin
            work <= shifted;
            if (step == 5'd16) begin
                bcd  <= shifted[35:16];
                step <= 5'd0;
            end else
                step <= step + 5'd1;
        end
    end
endmodule
