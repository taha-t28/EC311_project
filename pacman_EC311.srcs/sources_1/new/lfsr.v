`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// lfsr.v  --  16-bit pseudo-random number generator (Role 4)
//
// Fibonacci LFSR with taps 16, 14, 13, 11 (x^16 + x^14 + x^13 + x^11 + 1):
// it walks through all 65535 non-zero values before repeating. Shift it every
// clk (en = 1) and the value read at a frame_tick is effectively random,
// because the number of clks between game events depends on the player.
// The seed must not be 0 (an all-zero LFSR stays at 0).
// -----------------------------------------------------------------------------
module lfsr #(
    parameter [15:0] SEED = 16'hACE1
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        en,
    output reg  [15:0] q = SEED
);
    wire feedback = q[15] ^ q[13] ^ q[12] ^ q[10];

    always @(posedge clk)
        if (rst)     q <= SEED;
        else if (en) q <= {q[14:0], feedback};
endmodule
