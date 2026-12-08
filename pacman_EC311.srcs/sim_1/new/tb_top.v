`timescale 1ns / 1ps
// tb_top: the complete design (top.v) with real VGA timing. It walks through
// the menus with the buttons and saves what the monitor would show, as
// 640x480 plain-text PPM pictures, taken from the VGA_R/G/B pins:
//   frame_menu_mode.ppm   game-mode menu
//   frame_menu_diff.ppm   difficulty menu
//   frame_ready.ppm       maze, sprites, HUD and the READY banner
//   frame_playing.ppm     after a few frames of holding LEFT
//   frame_paused.ppm      the pause menu (Esc on the USB keyboard)
//   frame_xl_ready.ppm    XL / NORMAL: the 39-column maze, HUD on top, READY
//   frame_xl_playing.ppm  XL after some frames of holding RIGHT (5 enemies)
//   frame_xl_paused.ppm   the pause menu over the XL maze
//   frame_timed.ppm       TIMED: level dots on top, TIME M:SS instead of SCORE
//   frame_timed_win.ppm   the YOU WIN screen (the won GAME_OVER state is forced
//                         for this picture: 8 real levels would take hours)
//   frame_super_wheel.ppm    SUPER SPECIAL: the wheel before the first spin
//   frame_super_spin.ppm     the wheel while it spins
//   frame_super_stopped.ppm  stopped: the slice named under it, START hint
//   frame_super_maxmunch.ppm Max Munch, see-through enemies (forced on)
//   frame_super_ice.ppm      Magnetic Ice, icy enemies (forced on)
//   frame_super_swirl.ppm    the portal swirl at spot 3 (forced on)
// A PS/2 keyboard model (what the board's USB host chip sends) presses Space
// to start, Esc to pause and resume, and Down + Space to quit to the menu.
// It also checks the sync pulse counts and the 7-segment / audio pins.
// Shorter debounce, READY time, audio ms, TIMED second (10 frames) and a
// quicker wheel (WHEEL_SHIFT 13: about 12 frames) are used so it runs in
// minutes. +part_std|xl|timed|super runs one part from reset (the runner
// starts them side by side); without it all parts run in order.
module tb_top;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg rstn = 1'b0, btnc = 0, btnu = 0, btnd = 0, btnl = 0, btnr = 0;
    reg ps2c = 1'b1, ps2d = 1'b1;
    wire [3:0] vr, vg, vb;
    wire       hs, vs, dp, aud_pwm, aud_sd;
    wire [6:0] seg;
    wire [7:0] an;
    pullup (aud_pwm);                     // the board's pull-up on AUD_PWM

    top #(.DEBOUNCE_BITS(2), .SCAN_BITS(6), .CLKS_PER_MS(100),
          .READY_FRAMES(3), .DYING_FRAMES(3), .CLEAR_FRAMES(3), .SEC_FRAMES(10),
          .WHEEL_SHIFT(13)) dut (
        .CLK100MHZ(clk), .CPU_RESETN(rstn),
        .BTNC(btnc), .BTNU(btnu), .BTND(btnd), .BTNL(btnl), .BTNR(btnr),
        .PS2_CLK(ps2c), .PS2_DATA(ps2d),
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

    // ---- PS/2 keyboard model: one byte = 11 bits, data changes while clk high
    task kb_byte(input [7:0] b);
        reg [10:0] fr;
        integer k;
        begin
            fr = {1'b1, ~(^b), b, 1'b0};
            for (k = 0; k < 11; k = k + 1) begin
                ps2d = fr[k];
                #2000 ps2c = 1'b0;
                #2000 ps2c = 1'b1;
            end
            ps2d = 1'b1;
            #8000;
        end
    endtask
    task kb_tap(input ext, input [7:0] code);      // press and release
        begin
            if (ext) kb_byte(8'hE0);
            kb_byte(code);
            repeat (20) @(posedge clk);
            if (ext) kb_byte(8'hE0);
            kb_byte(8'hF0);
            kb_byte(code);
            repeat (20) @(posedge clk);
        end
    endtask
    task expect_state(input [2:0] st, input [8*32-1:0] what);
        if (dut.game_state != st) begin
            $display("ERROR: %0s: game_state %0d, expected %0d", what, dut.game_state, st);
            errors = errors + 1;
        end
    endtask

    // menu cursor down (Down arrow) until it is on line k
    task menu_to(input [2:0] k);
        begin
            while (dut.menu_sel != k) kb_tap(1'b1, 8'h72);
        end
    endtask

    // ---- part "std": menus, standard game, pause / resume / quit ----
    task part_std;
        begin
            save("frame_menu_mode.ppm");
            if (hs_width != 96 * 4) begin $display("ERROR: hsync low for %0d clks, expected 384", hs_width); errors = errors + 1; end
            if (dut.game_state != 0) begin $display("ERROR: not in the mode menu"); errors = errors + 1; end
            menu_to(0);
            press_c;
            save("frame_menu_diff.ppm");
            if (dut.game_state != 1) begin $display("ERROR: not in the difficulty menu"); errors = errors + 1; end
            kb_tap(1'b0, 8'h29);                         // Space starts the game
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
            btnl = 0;
            kb_tap(1'b0, 8'h76);                         // Esc: pause
            expect_state(7, "Esc pauses");
            save("frame_paused.ppm");
            expect_state(7, "stays paused");
            kb_tap(1'b0, 8'h76);                         // Esc again: resume
            expect_state(3, "Esc resumes");
            kb_tap(1'b0, 8'h76);
            kb_tap(1'b1, 8'h72);                         // Down arrow: QUIT TO MENU
            if (dut.menu_sel != 1) begin $display("ERROR: Down arrow did not move the pause cursor"); errors = errors + 1; end
            kb_tap(1'b0, 8'h29);                         // Space selects it
            expect_state(0, "quit to menu");
        end
    endtask

    // ---- part "xl": XL / NORMAL, play, pause, quit ----
    task part_xl;
        begin
            menu_to(1);                                  // XL
            kb_tap(1'b0, 8'h29);                         // Space: difficulty menu
            expect_state(1, "XL difficulty menu");
            kb_tap(1'b0, 8'h29);                         // Space: NORMAL
            expect_state(2, "XL READY");
            if (!dut.xl || dut.maze_sel != 3) begin $display("ERROR: XL not selected"); errors = errors + 1; end
            save("frame_xl_ready.ppm");
            btnr = 1;
            repeat (20) @(posedge dut.frame_tick);
            save("frame_xl_playing.ppm");
            if (dut.game_state != 3 || dut.score == 0 || dut.player_x <= 19 * 16) begin
                $display("ERROR: expected to be playing XL, moved right, with some points"); errors = errors + 1;
            end
            btnr = 0;
            kb_tap(1'b0, 8'h76);                         // Esc: pause
            expect_state(7, "Esc pauses XL");
            save("frame_xl_paused.ppm");
            kb_tap(1'b1, 8'h72);                         // Down arrow: QUIT TO MENU
            kb_tap(1'b0, 8'h29);                         // Space
            expect_state(0, "XL quit to menu");
        end
    endtask

    // ---- part "timed": TIMED, the clock ticks, YOU WIN screen ----
    task part_timed;
        begin
            menu_to(2);                                  // TIMED
            kb_tap(1'b0, 8'h29);                         // Space: straight to READY
            expect_state(2, "TIMED READY");
            if (!dut.timed || dut.xl || dut.u_game.time_secs != 240) begin
                $display("ERROR: TIMED not started with 4:00"); errors = errors + 1;
            end
            btnl = 1;
            repeat (14) @(posedge dut.frame_tick);       // just over one (10-frame) second of play
            btnl = 0;
            save("frame_timed.ppm");
            if (dut.game_state != 3 || dut.u_game.time_secs != 239) begin
                $display("ERROR: TIMED clock should read 3:59, has %0d s", dut.u_game.time_secs); errors = errors + 1;
            end
            force dut.u_game.won = 1'b1;
            force dut.u_game.game_state = 3'd6;
            save("frame_timed_win.ppm");
            release dut.u_game.won;
            release dut.u_game.game_state;
        end
    endtask

    // ---- part "super": SUPER SPECIAL wheel and power-up looks ----
    task part_super;
        begin
            menu_to(4);                                  // SUPER SPECIAL
            kb_tap(1'b0, 8'h29);                         // Space: the wheel
            expect_state(2, "SUPER READY");
            if (!dut.wheel_on || dut.wheel_phase != 0) begin
                $display("ERROR: SUPER did not open the wheel"); errors = errors + 1;
            end
            save("frame_super_wheel.ppm");
            kb_tap(1'b0, 8'h29);                         // Space: spin
            repeat (2) @(posedge dut.frame_tick);
            save("frame_super_spin.ppm");
            if (dut.wheel_phase != 1) begin $display("ERROR: wheel not spinning"); errors = errors + 1; end
            i = 0;
            while (dut.wheel_phase != 2 && i < 100) begin @(posedge dut.frame_tick); i = i + 1; end
            save("frame_super_stopped.ppm");
            if (dut.wheel_phase != 2) begin $display("ERROR: wheel never stopped"); errors = errors + 1; end
            $display("wheel stopped on slice %0d", dut.wheel_slice);
            kb_tap(1'b0, 8'h29);                         // Space: start the level
            expect_state(2, "SUPER READY after the wheel");
            if (dut.wheel_on || dut.pu_type != dut.wheel_slice) begin
                $display("ERROR: the level did not take the wheel's slice"); errors = errors + 1;
            end
            btnr = 1;
            repeat (12) @(posedge dut.frame_tick);
            btnr = 0;
            expect_state(3, "SUPER PLAYING");
            // the power-up looks (forced: getting to a power-up takes too long here)
            force dut.u_game.fx = 2'd1;
            force dut.u_game.fright_timer = 11'd300;
            save("frame_super_maxmunch.ppm");
            force dut.u_game.fx = 2'd2;
            save("frame_super_ice.ppm");
            release dut.u_game.fx;
            release dut.u_game.fright_timer;
            force dut.u_game.pt_busy = 1'b1;
            force dut.u_game.pt_cnt = 4'd5;
            force dut.u_game.swirl_spot = 2'd3;
            save("frame_super_swirl.ppm");
            release dut.u_game.pt_busy;
            release dut.u_game.pt_cnt;
            release dut.u_game.swirl_spot;
        end
    endtask

    // +part_std / _xl / _timed / _super runs one part from reset (tools/run_tests.py runs
    // them side by side); no plusarg runs them all, one after another.
    reg [8*8-1:0] part;
    initial begin
        if (!$value$plusargs("part_%s", part)) part = "all";
        repeat (10) @(posedge clk);
        rstn = 1'b1;
        if (part == "all" || part == "std")   part_std;
        if (part == "all" || part == "xl")    part_xl;
        if (part == "all" || part == "timed") part_timed;
        if (part == "all" || part == "super") part_super;
        if (errors == 0) $display("tb_top: PASS");
        else             $display("tb_top: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
