`timescale 1ns / 1ps
// tb_vga_sync: checks 800x525 timing, sync pulse widths, pix_en spacing,
// visible pixel count and one frame_tick per frame (at px=0, py=480), and that
// px_e / py_e always hold the px / py of the next clk.
module tb_vga_sync;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;   // 100 MHz

    wire       pix_en, hsync, vsync, video_on, frame_tick;
    wire [9:0] px, py, px_e, py_e;

    vga_sync dut (
        .clk(clk), .rst(rst), .pix_en(pix_en), .hsync(hsync), .vsync(vsync),
        .video_on(video_on), .px(px), .py(py), .px_e(px_e), .py_e(py_e),
        .frame_tick(frame_tick)
    );

    integer errors = 0;
    integer clk_since_pe = 0, seen_pe = 0;
    integer pe_cnt = 0, hs_low = 0, hs_falls = 0;
    integer lines = 0, vs_low_lines = 0, ft_cnt = 0, vis_cnt = 0, vs_falls = 0;
    reg hs_d = 1'b1, vs_d = 1'b1;

    // px_e / py_e lead px / py by exactly one clk
    reg [9:0] pxe_d = 10'd0, pye_d = 10'd0;
    integer early_bad = 0, early_checks = 0;
    always @(posedge clk) begin
        if (!rst && early_checks > 0 && (px != pxe_d || py != pye_d)) begin
            if (early_bad < 5) $display("ERROR: px/py %0d/%0d, but px_e/py_e a clk ago %0d/%0d", px, py, pxe_d, pye_d);
            early_bad = early_bad + 1; errors = errors + 1;
        end
        if (!rst) early_checks = early_checks + 1;
        pxe_d <= px_e;
        pye_d <= py_e;
    end

    always @(posedge clk) if (!rst) begin
        // pix_en must be exactly every 4th clk
        if (pix_en) begin
            if (seen_pe && clk_since_pe != 3) begin
                $display("ERROR: pix_en spacing %0d clks", clk_since_pe + 1); errors = errors + 1;
            end
            seen_pe = 1; clk_since_pe = 0;
            pe_cnt = pe_cnt + 1;
            if (!hsync)   hs_low  = hs_low + 1;
            if (video_on) vis_cnt = vis_cnt + 1;
        end else begin
            clk_since_pe = clk_since_pe + 1;
        end

        if (frame_tick) begin
            ft_cnt = ft_cnt + 1;
            if (px !== 10'd0 || py !== 10'd480) begin
                $display("ERROR: frame_tick at px=%0d py=%0d", px, py); errors = errors + 1;
            end
        end

        // hsync falling edge: one line has passed
        if (hs_d && !hsync) begin
            if (hs_falls > 0) begin
                if (pe_cnt != 800) begin $display("ERROR: line = %0d pixels (want 800)", pe_cnt); errors = errors + 1; end
                if (hs_low != 96)  begin $display("ERROR: hsync low %0d pixels (want 96)", hs_low); errors = errors + 1; end
            end
            hs_falls = hs_falls + 1; pe_cnt = 0; hs_low = 0;
            lines = lines + 1;
            if (!vsync) vs_low_lines = vs_low_lines + 1;
        end

        // vsync falling edge: one frame has passed
        if (vs_d && !vsync) begin
            if (vs_falls > 0) begin
                if (lines != 525)          begin $display("ERROR: frame = %0d lines (want 525)", lines); errors = errors + 1; end
                if (vs_low_lines != 2)     begin $display("ERROR: vsync low %0d lines (want 2)", vs_low_lines); errors = errors + 1; end
                if (ft_cnt != 1)           begin $display("ERROR: %0d frame_ticks in a frame (want 1)", ft_cnt); errors = errors + 1; end
                if (vis_cnt != 640 * 480)  begin $display("ERROR: %0d visible pixels (want 307200)", vis_cnt); errors = errors + 1; end
                $display("frame %0d: %0d lines, vsync low %0d lines, %0d frame_tick, %0d visible pixels",
                         vs_falls, lines, vs_low_lines, ft_cnt, vis_cnt);
            end
            vs_falls = vs_falls + 1;
            lines = 0; vs_low_lines = 0; ft_cnt = 0; vis_cnt = 0;
        end

        hs_d <= hsync;
        vs_d <= vsync;
    end

    initial begin
        repeat (5) @(posedge clk);
        rst = 1'b0;
        wait (vs_falls == 4);   // 3 complete frames checked
        if (errors == 0) $display("tb_vga_sync PASS");
        else             $display("tb_vga_sync FAIL: %0d errors", errors);
        $finish;
    end
endmodule
