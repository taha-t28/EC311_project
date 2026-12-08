`timescale 1ns / 1ps
// -----------------------------------------------------------------------------
// tb_wheel.v  --  self-checking test of wheel.v (SUPER SPECIAL wheel)
//
//   * spin: busy right after a spin pulse, done pulses once when it stops,
//     150..210 frames per spin (about 3 s), turning slower and slower, the
//     slice under the pointer never changes once stopped, a spin while busy
//     is ignored, and over 60 spins every one of the 5 slices comes up
//   * drawing (2 clks after px/py): pointer, rim, hub and outside pixels, and
//     the slice colour at 72 points round the wheel against a real-number
//     model (atan2) for the current rotation, plus a black border pixel
// frame_tick is every 40 clks here (the wheel only needs ~15 clks a frame).
// -----------------------------------------------------------------------------
module tb_wheel;
    reg clk = 1'b0;
    always #5 clk = ~clk;

    reg        frame_tick = 1'b0;
    reg        spin = 1'b0;
    reg  [9:0] px = 10'd0, py = 10'd0;
    reg  [9:0] px_e = 10'd0, py_e = 10'd0;     // px / py one clk ahead (as vga_sync)
    wire       busy, done, pix_on;
    wire [2:0] slice;
    wire [11:0] pix_rgb;

    wheel dut (
        .clk(clk), .frame_tick(frame_tick), .spin(spin), .px(px), .py(py), .px_e(px_e), .py_e(py_e),
        .busy(busy), .done(done), .slice(slice), .pix_on(pix_on), .pix_rgb(pix_rgb)
    );

    integer cyc = 0;
    always @(posedge clk) begin
        cyc <= cyc + 1;
        frame_tick <= (cyc % 40 == 39);
    end

    integer errors = 0;
    integer frames, n, k, seen, last_step, step, done_count, i;
    reg [15:0] prev_rot;
    reg [4:0]  hits;

    function [11:0] slice_colour(input integer k);
        case (k)
            0: slice_colour = 12'hFE4;  1: slice_colour = 12'hF80;
            2: slice_colour = 12'h8EF;  3: slice_colour = 12'hB5F;
            default: slice_colour = 12'h3D3;
        endcase
    endfunction

    always @(posedge clk) if (done) done_count = done_count + 1;

    // pixel colour 2 clks after (x, y); px_e / py_e lead px / py by a clk
    task look(input integer x, input integer y);
        begin
            @(negedge clk); px_e = x; py_e = y;
            @(negedge clk); px = x; py = y;
            @(posedge clk); @(posedge clk); #1;
        end
    endtask

    task do_spin(output integer nframes);
        begin
            done_count = 0;
            @(negedge clk) spin = 1'b1;
            @(negedge clk) spin = 1'b0;
            @(negedge clk);
            if (!busy) begin $display("FAIL: not busy after spin"); errors = errors + 1; end
            // a second press while it turns does nothing
            @(negedge clk) spin = 1'b1;
            @(negedge clk) spin = 1'b0;
            nframes = 0;
            last_step = 70000;
            prev_rot = dut.rot;
            while (busy && nframes < 400) begin
                @(posedge frame_tick);
                @(negedge clk);
                nframes = nframes + 1;
                // each frame's turn is no bigger than the one before
                wait (dut.phase == 2'd2 || !busy);
                @(negedge clk);
                step = (dut.rot - prev_rot) & 16'hFFFF;
                if (nframes > 2 && step > last_step + 1) begin
                    $display("FAIL: frame %0d turned %0d after %0d", nframes, step, last_step);
                    errors = errors + 1;
                end
                last_step = step;
                prev_rot = dut.rot;
            end
            repeat (3) @(negedge clk);
            if (done_count != 1) begin
                $display("FAIL: done pulsed %0d times", done_count); errors = errors + 1;
            end
        end
    endtask

    real ang, fx, fy, aa, pos;
    integer exp_slice, ax, ay;
    initial begin
        repeat (5) @(negedge clk);

        // ---------------- spins ----------------
        hits = 5'd0;
        for (n = 0; n < 60; n = n + 1) begin
            do_spin(frames);
            if (frames < 150 || frames > 210) begin
                $display("FAIL: spin %0d took %0d frames", n, frames); errors = errors + 1;
            end
            hits[slice] = 1'b1;
            k = slice;
            // stopped: the pointer stays on the same slice, inside it
            pos = ((102.0 - dut.rot / 64.0) * 5.0 / 1024.0);
            while (pos < 0) pos = pos + 5.0;
            pos = pos - $floor(pos);
            if (pos < 0.15 || pos > 0.87) begin
                $display("FAIL: stopped %0.2f of the way into slice %0d", pos, k); errors = errors + 1;
            end
            repeat (200) @(negedge clk);
            if (slice != k || busy) begin
                $display("FAIL: wheel moved after stopping"); errors = errors + 1;
            end
            if (n < 3) $display("spin %0d: %0d frames, slice %0d", n, frames, k);
        end
        if (hits != 5'b11111) begin
            $display("FAIL: slices seen %b", hits); errors = errors + 1;
        end

        // ---------------- drawing ----------------
        look(200, 90 + 3);                         // pointer, near its wide top
        if (!pix_on || pix_rgb != 12'hEEE) begin $display("FAIL: pointer %h", pix_rgb); errors = errors + 1; end
        look(200 + 30, 90 + 3);                    // beside the pointer, above the wheel
        if (pix_on) begin $display("FAIL: beside pointer drawn"); errors = errors + 1; end
        look(200 + 137, 248);                      // rim
        if (!pix_on || pix_rgb != 12'hEEE) begin $display("FAIL: rim %h", pix_rgb); errors = errors + 1; end
        look(200 - 137, 248);
        if (!pix_on || pix_rgb != 12'hEEE) begin $display("FAIL: left rim %h", pix_rgb); errors = errors + 1; end
        look(200 + 140, 248);                      // outside
        if (pix_on) begin $display("FAIL: outside drawn"); errors = errors + 1; end
        look(200 + 100, 248 + 100);                // outside (corner of the box)
        if (pix_on) begin $display("FAIL: box corner drawn"); errors = errors + 1; end
        look(200 + 3, 248 + 2);                    // hub
        if (!pix_on || pix_rgb != 12'hEEE) begin $display("FAIL: hub %h", pix_rgb); errors = errors + 1; end

        // slice colours at radius 90, every 5 degrees, against atan2
        for (i = 0; i < 72; i = i + 1) begin
            ang = i * 5.0 + 2.5;                   // clockwise from straight up
            fx = 90.0 * $sin(ang * 3.14159265 / 180.0);
            fy = -90.0 * $cos(ang * 3.14159265 / 180.0);
            ax = (fx < 0) ? -$rtoi(-fx + 0.5) : $rtoi(fx + 0.5);
            ay = (fy < 0) ? -$rtoi(-fy + 0.5) : $rtoi(fy + 0.5);
            aa = $atan2(ax * 1.0, -ay * 1.0) * 1024.0 / (2 * 3.14159265);
            if (aa < 0) aa = aa + 1024.0;
            pos = (aa + 102.0 - (dut.rot >> 6)) * 5.0 / 1024.0;
            while (pos < 0) pos = pos + 5.0;
            while (pos >= 5.0) pos = pos - 5.0;
            exp_slice = $rtoi($floor(pos));
            look(200 + ax, 248 + ay);
            if (pos - exp_slice > 0.05 && pos - exp_slice < 0.95) begin
                if (!pix_on || pix_rgb != slice_colour(exp_slice)) begin
                    $display("FAIL: %0.1f deg (%0d,%0d) rgb %h, expected slice %0d", ang, ax, ay,
                             pix_rgb, exp_slice);
                    errors = errors + 1;
                end
            end
        end
        // the slice straight below the pointer (60 px down) is the slice output
        look(200, 248 - 120);
        if (pix_rgb != slice_colour(slice)) begin
            $display("FAIL: under the pointer %h, slice %0d", pix_rgb, slice); errors = errors + 1;
        end
        // a border pixel: the border just clockwise of the pointer's slice is
        // at angle 36 + rot (degrees); radius 100
        ang = 36.0 + (dut.rot >> 6) * 360.0 / 1024.0 - 0.0;
        // (102 units of 1024 is 35.86 deg)
        ang = (102.0 + (dut.rot >> 6)) * 360.0 / 1024.0 + 72.0 * 0;
        fx = 100.0 * $sin(ang * 3.14159265 / 180.0);
        fy = -100.0 * $cos(ang * 3.14159265 / 180.0);
        ax = (fx < 0) ? -$rtoi(-fx + 0.5) : $rtoi(fx + 0.5);
        ay = (fy < 0) ? -$rtoi(-fy + 0.5) : $rtoi(fy + 0.5);
        look(200 + ax, 248 + ay);
        if (!pix_on || pix_rgb != 12'h000) begin
            $display("FAIL: border pixel (%0d,%0d) %h", ax, ay, pix_rgb); errors = errors + 1;
        end

        if (errors == 0) $display("PASS: tb_wheel");
        else             $display("FAIL: tb_wheel, %0d errors", errors);
        $finish;
    end
endmodule
