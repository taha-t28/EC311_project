`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// kbd_keys.v  --  turns keyboard scan codes into held-key levels
//
// Input: bytes from ps2_rx (scan code set 2, which the board's USB host chip
// sends). A key press sends its code (make); a release sends F0 then the code
// (break). Extended keys (the arrows) put E0 first: E0 75 press, E0 F0 75
// release.
//
// Outputs are high while the key is held (both keys of a pair count):
//     up     W (1D)  or  Up arrow    (E0 75)
//     left   A (1C)  or  Left arrow  (E0 6B)
//     down   S (1B)  or  Down arrow  (E0 72)
//     right  D (23)  or  Right arrow (E0 74)
//     space  Space (29)
//     esc    Esc (76)
// Any other code is ignored (including the "fake shift" E0 12 / E0 59 some
// keyboards send around the arrows). rst releases every key.
// -----------------------------------------------------------------------------
module kbd_keys (
    input  wire       clk,
    input  wire       rst,
    input  wire [7:0] data,
    input  wire       valid,
    output wire       key_up,
    output wire       key_down,
    output wire       key_left,
    output wire       key_right,
    output wire       key_space,
    output wire       key_esc
);
    // held[]: 0 W, 1 A, 2 S, 3 D, 4 Up, 5 Left, 6 Down, 7 Right, 8 Space, 9 Esc
    reg [9:0] held = 10'd0;
    reg       brk = 1'b0, ext = 1'b0;

    reg [3:0] idx;            // which key this code is (15 = none)
    always @* begin
        idx = 4'd15;
        if (ext) begin
            case (data)
                8'h75: idx = 4'd4;
                8'h6B: idx = 4'd5;
                8'h72: idx = 4'd6;
                8'h74: idx = 4'd7;
                default: idx = 4'd15;
            endcase
        end else begin
            case (data)
                8'h1D: idx = 4'd0;
                8'h1C: idx = 4'd1;
                8'h1B: idx = 4'd2;
                8'h23: idx = 4'd3;
                8'h29: idx = 4'd8;
                8'h76: idx = 4'd9;
                default: idx = 4'd15;
            endcase
        end
    end

    always @(posedge clk) begin
        if (rst) begin
            held <= 10'd0;
            brk  <= 1'b0;
            ext  <= 1'b0;
        end else if (valid) begin
            if (data == 8'hF0)
                brk <= 1'b1;
            else if (data == 8'hE0)
                ext <= 1'b1;
            else begin
                if (idx != 4'd15) held[idx] <= !brk;
                brk <= 1'b0;
                ext <= 1'b0;
            end
        end
    end

    assign key_up    = held[0] | held[4];
    assign key_left  = held[1] | held[5];
    assign key_down  = held[2] | held[6];
    assign key_right = held[3] | held[7];
    assign key_space = held[8];
    assign key_esc   = held[9];
endmodule
