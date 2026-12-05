`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// debounce.v  --  clean button levels (Role 3)
//
// Each of the N buttons is synchronised to clk with two flip-flops, then
// btn_out only changes after the synchronised input has held its new level
// for 2^CNT_BITS clks in a row. Default CNT_BITS = 20 is ~10.5 ms at 100 MHz,
// longer than a Nexys A7 push button bounces. Use a small CNT_BITS (e.g. 3)
// in simulation.
// -----------------------------------------------------------------------------
module debounce #(
    parameter N        = 5,
    parameter CNT_BITS = 20
) (
    input  wire         clk,
    input  wire [N-1:0] btn_in,     // raw pins
    output wire [N-1:0] btn_out     // clean, synchronous levels
);
    reg [N-1:0] sync1 = {N{1'b0}}, sync2 = {N{1'b0}};
    always @(posedge clk) begin
        sync1 <= btn_in;
        sync2 <= sync1;
    end

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : g_btn
            reg                state = 1'b0;
            reg [CNT_BITS-1:0] cnt   = {CNT_BITS{1'b0}};
            always @(posedge clk) begin
                if (sync2[i] == state)
                    cnt <= {CNT_BITS{1'b0}};          // no change pending
                else if (&cnt) begin
                    state <= sync2[i];                // held long enough
                    cnt   <= {CNT_BITS{1'b0}};
                end else
                    cnt <= cnt + 1'b1;
            end
            assign btn_out[i] = state;
        end
    endgenerate
endmodule
