`timescale 1ns / 1ps
// tb_powerup_flash: counts a power-up down from 360 frames and records every
// on/off phase of the ending flash. Checks: no flashing before the last 120
// frames, the first phase is white and lasts about 0.5 s (28..32 frames),
// phases never get longer, the last ones are at most 5 frames, white is off
// once the time is up, en = 0 (pause) holds everything, a short power-up
// (60 frames, Hardcore's minimum) flashes from its start, and topping the time
// up above 120 frames (Magnetic Ice +5 s) stops the warning.
module tb_powerup_flash;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg [2:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 3'd7);

    reg         en = 1'b1;
    reg  [10:0] left = 11'd0;
    wire        white;
    powerup_flash dut (.clk(clk), .frame_tick(frame_tick), .en(en), .left(left), .white(white));

    integer errors = 0, f, run, nphase, first_len, prev_len, last_len, white_frames;
    reg     prev_white;

    // one frame: the counter steps on frame_tick, then left goes down by one
    task frame;
        begin
            @(posedge frame_tick); @(negedge clk);
            if (en && left != 0) left = left - 1;
        end
    endtask

    initial begin
        repeat (4) @(negedge clk);

        // ---- full power-up, 360 frames ----
        left = 11'd360;
        nphase = 0; run = 0; prev_white = 1'b0; prev_len = 1000; first_len = 0;
        last_len = 0; white_frames = 0;
        for (f = 0; f < 365; f = f + 1) begin
            frame;
            if (left > 120 && white) begin
                $display("ERROR: white with %0d frames left", left); errors = errors + 1;
            end
            if (white) white_frames = white_frames + 1;
            if (left <= 119 && left != 0) begin
                if (white != prev_white && run != 0) begin
                    // a phase just ended
                    nphase = nphase + 1;
                    if (nphase == 1) begin
                        first_len = run;
                        if (!prev_white) begin $display("ERROR: first phase not white"); errors = errors + 1; end
                    end
                    if (run > prev_len + 1) begin
                        $display("ERROR: phase %0d is %0d frames, longer than the one before (%0d)",
                                 nphase, run, prev_len);
                        errors = errors + 1;
                    end
                    prev_len = run; last_len = run;
                    run = 0;
                end
                run = run + 1;
                prev_white = white;
            end
        end
        $display("full power-up: %0d phases, first %0d frames, last full one %0d frames, %0d white frames",
                 nphase, first_len, last_len, white_frames);
        if (first_len < 28 || first_len > 32) begin $display("ERROR: first phase should be ~30 frames"); errors = errors + 1; end
        if (last_len > 5) begin $display("ERROR: last phases should be <= 5 frames"); errors = errors + 1; end
        if (nphase < 8) begin $display("ERROR: too few flashes"); errors = errors + 1; end
        if (white !== 1'b0) begin $display("ERROR: still white after the power-up"); errors = errors + 1; end

        // ---- pause holds the flash ----
        left = 11'd100;
        repeat (3) frame;
        en = 1'b0;
        prev_white = white;
        repeat (40) begin
            frame;
            if (white !== prev_white || left != 97) begin
                $display("ERROR: flash changed while paused"); errors = errors + 1;
            end
        end
        en = 1'b1;

        // ---- short power-up: flashes from its start ----
        left = 11'd0; frame;
        left = 11'd60; frame;
        if (white !== 1'b1) begin $display("ERROR: 60-frame power-up did not start white"); errors = errors + 1; end

        // ---- topped up above the warning: no flash ----
        repeat (10) frame;
        left = left + 11'd300;
        frame; frame;
        if (white !== 1'b0) begin $display("ERROR: still flashing after +5 s"); errors = errors + 1; end

        if (errors == 0) $display("tb_powerup_flash: PASS");
        else             $display("tb_powerup_flash: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
