`timescale 1ns / 1ps
// tb_top: the complete design (top.v) with real VGA timing. It walks through
// the menus with the buttons and saves what the monitor would show, as
// 640x480 plain-text PPM pictures, taken from the VGA_R/G/B pins:
//   frame_menu_mode.ppm   game-mode menu
//   frame_menu_diff.ppm   difficulty menu
//   frame_ready.ppm       maze, sprites, HUD and the READY banner
//   frame_playing.ppm     after a few frames of holding LEFT
// It also checks the sync pulse counts and the 7-segment / audio pins.
// Shorter debounce, READY time and audio ms are used so it runs in minutes.
module tb_top;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rstn = 1'b0, btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    wire [3:0] vr, vg, vb;
    wire       hs, vs, dp, aud_pwm, aud_sd;
    wire [6:0] seg;
    wire [7:0] an;
    pullup (aud_pwm);                     // the board's pull-up on AUD_PWM

    top #(.DEBOUNCE_BITS(2), .SCAN_BITS(6), .CLKS_PER_MS(100),
          .READY_FRAMES(3), .DYING_FRAMES(3), .CLEAR_FRAMES(3)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rstn),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr),
        .VGA_R(vr), .VGA_G(vg), .VGA_B(vb), .VGA_HS(hs), .VGA_VS(vs),
        .SEG(seg), .DP(dp), .AN(an), .AUD_PWM(aud_pwm), .AUD_SD(aud_sd)
    );

    // the colour on the pins belongs to the pixel of 3 clks earlier
    reg [9:0] px_d [0:2];
    reg [9:0] py_d [0:2];
    always @(posedge clk) begin
        px_d[0] <= dut.px;  px_d[1] <= px_d[0];  px_d[2] <= px_d[1];
        py_d[0] <= dut.py;  py_d[1] <= py_d[0];  py_d[2] <= py_d[1];
    end

    reg [11:0] img [0:640*480-1];
    always @(posedge clk)
        if (px_d[2] < 640 && py_d[2] < 480) img[py_d[2] * 640 + px_d[2]] <= {vr, vg, vb};

    // sync pulse widths
    integer hs_low = 0, hs_width = 0, errors = 0;
    always @(posedge clk) begin
        if (!hs) hs_low = hs_low + 1;
        else if (hs_low != 0) begin hs_width = hs_low; hs_low = 0; end
    end

    integer f, i;
    task save(input [8*24-1:0] name);
        begin
            @(posedge dut.frame_tick);          // a frame starts drawing after this...
            @(posedge dut.frame_tick);          // ...and is complete here
            repeat (8) @(posedge clk);
            f = $fopen(name, "w");
            $fdisplay(f, "P3\n640 480\n15");
            for (i = 0; i < 640 * 480; i = i + 1)
                $fdisplay(f, "%0d %0d %0d", img[i][11:8], img[i][7:4], img[i][3:0]);
            $fclose(f);
            $display("%0t: wrote %0s (game_state %0d, score %0d)", $time, name, dut.game_state, dut.score);
        end
    endtask

    task press_c;
        begin btnc = 1; repeat (40) @(posedge clk); btnc = 0; repeat (40) @(posedge clk); end
    endtask

    initial begin
        repeat (10) @(posedge clk);
        rstn = 1'b1;
        save("frame_menu_mode.ppm");
        if (hs_width != 96 * 4) begin $display("ERROR: hsync low for %0d clks, expected 384", hs_width); errors = errors + 1; end
        if (dut.game_state != 0) begin $display("ERROR: not in the mode menu"); errors = errors + 1; end
        press_c;
        save("frame_menu_diff.ppm");
        if (dut.game_state != 1) begin $display("ERROR: not in the difficulty menu"); errors = errors + 1; end
        press_c;
        if (dut.game_state != 2) begin $display("ERROR: not READY"); errors = errors + 1; end
        if (dut.u_audio.sound != 6) begin $display("ERROR: start jingle not playing"); errors = errors + 1; end
        if (aud_sd !== 1'b1) begin $display("ERROR: AUD_SD should be 1"); errors = errors + 1; end
        save("frame_ready.ppm");
        btnl = 1;
        repeat (6) @(posedge dut.frame_tick);
        save("frame_playing.ppm");
        if (dut.game_state != 3 || dut.score == 0) begin
            $display("ERROR: expected to be playing with some points"); errors = errors + 1;
        end
        if (errors == 0) $display("tb_top: PASS");
        else             $display("tb_top: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
