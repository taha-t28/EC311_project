`timescale 1ns / 1ps
// tb_game_fsm: drives game_fsm with fake eat pulses, positions and buttons.
//   menus (mode -> difficulty -> back -> start), READY timing, scoring,
//   power pellet + frightened time, eating an enemy (+200), a deadly touch
//   (also across the tunnel edge), DYING -> READY with a life lost, level
//   clear -> level 2, scatter/chase switching, GAME OVER and back to the menu.
module tb_game_fsm;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [3:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 4'd15);

    reg        b_start = 0, b_up = 0, b_down = 0, b_left = 0;
    reg        eat_pellet = 0, eat_power = 0;
    reg [9:0]  pellets_left = 10'd100;
    reg [8:0]  plx = 13 * 16, ply = 21 * 16;
    reg [35:0] ex_all, ey_all;
    reg [3:0]  scared = 4'd0;

    wire        freeze, respawn, load_level;
    wire [1:0]  mode, lives, game_mode, difficulty, menu_sel;
    wire [3:0]  eaten, level;
    wire [2:0]  state, sound;
    wire [15:0] score;
    wire [4:0]  espeed;

    game_fsm #(
        .READY_FRAMES(5), .DYING_FRAMES(4), .CLEAR_FRAMES(6),
        .SCATTER_FRAMES(10), .CHASE_FRAMES(20),
        .FRIGHT_FRAMES(12), .FRIGHT_STEP(2), .FRIGHT_MIN(4)
    ) dut (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(b_start), .btn_up(b_up), .btn_down(b_down), .btn_left(b_left),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(plx), .player_y(ply), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(scared),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(eaten), .game_state(state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(espeed)
    );

    integer errors = 0;
    integer n_respawn = 0, n_load = 0, n_eaten = 0;
    reg [2:0] last_sound = 0;
    always @(negedge clk) begin   // negedge: sample the 1-clk pulses safely
        if (respawn) n_respawn = n_respawn + 1;
        if (load_level) n_load = n_load + 1;
        if (eaten != 0) n_eaten = n_eaten + 1;
        if (sound != 0) last_sound = sound;
    end

    task check(input cond, input [8*48-1:0] what);
        if (!cond) begin $display("ERROR %0t: %0s (state=%0d score=%0d lives=%0d level=%0d)",
                                  $time, what, state, score, lives, level); errors = errors + 1; end
    endtask
    task frames(input integer n);
        repeat (n) begin @(posedge frame_tick); repeat (2) @(posedge clk); end
    endtask
    // which: 0 start, 1 up, 2 down, 3 left
    task press_btn(input integer which);
        begin
            @(negedge clk);
            {b_start, b_up, b_down, b_left} = 4'b1000 >> which;
            repeat (3) @(negedge clk);
            {b_start, b_up, b_down, b_left} = 4'b0000;
            repeat (3) @(negedge clk);
        end
    endtask
    task pulse_pellet; begin @(negedge clk); eat_pellet = 1; @(negedge clk); eat_pellet = 0; repeat (2) @(negedge clk); end endtask
    task pulse_power;  begin @(negedge clk); eat_power  = 1; @(negedge clk); eat_power  = 0; repeat (2) @(negedge clk); end endtask
    // put every enemy far away, then enemy e at (x, y)
    task place(input integer e, input integer x, input integer y);
        integer i;
        begin
            for (i = 0; i < 4; i = i + 1) begin ex_all[9*i +: 9] = 0; ey_all[9*i +: 9] = 0; end
            ex_all[9*e +: 9] = x; ey_all[9*e +: 9] = y;
        end
    endtask

    integer m, toggles;
    reg last_mode;
    initial begin
        place(0, 0, 0);
        repeat (3) @(posedge clk);
        rst = 1'b0;
        repeat (3) @(posedge clk);

        // ---- menus ----
        check(state == 0 && freeze, "starts in the mode menu, frozen");
        press_btn(2); check(menu_sel == 0 && last_sound == 7, "only one mode: cursor stays on STANDARD");
        press_btn(1);   check(menu_sel == 0, "cursor stays");
        press_btn(0); check(state == 1 && game_mode == 0, "center -> difficulty menu");
        press_btn(3);  check(state == 0, "left -> back to mode menu");
        press_btn(0); check(state == 1, "difficulty menu again");
        press_btn(2);  check(menu_sel == 0, "only one difficulty");
        press_btn(0);
        check(state == 2 && difficulty == 0, "center -> READY");
        check(n_load == 1 && n_respawn == 1 && last_sound == 6, "new game: load_level, respawn, jingle");
        check(score == 0 && lives == 3 && level == 1, "new game values");
        check(espeed == 14, "NORMAL enemy speed on level 1");
        frames(6);
        check(state == 3 && !freeze, "READY -> PLAYING after READY_FRAMES");

        // ---- scoring ----
        pulse_pellet; pulse_pellet; pulse_pellet;
        check(score == 30 && last_sound == 1, "3 pellets = 30");
        pulse_power;
        check(score == 80 && mode == 2 && last_sound == 2, "power pellet = +50, frightened");
        // eat frightened enemy 2
        place(2, plx + 5, ply - 3); scared = 4'b1111;
        frames(1);
        check(score == 280 && n_eaten == 1 && last_sound == 3, "frightened enemy eaten = +200");
        place(0, 0, 0);
        frames(14);
        check(mode != 2, "frightened time over");
        scared = 4'b0000;

        // ---- scatter / chase switching ----
        toggles = 0; last_mode = mode[0];
        for (m = 0; m < 60; m = m + 1) begin
            frames(1);
            if (mode[0] != last_mode) toggles = toggles + 1;
            last_mode = mode[0];
        end
        check(toggles >= 3 && toggles <= 5, "scatter/chase alternate (10/20 frames)");

        // ---- deadly touch across the tunnel edge ----
        plx = 2; ply = 13 * 16;
        place(1, 445, 13 * 16 + 2);
        frames(1);
        check(state == 4 && freeze && last_sound == 4, "touch across the tunnel -> DYING");
        place(0, 0, 0);
        frames(5);
        check(state == 2 && lives == 2 && n_respawn == 2, "DYING -> READY, one life lost");
        frames(6);

        // ---- level clear ----
        pellets_left = 0;
        frames(1);
        check(state == 5 && last_sound == 5, "no pellets -> LEVEL_CLEAR");
        pellets_left = 100;
        frames(7);
        check(state == 2 && level == 2 && n_load == 2 && n_respawn == 3, "next level, maze reloaded");
        check(espeed == 15, "enemies faster on level 2");
        frames(6);

        // ---- lose the remaining lives ----
        plx = 13 * 16; ply = 21 * 16;
        place(3, plx, ply);
        frames(1); check(state == 4, "caught (2 lives left)");
        frames(5); check(state == 2 && lives == 1, "1 life left");
        frames(6); frames(1); check(state == 4, "caught again");
        frames(5); check(state == 6 && lives == 0, "GAME OVER");
        place(0, 0, 0);
        frames(10); check(state == 6, "stays in GAME OVER");
        press_btn(0); check(state == 0, "center -> mode menu");
        press_btn(0); press_btn(0);
        check(state == 2 && score == 0 && lives == 3 && level == 1, "restart resets the game");

        if (errors == 0) $display("tb_game_fsm: PASS");
        else             $display("tb_game_fsm: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
