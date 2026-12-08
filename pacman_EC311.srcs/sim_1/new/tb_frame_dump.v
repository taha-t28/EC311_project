`timescale 1ns / 1ps
// tb_frame_dump: runs vga_sync + tile_map + maze_renderer for one full frame and
// writes it to frame.ppm (640x480, plain-text PPM, 4 bits per colour), so the
// picture can be checked without a monitor. A few pellets are eaten first to
// show that writes reach the screen.
module tb_frame_dump;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    wire       pix_en, hsync, vsync, video_on, frame_tick;
    wire [9:0] px, py;
    vga_sync u_sync (
        .clk(clk), .rst(rst), .pix_en(pix_en), .hsync(hsync), .vsync(vsync),
        .video_on(video_on), .px(px), .py(py), .frame_tick(frame_tick)
    );

    reg        we = 1'b0;
    reg  [10:0] waddr = 11'd0;
    wire [10:0] raddr_r;
    wire [9:0] pellets_left;
    wire [1:0] rdata_r;
    tile_map u_tiles (
        .clk(clk), .rst(rst), .maze_sel(4'd0), .load_level(1'b0),
        .we(we), .waddr(waddr), .wdata(2'd0),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .raddr_p(11'd0), .rdata_p(), .raddr_e(11'd0), .rdata_e(),
        .pellets_left(pellets_left)
    );

    wire        in_maze;
    wire [11:0] rgb;
    maze_renderer u_render (
        .clk(clk), .xl(1'b0), .maze_sel(4'd0), .px(px), .py(py), .video_on(video_on),
        .raddr_r(raddr_r), .rdata_r(rdata_r),
        .in_maze(in_maze), .maze_rgb(rgb)
    );

    reg [11:0] img [0:640*480-1];
    integer i, f;

    always @(posedge clk)
        if (pix_en && video_on) img[py * 640 + px] <= rgb;

    initial begin
        repeat (5) @(posedge clk);
        rst = 1'b0;
        repeat (2100) @(posedge clk);          // power-up load done
        // eat the pellets in row 1, cols 1..6 (address = row*64 + col)
        for (i = 1; i <= 6; i = i + 1) begin
            @(negedge clk); we = 1'b1; waddr = 64 + i;
        end
        @(negedge clk); we = 1'b0;
        $display("pellets_left = %0d", pellets_left);

        @(posedge frame_tick);                 // end of the current frame
        @(posedge frame_tick);                 // a full frame captured
        @(posedge clk);
        f = $fopen("frame.ppm", "w");
        $fdisplay(f, "P3\n640 480\n15");
        for (i = 0; i < 640 * 480; i = i + 1)
            $fdisplay(f, "%0d %0d %0d", img[i][11:8], img[i][7:4], img[i][3:0]);
        $fclose(f);
        $display("wrote frame.ppm");
        $finish;
    end
endmodule
