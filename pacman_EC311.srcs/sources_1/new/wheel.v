`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// wheel.v  --  SUPER SPECIAL's pre-level wheel: drawing and spin (step 8)
//
// A round wheel of 5 equal slices, centred at screen (CX, CY), radius 136,
// with a 2 px white rim, a white hub, black slice borders and a white pointer
// above it pointing down. Slice k (0 NORMAL, 1 MAX MUNCH, 2 MAGNETIC ICE,
// 3 PORTAL, 4 COMBO) has colour slice_colour(k); going clockwise from the
// slice under the pointer the numbers go up.
//
// Drawing: wheel_angle.mem (tools/gen_wheel.py) holds one quarter of the
// wheel, {region, border threshold, angle}, mirrored for the other three.
// The angle of a pixel (clockwise from straight up, 1/1024 of a turn) plus
// the pointer offset minus the rotation gives its slice:
//   slice = (((angle + 102 - rot[15:6]) mod 1024) * 5) >> 10
// pix_on / pix_rgb come 2 clks after px / py (stage 1: ROM read, stage 2:
// slice and colour), the same latency as sprite_engine. For timing at 100 MHz
// the ROM is addressed one clk early, from px_e / py_e (vga_sync: the px / py
// of the next clk), and its output is registered once more, so the slow ROM
// output never feeds the colour logic directly.
//
// Spin: a spin pulse picks the result at random (uniform, from the LFSR) and
// a stop point 20..82 % of the way into that slice, 3 whole turns further
// on. Every frame the wheel then turns by v = sqrt(32 x remaining) (in
// 1/65536 of a turn), which is a constant slow-down: it starts at about 2.6
// turns a second and stops on the stop point after about 2.8..3.2 s
// (SPIN_SHIFT = 5: v = sqrt(2^SPIN_SHIFT x remaining); tests raise it, odd
// values only, to stop in fewer frames). busy is
// high while it turns; done pulses for one clk when it stops. slice is the
// slice under the pointer at any time (the result once stopped). The wheel
// stays where it stopped until the next spin.
// -----------------------------------------------------------------------------
module wheel #(
    parameter ANGLE_MEM = "wheel_angle.mem",
    parameter [9:0] CX = 10'd200,
    parameter [9:0] CY = 10'd248,
    parameter       SPIN_SHIFT = 5        // slow-down (odd); 5 = about 3 s
) (
    input  wire        clk,
    input  wire        frame_tick,
    input  wire        spin,            // one-clk pulse: start spinning
    input  wire [9:0]  px,
    input  wire [9:0]  py,
    input  wire [9:0]  px_e,            // px / py one clk ahead (vga_sync)
    input  wire [9:0]  py_e,
    output reg         busy = 1'b0,
    output reg         done = 1'b0,
    output wire [2:0]  slice,
    output reg         pix_on = 1'b0,
    output reg  [11:0] pix_rgb = 12'h000
);
    localparam [8:0]  RIM_OUT = 9'd138;               // R + 2
    localparam [9:0]  PTR_OFF = 10'd102;              // pointer at a slice centre (36 deg)
    localparam [9:0]  PTR_TOP = CY - 10'd158;         // pointer rows PTR_TOP .. PTR_TOP+27
    localparam [11:0] C_WHITE = 12'hEEE;

    function [11:0] slice_colour(input [2:0] k);
        case (k)
            3'd0: slice_colour = 12'hFE4;     // NORMAL        yellow
            3'd1: slice_colour = 12'hF80;     // MAX MUNCH     orange
            3'd2: slice_colour = 12'h8EF;     // MAGNETIC ICE  light blue
            3'd3: slice_colour = 12'hB5F;     // PORTAL        purple
            default: slice_colour = 12'h3D3;  // COMBO         green
        endcase
    endfunction

    (* rom_style = "block" *) reg [18:0] rom [0:20015];
    initial $readmemh(ANGLE_MEM, rom);

    // ---------------- spin ----------------
    wire [15:0] rnd;
    lfsr #(.SEED(16'h5AC3)) u_lfsr (.clk(clk), .rst(1'b0), .en(1'b1), .q(rnd));

    reg [15:0] rot = 16'd0;                 // rotation, 1/65536 of a turn
    reg [18:0] remain = 19'd0;              // still to turn
    reg [2:0]  target = 3'd0;

    // slice under the pointer
    wire [9:0]  ptr_a  = PTR_OFF - rot[15:6];
    wire [12:0] ptr_a5 = {ptr_a, 2'b00} + {3'd0, ptr_a};
    assign slice = ptr_a5[12:10];

    // start of slice t, in 1/65536 of a turn, as seen from the pointer
    function [15:0] slice_start(input [2:0] t);
        case (t)
            3'd0: slice_start = 16'd0;
            3'd1: slice_start = 16'd13107;
            3'd2: slice_start = 16'd26214;
            3'd3: slice_start = 16'd39322;
            default: slice_start = 16'd52429;
        endcase
    endfunction
    wire [18:0] rnd5   = {1'b0, rnd, 2'b00} + {3'd0, rnd};      // rnd * 5
    wire [15:0] stop_u = slice_start(target) + 16'd2621 + {3'd0, rnd[12:0]};
    // the rotation that puts the pointer at stop_u: (6528 - rot) mod 65536 = stop_u
    wire [15:0] rot_end = {PTR_OFF, 6'd0} - stop_u;

    // square root, one bit per clk: res = floor(sqrt(2^SPIN_SHIFT * remain))
    localparam OPW = 19 + SPIN_SHIFT;               // even when SPIN_SHIFT is odd
    localparam [1:0] P_IDLE = 2'd0, P_TARGET = 2'd1, P_WAIT = 2'd2, P_SQRT = 2'd3;
    reg [1:0]  phase = P_IDLE;
    reg [OPW-1:0] op = 0, res = 0, one = 0;
    reg [4:0]  it = 5'd0;
    wire [OPW-1:0] trial = res + one;
    wire [18:0] v = (res > {{(OPW-19){1'b0}}, remain}) ? remain : res[18:0];

    always @(posedge clk) begin
        done <= 1'b0;
        case (phase)
            P_IDLE:
                if (spin && !busy) begin
                    target <= rnd5[18:16];
                    phase  <= P_TARGET;
                end
            P_TARGET: begin              // the stop point: 3 turns past rot_end
                remain <= {3'b000, rot_end - rot} + 19'd196608;
                busy   <= 1'b1;
                phase  <= P_WAIT;
            end
            P_WAIT:
                if (frame_tick) begin
                    op    <= {remain, {SPIN_SHIFT{1'b0}}};
                    res   <= 0;
                    one   <= {1'b1, {(OPW-2){1'b0}}};
                    it    <= 5'd0;
                    phase <= P_SQRT;
                end
            default: begin               // P_SQRT
                if (it != OPW / 2) begin
                    if (op >= trial) begin
                        op  <= op - trial;
                        res <= (res >> 1) + one;
                    end else
                        res <= res >> 1;
                    one <= one >> 2;
                    it  <= it + 5'd1;
                end else begin           // turn by v this frame
                    rot    <= rot + v[15:0];
                    remain <= remain - v;
                    if (remain == v) begin
                        busy  <= 1'b0;
                        done  <= 1'b1;
                        phase <= P_IDLE;
                    end else
                        phase <= P_WAIT;
                end
            end
        endcase
    end

    // ---------------- drawing ----------------
    // stage 0: distance from the centre, ROM address
    wire [10:0] dx = {1'b0, px} - {1'b0, CX};
    wire [10:0] dy = {1'b0, py} - {1'b0, CY};
    wire [9:0]  ax = dx[10] ? -dx[9:0] : dx[9:0];
    wire [9:0]  ay = dy[10] ? -dy[9:0] : dy[9:0];
    wire        in_box = (ax <= {1'b0, RIM_OUT}) && (ay <= {1'b0, RIM_OUT});
    // the ROM address, from the early px_e / py_e
    wire [10:0] dx_e = {1'b0, px_e} - {1'b0, CX};
    wire [10:0] dy_e = {1'b0, py_e} - {1'b0, CY};
    wire [9:0]  ax_e = dx_e[10] ? -dx_e[9:0] : dx_e[9:0];
    wire [9:0]  ay_e = dy_e[10] ? -dy_e[9:0] : dy_e[9:0];
    wire        in_box_e = (ax_e <= {1'b0, RIM_OUT}) && (ay_e <= {1'b0, RIM_OUT});
    wire [14:0] addr = {ay_e[7:0], 7'd0} + {3'd0, ay_e[7:0], 4'd0} + {7'd0, ax_e[7:0]};   // ay*144 + ax
    wire        below = !dy[10] && (dy != 11'd0);
    wire        right = !dx[10];
    // the four quarters: angle = base + q or base - q
    wire [9:0]  base  = below ? 10'd512 : 10'd0;
    // pointer: a white triangle, half width = (rows from its tip) * 29 / 64
    wire [9:0]  ty    = PTR_TOP + 10'd28 - py;
    wire [14:0] half  = ({5'd0, ty} * 15'd29) >> 6;
    wire        ptr   = (py >= PTR_TOP) && (py < PTR_TOP + 10'd28) && ({5'd0, ax} <= half);

    // ROM read of the early address, then the ROM's output register: rom_q
    // lines up with the stage-1 registers of px / py below
    reg [18:0] rom_e = 19'd0, rom_q = 19'd0;
    always @(posedge clk) begin
        rom_e <= rom[in_box_e ? addr : 15'd0];
        rom_q <= rom_e;
    end

    reg        in_box_1 = 1'b0, minus_1 = 1'b0, ptr_1 = 1'b0;
    reg [9:0]  k_1 = 10'd0;
    always @(posedge clk) begin
        in_box_1 <= in_box;
        minus_1  <= (right == below);
        k_1      <= base + PTR_OFF - rot[15:6];
        ptr_1    <= ptr;
    end

    // stage 1 -> 2: slice, border, colour
    wire [1:0]  region = rom_q[18:17];
    wire [7:0]  thr    = rom_q[16:9];
    wire [8:0]  q      = rom_q[8:0];
    wire [9:0]  a      = minus_1 ? k_1 - {1'b0, q} : k_1 + {1'b0, q};
    wire [12:0] a5     = {a, 2'b00} + {3'd0, a};
    wire [9:0]  within = a5[9:0];
    wire        border = (thr != 8'd0) &&
                         (({2'b00, within} < {3'd0, thr}) || ({1'b0, within} > 11'd1024 - {3'd0, thr}));
    always @(posedge clk) begin
        pix_on  <= 1'b1;
        if (ptr_1)
            pix_rgb <= C_WHITE;
        else if (!in_box_1 || region == 2'd0) begin
            pix_on  <= 1'b0;
            pix_rgb <= 12'h000;
        end else if (region == 2'd1)
            pix_rgb <= C_WHITE;                        // rim
        else if (border)
            pix_rgb <= 12'h000;                        // slice border
        else if (region == 2'd3)
            pix_rgb <= C_WHITE;                        // hub
        else
            pix_rgb <= slice_colour(a5[12:10]);
    end
endmodule
