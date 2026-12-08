`timescale 1ns / 1ps
// tb_kbd_keys: feeds scan-code bytes to kbd_keys and checks the key levels.
//   every key's press and release, both keys of a pair held at once (the
//   output stays high until both are up), E0 arrows vs. the plain codes that
//   share their second byte (75 = keypad 8 must not press Up), unknown codes,
//   fake-shift sequences, and rst.
module tb_kbd_keys;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg  [7:0] data = 8'd0;
    reg        valid = 1'b0;
    wire up, down, left, right, space, esc;
    kbd_keys dut (
        .clk(clk), .rst(rst), .data(data), .valid(valid),
        .key_up(up), .key_down(down), .key_left(left), .key_right(right),
        .key_space(space), .key_esc(esc)
    );
    wire [5:0] keys = {up, down, left, right, space, esc};

    integer errors = 0;

    task byte_in(input [7:0] b);
        begin
            @(negedge clk) begin data = b; valid = 1'b1; end
            @(negedge clk) valid = 1'b0;
            repeat (3) @(negedge clk);
        end
    endtask
    task press(input ext_key, input [7:0] code);
        begin if (ext_key) byte_in(8'hE0); byte_in(code); end
    endtask
    task release_key(input ext_key, input [7:0] code);
        begin if (ext_key) byte_in(8'hE0); byte_in(8'hF0); byte_in(code); end
    endtask
    task expect_keys(input [5:0] want, input [8*24-1:0] what);
        begin
            if (keys !== want) begin
                $display("ERROR %0s: keys {up,down,left,right,space,esc} = %b, expected %b",
                         what, keys, want);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        repeat (3) @(negedge clk);
        rst = 1'b0;
        expect_keys(6'b000000, "after reset");

        press(0, 8'h1D); expect_keys(6'b100000, "W down");
        release_key(0, 8'h1D); expect_keys(6'b000000, "W up");
        press(0, 8'h1B); expect_keys(6'b010000, "S down");
        release_key(0, 8'h1B); expect_keys(6'b000000, "S up");
        press(0, 8'h1C); expect_keys(6'b001000, "A down");
        release_key(0, 8'h1C); expect_keys(6'b000000, "A up");
        press(0, 8'h23); expect_keys(6'b000100, "D down");
        release_key(0, 8'h23); expect_keys(6'b000000, "D up");
        press(0, 8'h29); expect_keys(6'b000010, "Space down");
        release_key(0, 8'h29); expect_keys(6'b000000, "Space up");
        press(0, 8'h76); expect_keys(6'b000001, "Esc down");
        release_key(0, 8'h76); expect_keys(6'b000000, "Esc up");

        press(1, 8'h75); expect_keys(6'b100000, "Up arrow down");
        release_key(1, 8'h75); expect_keys(6'b000000, "Up arrow up");
        press(1, 8'h72); expect_keys(6'b010000, "Down arrow down");
        release_key(1, 8'h72); expect_keys(6'b000000, "Down arrow up");
        press(1, 8'h6B); expect_keys(6'b001000, "Left arrow down");
        release_key(1, 8'h6B); expect_keys(6'b000000, "Left arrow up");
        press(1, 8'h74); expect_keys(6'b000100, "Right arrow down");
        release_key(1, 8'h74); expect_keys(6'b000000, "Right arrow up");

        // keypad 8 / 2 / 4 / 6 share the arrows' second byte without E0
        press(0, 8'h75); press(0, 8'h72); press(0, 8'h6B); press(0, 8'h74);
        expect_keys(6'b000000, "keypad, no E0");

        // W and Up held together: still up until both are released
        press(0, 8'h1D); press(1, 8'h75);
        release_key(0, 8'h1D); expect_keys(6'b100000, "Up still held");
        release_key(1, 8'h75); expect_keys(6'b000000, "both released");

        // two keys at once, then fake shift around an arrow, unknown codes
        press(0, 8'h1C); press(0, 8'h29); expect_keys(6'b001010, "A + Space");
        byte_in(8'hE0); byte_in(8'h12); press(1, 8'h74);
        expect_keys(6'b001110, "fake shift + Right");
        press(0, 8'h15); press(1, 8'h1F); release_key(0, 8'h44);
        expect_keys(6'b001110, "unknown codes");

        @(negedge clk) rst = 1'b1;
        @(negedge clk) rst = 1'b0;
        expect_keys(6'b000000, "rst");
        // a stray break prefix is cleared by rst: the next code is a press
        byte_in(8'hF0);
        @(negedge clk) rst = 1'b1;
        @(negedge clk) rst = 1'b0;
        press(0, 8'h1D); expect_keys(6'b100000, "press after rst");

        if (errors == 0) $display("tb_kbd_keys: PASS");
        else             $display("tb_kbd_keys: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
