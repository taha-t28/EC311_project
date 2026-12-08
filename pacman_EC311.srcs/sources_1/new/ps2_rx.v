`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// ps2_rx.v  --  receives bytes from the keyboard (USB keyboard via the board)
//
// The Nexys A7's USB HID host chip (port "USB HOST") turns a plugged-in USB
// keyboard into a PS/2 keyboard on PS2_CLK / PS2_DATA. The keyboard drives
// both lines (open collector, pulled up). A frame is 11 bits, each read on a
// falling edge of ps2_clk:
//     start (0), 8 data bits LSB first, odd parity, stop (1)
// ps2_clk runs at 10..16.7 kHz, far slower than clk.
//
// Both lines are synchronised, and ps2_clk is filtered: it only changes after
// FILTER clks at the new level, which removes glitches on the edges.
// A frame that stops half-way (no edge for TIMEOUT clks) is thrown away, so
// the receiver always lines up with the next start bit. A frame with a bad
// start, parity or stop bit is thrown away too.
//
// valid pulses for one clk with the received byte in data.
// -----------------------------------------------------------------------------
module ps2_rx #(
    parameter FILTER  = 8,         // clks a ps2_clk level must hold
    parameter TIMEOUT = 20000      // clks (200 us) without an edge: restart
) (
    input  wire       clk,
    input  wire       rst,
    input  wire       ps2_clk,
    input  wire       ps2_data,
    output reg  [7:0] data = 8'd0,
    output reg        valid = 1'b0
);
    // ---- synchronise ----
    reg [1:0] c_sync = 2'b11, d_sync = 2'b11;
    always @(posedge clk) begin
        c_sync <= {c_sync[0], ps2_clk};
        d_sync <= {d_sync[0], ps2_data};
    end

    // ---- filter the clock line ----
    reg        c_filt = 1'b1;
    reg [$clog2(FILTER+1)-1:0] c_cnt = 0;
    reg        fall = 1'b0;
    always @(posedge clk) begin
        fall <= 1'b0;
        if (c_sync[1] == c_filt)
            c_cnt <= 0;
        else if (c_cnt == FILTER - 1) begin
            c_cnt  <= 0;
            c_filt <= c_sync[1];
            if (!c_sync[1]) fall <= 1'b1;      // 1 -> 0: read a bit
        end else
            c_cnt <= c_cnt + 1'b1;
    end

    // ---- shift in 11 bits ----
    reg [10:0] sh = 11'd0;
    reg [3:0]  nbits = 4'd0;
    reg [$clog2(TIMEOUT+1)-1:0] idle = 0;
    wire [10:0] frame = {d_sync[1], sh[10:1]};   // after this bit is shifted in

    always @(posedge clk) begin
        valid <= 1'b0;
        if (rst) begin
            nbits <= 4'd0;
            idle  <= 0;
        end else if (fall) begin
            idle <= 0;
            sh   <= frame;
            if (nbits == 4'd10) begin
                nbits <= 4'd0;
                // frame[0] start, [8:1] data, [9] parity, [10] stop
                if (!frame[0] && frame[10] && (^frame[9:1])) begin
                    data  <= frame[8:1];
                    valid <= 1'b1;
                end
            end else
                nbits <= nbits + 4'd1;
        end else if (nbits != 4'd0) begin
            if (idle == TIMEOUT - 1) begin
                nbits <= 4'd0;
                idle  <= 0;
            end else
                idle <= idle + 1'b1;
        end
    end
endmodule
