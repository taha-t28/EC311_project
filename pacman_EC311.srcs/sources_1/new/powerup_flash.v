`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// powerup_flash.v  --  warns that a power-up is running out
//
// left = frames of power-up time left (0 = none running). In the last
// WARN_FRAMES (120 = 2 s) white goes on and off: Munch is drawn white instead
// of his own colour while it is high. The flashes speed up as time runs out:
// a phase (on or off) ends once it has lasted
//     h = MIN_HALF + left/4 + left/32   frames
// (left keeps falling during the phase), so the first phase is about 30
// frames (0.5 s) and the last ones MIN_HALF (4 frames, 0.07 s). Outside the
// warning white is 0.
//
// Counts on frame_tick only while en is high (en = not frozen, so a pause
// stops the flashing where it is). The first phase of a warning is white.
// -----------------------------------------------------------------------------
module powerup_flash #(
    parameter WARN_FRAMES = 120,
    parameter MIN_HALF    = 4
) (
    input  wire        clk,
    input  wire        frame_tick,
    input  wire        en,
    input  wire [10:0] left,
    output reg         white = 1'b0
);
    wire       warn = (left != 11'd0) && (left <= WARN_FRAMES);
    wire [10:0] half = MIN_HALF + (left >> 2) + (left >> 5);
    reg  [10:0] cnt = 11'd0;          // frames in the current phase

    always @(posedge clk) begin
        if (!warn) begin
            white <= 1'b0;
            cnt   <= 11'd0;
        end else if (frame_tick && en) begin
            if (cnt == 11'd0) begin
                white <= 1'b1;        // warning just started (also for a
                                      // power-up shorter than WARN_FRAMES)
                cnt   <= 11'd1;
            end else if (cnt >= half) begin
                white <= ~white;
                cnt   <= 11'd1;
            end else
                cnt <= cnt + 11'd1;
        end
    end
endmodule
