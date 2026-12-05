`timescale 1ns / 1ps
// tb_audio_pwm:
//   1. real timing: the pellet blip (E6, 25 ms) lasts 25 ms and its square wave
//      toggles every 37908 clks (1319 Hz);
//   2. fast timing (10 clks per "ms"): a pellet blip must not cut off the death
//      sound, a higher effect must replace a lower one, every effect ends, and
//      the output is silent (0 = pin pulled low) when nothing plays.
module tb_audio_pwm;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg  [2:0] cmd_a = 3'd0, cmd_b = 3'd0;
    wire       pwm_a, play_a, pwm_b, play_b;
    audio_pwm                       dut_a (.clk(clk), .rst(rst), .sound_cmd(cmd_a), .pwm_out(pwm_a), .playing(play_a));
    audio_pwm #(.CLKS_PER_MS(10))   dut_b (.clk(clk), .rst(rst), .sound_cmd(cmd_b), .pwm_out(pwm_b), .playing(play_b));

    integer errors = 0, toggles = 0, t0, t1, n;
    reg last_sq = 1'b0;
    always @(posedge clk) begin
        if (dut_a.square != last_sq) toggles = toggles + 1;
        last_sq <= dut_a.square;
    end

    task send_b(input [2:0] c);
        begin @(negedge clk); cmd_b = c; @(negedge clk); cmd_b = 3'd0; end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        rst = 1'b0;

        // ---- 2. fast timing ----
        if (play_b || pwm_b) begin $display("ERROR: noise when idle"); errors = errors + 1; end
        send_b(3'd4);                                   // death
        repeat (50) @(posedge clk);
        send_b(3'd1);                                   // pellet: must be ignored
        if (dut_b.sound != 3'd4) begin $display("ERROR: pellet cut off the death sound"); errors = errors + 1; end
        send_b(3'd6);                                   // jingle: higher, replaces it
        if (dut_b.sound != 3'd6) begin $display("ERROR: start jingle did not start"); errors = errors + 1; end
        n = 0;
        while (play_b && n < 20000) begin @(posedge clk); n = n + 1; end
        // jingle = 140*3+70+140*3+250 = 1160 ms, x10 clks
        $display("start jingle lasted %0d fast clks (expected ~11600)", n);
        if (play_b || n < 11000 || n > 12000) begin $display("ERROR: jingle length"); errors = errors + 1; end
        for (n = 1; n < 8; n = n + 1) begin
            send_b(n);
            t0 = 0;
            while (play_b && t0 < 30000) begin @(posedge clk); t0 = t0 + 1; end
            if (play_b) begin $display("ERROR: sound %0d never ends", n); errors = errors + 1; end
        end
        if (pwm_b) begin $display("ERROR: output not low after the sounds"); errors = errors + 1; end

        // ---- 1. real timing ----
        @(negedge clk); cmd_a = 3'd1; @(negedge clk); cmd_a = 3'd0;
        toggles = 0;
        t0 = $time;
        wait (!play_a);
        t1 = $time;
        $display("pellet blip: %0d us, %0d square-wave toggles (expected 25000 us, ~65)",
                 (t1 - t0) / 1000, toggles);
        if ((t1 - t0) / 1000 < 24900 || (t1 - t0) / 1000 > 25100) begin
            $display("ERROR: blip length"); errors = errors + 1;
        end
        if (toggles < 64 || toggles > 67) begin $display("ERROR: blip pitch"); errors = errors + 1; end

        if (errors == 0) $display("tb_audio_pwm: PASS");
        else             $display("tb_audio_pwm: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
