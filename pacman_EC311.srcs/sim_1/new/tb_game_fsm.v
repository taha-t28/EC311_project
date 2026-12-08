`timescale 1ns / 1ps
// tb_game_fsm: drives game_fsm with fake eat pulses, positions and buttons.
//   menus (mode -> difficulty -> back -> start), READY timing, scoring,
//   power pellet + frightened time, eating an enemy (+200), a deadly touch
//   (also across the tunnel edge), DYING -> READY with a life lost, level
//   clear -> level 2, scatter/chase switching, GAME OVER and back to the menu,
//   pause (Esc): freezes timers, keeps scoring a frame already started,
//   RESUME / QUIT TO MENU with up/down + center, Esc resumes.
//   Every frame_tick in PLAYING: freeze is high exactly when a life is lost
//   on it (caught -> DYING, or a TIMED time-out), so nobody moves that frame.
//   5 modes (cursor wraps), difficulty menu only for STANDARD and XL,
//   lives / maze slot / frightened time per difficulty, TIMED, MRS. MUNCH and
//   SUPER SPECIAL start straight away, Mrs. Munch maze changes every 2 levels.
//   XL: xl = 1, enemy 4 is in play (deadly) only in XL, the tunnel wraps at
//   624 instead of 448, and e4_kind is redrawn at random for new games and
//   levels.
//   TIMED (2 frames per second here, real clock lengths): 4:00 at the start,
//   frozen in READY and during a power-up, +10 s per enemy eaten up to the
//   cap (4:30), time-out = a life lost with a full clock and no respawn,
//   being caught leaves the clock alone, 30 s less each level, clearing
//   level 8 = GAME_OVER with won, time-out on the last life = GAME OVER,
//   clock_mss matches M:SS throughout.
//   MRS. MUNCH: tunnel rows per maze, bonus_spawn exactly at the 64th and
//   176th pellet of a level (power pellets count; the count restarts each
//   level), bonus points added with sound 3, one extra life at 10,000 (not
//   twice, not in other modes), first_scatter only in the first scatter of
//   a level (not after a life lost, back on the next level).
//   SUPER SPECIAL: the wheel before every level (not after a lost life):
//   READY waits, center spins, wheel_done, center starts with pu_type = the
//   slice. NORMAL as usual; MAX MUNCH (harmless, not frightened, scatter/chase
//   keeps going, fright length); ICE (5 s, harmless, scatter/chase paused,
//   +5 s per power-up, capped at 2047); PORTAL (power-ups give nothing,
//   clears with 4 tiles left, Munch held 0.25 s at a spot then sent to the
//   diagonal spot, no retrigger until he steps off, used spots open for
//   enemies with aim on the newest, both open at once, they close again,
//   a lost life during the wait); COMBO (each power-up a random type, all 4
//   types seen, queued while one runs, queue runs in order, a Combo portal
//   goes to the spot diagonal to where it was eaten and opens nothing, a
//   lost life empties the queue).
module tb_game_fsm;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [3:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 4'd15);

    reg        b_start = 0, b_up = 0, b_down = 0, b_left = 0, b_pause = 0;
    reg        eat_pellet = 0, eat_power = 0;
    reg [9:0]  pellets_left = 10'd100;
    reg [9:0]  plx = 13 * 16;
    reg [8:0]  ply = 21 * 16;
    reg [49:0] ex_all;
    reg [44:0] ey_all;
    reg [4:0]  scared = 5'd0;
    reg        b_eaten = 1'b0;
    reg [12:0] b_pts = 13'd0;
    wire       mrs, bspawn, first_scatter;
    wire [4:0] tun_a, tun_b;
    reg  [10:0] eat_addr = 11'd0;
    reg         w_done = 1'b0;
    reg  [2:0]  w_slice = 3'd0;
    wire        super_m, wheel_on, wheel_spin, max_munch, ice, portal_lvl, p_hold, tp_go;
    wire        swirl_on, aim_on;
    wire [1:0]  wheel_phase, tp_spot, swirl_spot, aim_spot;
    wire [2:0]  pu_type;
    wire [3:0]  swirl_phase, portal_open;

    wire        freeze, respawn, load_level;
    wire [1:0]  mode, difficulty;
    wire [2:0]  lives, game_mode, menu_sel;
    wire [3:0]  maze_sel;
    wire [10:0] power_left;
    wire [4:0]  eaten;
    wire [3:0]  level;
    wire        xl;
    wire [1:0]  e4_kind;
    wire        timed, won;
    wire [8:0]  tsecs;
    wire [11:0] mss;
    function [11:0] mss_of(input integer t);
        reg [3:0] m, tn, o;
        begin
            m = t / 60; tn = (t % 60) / 10; o = t % 10;
            mss_of = {m, tn, o};
        end
    endfunction
    wire [2:0]  state, sound;
    wire [15:0] score;
    wire [4:0]  espeed;

    game_fsm #(
        .READY_FRAMES(5), .DYING_FRAMES(4), .CLEAR_FRAMES(6),
        .SCATTER_FRAMES(10), .CHASE_FRAMES(20),
        .FRIGHT_FRAMES(12), .FRIGHT_STEP(2), .FRIGHT_MIN(4),
        .HC_FRIGHT_CUT(6), .HC_FRIGHT_MIN(2),
        .SEC_FRAMES(2), .PORTAL_OPEN(40)
    ) dut (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(b_start), .btn_up(b_up), .btn_down(b_down), .btn_left(b_left),
        .btn_pause(b_pause),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(plx), .player_y(ply), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(scared),
        .bonus_eaten(b_eaten), .bonus_points(b_pts),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(eaten), .game_state(state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(espeed), .maze_sel(maze_sel), .power_left(power_left),
        .xl(xl), .e4_kind(e4_kind),
        .timed(timed), .won(won), .time_secs(tsecs), .clock_mss(mss),
        .mrs(mrs), .bonus_spawn(bspawn), .first_scatter(first_scatter),
        .tun_a(tun_a), .tun_b(tun_b),
        .eat_addr(eat_addr), .wheel_done(w_done), .wheel_slice(w_slice),
        .super_m(super_m), .wheel_on(wheel_on), .wheel_phase(wheel_phase),
        .wheel_spin(wheel_spin), .pu_type(pu_type), .max_munch(max_munch), .ice(ice),
        .portal_lvl(portal_lvl), .p_hold(p_hold), .tp_go(tp_go), .tp_spot(tp_spot),
        .swirl_on(swirl_on), .swirl_spot(swirl_spot), .swirl_phase(swirl_phase),
        .portal_open(portal_open), .aim_on(aim_on), .aim_spot(aim_spot)
    );

    integer errors = 0;

    // freeze at the frame_tick a life is lost (checked on every frame_tick)
    reg        ft_seen = 1'b0, ft_freeze = 1'b0;
    reg  [2:0] ft_lives = 3'd0;
    integer    n_ft_lost = 0, ft_bad = 0;
    always @(posedge clk) begin
        if (ft_seen) begin
            if (state == 3'd4 || (state == 3'd3 && lives < ft_lives)) begin
                n_ft_lost = n_ft_lost + 1;
                if (!ft_freeze) begin
                    ft_bad = ft_bad + 1;
                    $display("ERROR %0t: a life was lost at a frame_tick without freeze", $time);
                end
            end else if (state == 3'd3 && ft_freeze) begin
                ft_bad = ft_bad + 1;
                $display("ERROR %0t: freeze at a frame_tick with no life lost", $time);
            end
        end
        ft_seen   = frame_tick && state == 3'd3;
        ft_freeze = freeze;
        ft_lives  = lives;
    end
    integer n_respawn = 0, n_load = 0, n_eaten = 0, n_spawn = 0, n_spin = 0, n_tp = 0;
    // clock_mss always matches time_secs (it is registered: one clk behind)
    always @(negedge clk)
        if (!rst && mss !== mss_of(tsecs) && $time > 100) begin
            @(negedge clk);
            if (mss !== mss_of(tsecs)) begin
                $display("ERROR %0t: clock_mss %h for %0d s", $time, mss, tsecs); errors = errors + 1;
            end
        end

    reg [2:0] last_sound = 0;
    reg [3:0] e4_seen = 4'd0;
    always @(negedge clk) begin   // negedge: sample the 1-clk pulses safely
        e4_seen[e4_kind] = 1'b1;
        if (respawn) n_respawn = n_respawn + 1;
        if (load_level) n_load = n_load + 1;
        if (eaten != 0) n_eaten = n_eaten + 1;
        if (bspawn) n_spawn = n_spawn + 1;
        if (wheel_spin) n_spin = n_spin + 1;
        if (tp_go) n_tp = n_tp + 1;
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
    task press_pause;
        begin
            @(negedge clk); b_pause = 1;
            repeat (3) @(negedge clk); b_pause = 0;
            repeat (3) @(negedge clk);
        end
    endtask
    // from READY: play, pause, choose QUIT TO MENU
    task quit_to_menu;
        begin
            frames(6);
            press_pause; press_btn(2); press_btn(0);
        end
    endtask
    // from PLAYING (or READY): clear the level and wait for the next READY
    task clear_level;
        begin
            if (state == 2) frames(6);
            pellets_left = 0; frames(1);
            pellets_left = 100; frames(7);
        end
    endtask
    task pulse_pellet; begin @(negedge clk); eat_pellet = 1; @(negedge clk); eat_pellet = 0; repeat (2) @(negedge clk); end endtask
    task pulse_power;  begin @(negedge clk); eat_power  = 1; @(negedge clk); eat_power  = 0; repeat (2) @(negedge clk); end endtask
    task pulse_bonus(input integer pts);
        begin @(negedge clk); b_eaten = 1; b_pts = pts; @(negedge clk); b_eaten = 0; repeat (3) @(negedge clk); end
    endtask
    // put every enemy far away, then enemy e at (x, y)
    task place(input integer e, input integer x, input integer y);
        integer i;
        begin
            for (i = 0; i < 5; i = i + 1) begin ex_all[10*i +: 10] = 0; ey_all[9*i +: 9] = 0; end
            ex_all[10*e +: 10] = x; ey_all[9*e +: 9] = y;
        end
    endtask

    // SUPER SPECIAL: from the wheel (READY), spin, stop on slice k, start, play
    task wheel_pick(input integer k);
        begin
            press_btn(0);
            frames(2);
            @(negedge clk); w_slice = k; w_done = 1;
            @(negedge clk); w_done = 0;
            press_btn(0);
            frames(6);
        end
    endtask
    // power-up eaten at spot sp (0 TL, 1 TR, 2 BL, 3 BR)
    task power_at(input integer sp);
        begin
            eat_addr = {(sp >= 2) ? 5'd19 : 5'd3, (sp % 2) ? 6'd26 : 6'd1};
            pulse_power;
        end
    endtask
    // what runs now: 0 NORMAL, 1 MAX MUNCH, 2 ICE, 3 PORTAL wait, 4 nothing
    function integer running(input dummy);
        running = dut.pt_busy ? 3 : (dut.fright_timer != 0) ? dut.fx : 4;
    endfunction
    // Munch's position on spot sp
    task munch_at(input integer sp);
        begin
            plx = (sp % 2) ? 416 : 16;
            ply = (sp >= 2) ? 304 : 48;
        end
    endtask

    integer m, toggles, t0, f, r, k, sp, n_dead_q;
    integer cnt [0:4];
    reg last_mode;
    initial begin
        place(0, 0, 0);
        repeat (3) @(posedge clk);
        rst = 1'b0;
        repeat (3) @(posedge clk);

        // ---- menus ----
        check(state == 0 && freeze, "starts in the mode menu, frozen");
        press_btn(2); check(menu_sel == 1 && last_sound == 7, "down -> XL");
        press_btn(2); press_btn(2); press_btn(2);
        check(menu_sel == 4, "down x3 -> SUPER SPECIAL");
        press_btn(2); check(menu_sel == 0, "down wraps to STANDARD");
        press_btn(1); check(menu_sel == 4, "up wraps to SUPER SPECIAL");
        press_btn(2);
        press_btn(0); check(state == 1 && game_mode == 0, "center -> difficulty menu");
        check(menu_sel == 1, "difficulty cursor starts on NORMAL");
        press_btn(3);  check(state == 0 && menu_sel == 0, "left -> back to mode menu");
        press_btn(0); check(state == 1, "difficulty menu again");
        press_btn(2);  check(menu_sel == 2, "down -> HARDCORE");
        press_btn(2);  check(menu_sel == 3, "down -> IMPOSSIBLE");
        press_btn(2);  check(menu_sel == 0, "down wraps to EASY");
        press_btn(2);  check(menu_sel == 1, "down -> NORMAL");
        press_btn(0);
        check(state == 2 && difficulty == 1 && maze_sel == 0, "center -> READY, NORMAL, standard maze");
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
        check(power_left == 12 || power_left == 11, "power_left follows the frightened time");
        // eat frightened enemy 2
        place(2, plx + 5, ply - 3); scared = 5'b11111;
        frames(1);
        check(score == 280 && n_eaten == 1 && last_sound == 3, "frightened enemy eaten = +200");
        place(0, 0, 0);
        frames(14);
        check(mode != 2, "frightened time over");
        scared = 5'b00000;
        check(!xl, "STANDARD: xl off");
        place(4, plx, ply); frames(2);
        check(state == 3, "STANDARD: enemy 4 is not in play");
        place(0, 0, 0);

        // ---- pause ----
        pulse_power;                                   // frightened timer running
        m = score;
        press_pause;
        check(state == 7 && freeze && menu_sel == 0 && last_sound == 7, "Esc -> PAUSED, cursor on RESUME");
        pulse_pellet;
        check(score == m + 10, "a pellet eaten just after Esc still scores");
        toggles = dut.fright_timer;
        frames(20);
        check(state == 7 && dut.fright_timer == toggles, "paused: frightened timer stopped");
        place(1, plx, ply); frames(2);
        check(state == 7, "paused: touching an enemy does nothing");
        place(0, 0, 0);
        press_btn(2); check(menu_sel == 1, "down -> QUIT TO MENU");
        press_btn(1); check(menu_sel == 0, "up -> RESUME");
        press_btn(0); check(state == 3 && !freeze, "RESUME -> PLAYING");
        press_pause; check(state == 7, "paused again");
        press_pause; check(state == 3, "Esc resumes");
        frames(14);                                    // let the frightened time run out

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
        press_pause; check(state == 2, "Esc does nothing outside PLAYING");
        frames(6);
        press_pause; press_btn(2); press_btn(0);
        check(state == 0 && menu_sel == 0, "QUIT TO MENU -> mode menu");

        // ---- difficulties (STANDARD) ----
        press_btn(0); press_btn(1); press_btn(0);                  // EASY
        check(state == 2 && difficulty == 0 && lives == 5, "EASY: 5 lives");
        repeat (3) @(posedge clk);
        check(maze_sel == 1, "EASY: maze slot 1 (6 power-ups)");
        check(dut.fright_len == 12, "EASY: normal frightened time");
        quit_to_menu;
        press_btn(0); check(menu_sel == 0, "difficulty menu remembers EASY");
        press_btn(2); press_btn(2); press_btn(0);                  // HARDCORE
        check(state == 2 && difficulty == 2 && lives == 1, "HARDCORE: 1 life");
        repeat (3) @(posedge clk);
        check(maze_sel == 0, "HARDCORE: standard maze");
        check(dut.fright_len == 6, "HARDCORE: frightened time cut");
        quit_to_menu;
        press_btn(0); press_btn(2); press_btn(0);                  // IMPOSSIBLE
        check(state == 2 && difficulty == 3 && lives == 1, "IMPOSSIBLE: 1 life");
        repeat (3) @(posedge clk);
        check(maze_sel == 2, "IMPOSSIBLE: maze slot 2 (no power-ups)");
        // hardcore frightened time on later levels: 6 - 2 per level, at least 2
        quit_to_menu;
        press_btn(0); press_btn(1); press_btn(0);                  // HARDCORE again
        clear_level; clear_level;
        repeat (3) @(posedge clk);
        check(level == 3 && dut.fright_len == 2, "HARDCORE level 3: frightened time at its minimum");

        // ---- XL ----
        quit_to_menu;
        press_btn(2); press_btn(0);
        check(state == 1 && game_mode == 1 && menu_sel == 2, "XL -> difficulty menu, cursor on last (HARDCORE)");
        press_btn(1); press_btn(0);                                // NORMAL
        repeat (3) @(posedge clk);
        check(state == 2 && difficulty == 1 && lives == 3 && maze_sel == 3 && xl, "XL NORMAL: slot 3, xl");
        // XL collisions: enemy 4 counts, the tunnel wraps at 624
        frames(6); check(state == 3, "XL playing");
        place(4, plx + 4, ply - 4); frames(1);
        check(state == 4, "XL: enemy 4 is deadly");
        place(0, 0, 0); frames(5); frames(6);
        check(state == 3 && lives == 2, "XL: back to PLAYING, one life lost");
        plx = 2; ply = 13 * 16;
        place(1, 445, 13 * 16 + 2); frames(2);
        check(state == 3, "XL: no wrap at 448");
        place(1, 620, 13 * 16 + 2); frames(1);
        check(state == 4, "XL: touch across the 624 tunnel edge -> DYING");
        plx = 13 * 16; ply = 21 * 16; place(0, 0, 0);
        frames(5);
        quit_to_menu;
        check(menu_sel == 1, "menu cursor back on XL");
        press_btn(0); press_btn(1); press_btn(0);                  // EASY
        repeat (3) @(posedge clk);
        check(lives == 5 && maze_sel == 4, "XL EASY: 5 lives, slot 4");
        quit_to_menu;
        press_btn(0); press_btn(1); press_btn(0);                  // EASY, up wraps to IMPOSSIBLE
        repeat (3) @(posedge clk);
        check(lives == 1 && maze_sel == 5, "XL IMPOSSIBLE: 1 life, slot 5");

        // ---- modes without a difficulty menu ----
        quit_to_menu;
        press_btn(2); press_btn(0);                                // TIMED
        repeat (3) @(posedge clk);
        check(state == 2 && game_mode == 2 && difficulty == 1 && lives == 3 && maze_sel == 0,
              "TIMED starts at once: NORMAL, 3 lives, standard maze");
        check(timed && !won && tsecs == 240 && mss == 12'h400, "TIMED: clock 4:00");
        frames(4); check(tsecs == 240, "TIMED: clock still in READY");
        frames(2); check(state == 3, "TIMED playing");
        frames(20);
        check(tsecs >= 229 && tsecs <= 231, "TIMED: 20 frames = 10 s");
        // power-up: clock frozen
        pulse_power; t0 = tsecs; frames(8);
        check(mode == 2 && tsecs == t0, "TIMED: clock frozen during a power-up");
        // eating enemies: +10 s each, capped at 4:30
        place(2, plx, ply); scared = 5'b11111; frames(1);
        check(tsecs == t0 + 10 && n_eaten >= 1, "TIMED: enemy eaten = +10 s");
        pulse_power; frames(4);                        // a fresh power-up, keep eating
        @(negedge clk);                                // clock_mss is one clk behind
        check(tsecs == 270 && mss == 12'h430, "TIMED: capped at start + 30 s (4:30)");
        place(0, 0, 0); scared = 5'b00000; frames(12);
        check(mode != 2, "TIMED: power-up over");
        // time-out: a life, a full clock, nobody respawns, still playing
        t0 = n_respawn; m = n_load;
        f = 0;
        while (lives == 3 && f < 700) begin frames(1); f = f + 1; end
        check(lives == 2 && state == 3 && tsecs == 240 && last_sound == 4, "TIMED: time-out = life lost, clock refilled");
        check(n_respawn == t0 && n_load == m, "TIMED: time-out does not respawn or reload");
        // caught: life lost as usual, clock kept
        frames(10); t0 = tsecs;
        place(1, plx, ply); frames(1);
        check(state == 4, "TIMED: caught -> DYING");
        place(0, 0, 0); frames(5);
        check(state == 2 && lives == 1 && tsecs == t0, "TIMED: caught, clock not reset");
        // levels: 30 s less each, level 8 cleared = YOU WIN
        clear_level; repeat (3) @(posedge clk);
        check(level == 2 && tsecs == 210 && mss == 12'h330, "TIMED level 2: 3:30");
        for (f = 3; f <= 8; f = f + 1) clear_level;
        repeat (3) @(posedge clk);
        check(level == 8 && tsecs == 30 && mss == 12'h030 && !won, "TIMED level 8: 0:30");
        frames(6); pellets_left = 0; frames(1); pellets_left = 100; frames(7);
        check(state == 6 && won && level == 8, "TIMED: level 8 cleared = GAME OVER won (YOU WIN)");
        press_btn(0);
        check(state == 0 && menu_sel == 2, "YOU WIN -> menu");
        // time-out on the last life = GAME OVER
        press_btn(0); frames(6);
        check(state == 3 && !won && tsecs == 240 && lives == 3, "TIMED again");
        place(1, plx, ply); frames(1); place(0, 0, 0); frames(5); frames(6);
        place(1, plx, ply); frames(1); place(0, 0, 0); frames(5); frames(6);
        check(lives == 1 && state == 3, "TIMED: down to the last life");
        f = 0;
        while (state == 3 && f < 700) begin frames(1); f = f + 1; end
        check(state == 4, "TIMED: last-life time-out -> DYING");
        frames(5);
        check(state == 6 && !won && lives == 0, "TIMED: last-life time-out -> GAME OVER");
        press_btn(0);
        check(state == 0 && menu_sel == 2, "GAME OVER -> menu");
        // the clock only runs in TIMED
        press_btn(1); press_btn(1); press_btn(0); press_btn(0);    // STANDARD NORMAL
        frames(6); t0 = tsecs; frames(10);
        check(!timed && tsecs == t0, "STANDARD: no clock");
        quit_to_menu; press_btn(2); press_btn(2);                  // back to TIMED line
        check(state == 0 && menu_sel == 2, "menu on TIMED");
        press_btn(2); press_btn(0);                                // MRS. MUNCH
        repeat (3) @(posedge clk);
        check(state == 2 && game_mode == 3 && lives == 3 && maze_sel == 6, "MRS. MUNCH: maze A");
        frames(6); clear_level;
        repeat (3) @(posedge clk); check(level == 2 && maze_sel == 6, "MRS level 2: maze A");
        clear_level; repeat (3) @(posedge clk); check(maze_sel == 7, "MRS level 3: maze B");
        clear_level; clear_level; repeat (3) @(posedge clk); check(maze_sel == 8, "MRS level 5: maze C");
        clear_level; clear_level; repeat (3) @(posedge clk); check(maze_sel == 9, "MRS level 7: maze D");
        clear_level; clear_level; repeat (3) @(posedge clk); check(maze_sel == 6, "MRS level 9: maze A again");
        check(mrs && tun_a == 3 && tun_b == 23, "MRS maze A: tunnel rows 3 and 23");
        clear_level; clear_level; repeat (3) @(posedge clk);
        check(maze_sel == 7 && tun_a == 8 && tun_b == 18, "MRS maze B: tunnel rows 8 and 18");
        clear_level; clear_level; repeat (3) @(posedge clk);
        check(maze_sel == 8 && tun_a == 2 && tun_b == 19, "MRS maze C: tunnel rows 2 and 19");
        clear_level; clear_level; repeat (3) @(posedge clk);
        check(maze_sel == 9 && tun_a == 6 && tun_b == 20, "MRS maze D: tunnel rows 6 and 20");

        // ---- MRS. MUNCH rules, on a new game ----
        quit_to_menu;
        press_btn(0);                                              // cursor still on MRS. MUNCH
        repeat (3) @(posedge clk);
        check(state == 2 && game_mode == 3 && level == 1 && lives == 3 && score == 0, "MRS new game");
        check(first_scatter && mode == 0, "MRS: first scatter of the level");
        frames(6); check(state == 3, "MRS playing");
        f = 0;
        while (mode == 0 && f < 20) begin frames(1); f = f + 1; end
        check(mode == 1 && !first_scatter, "MRS: first_scatter ends with the first chase");
        while (mode == 1 && f < 60) begin frames(1); f = f + 1; end
        check(mode == 0 && !first_scatter, "MRS: second scatter is not the first");
        // caught: READY again in scatter, still not the first scatter
        plx = 13 * 16; ply = 21 * 16;
        place(1, plx, ply); frames(1); place(0, 0, 0); frames(5);
        check(state == 2 && lives == 2 && mode == 0 && !first_scatter, "MRS: life lost, no first scatter again");
        frames(6);
        // bonus item requests after the 64th and 176th pellet
        n_spawn = 0;
        for (f = 1; f <= 63; f = f + 1) pulse_pellet;
        check(n_spawn == 0, "MRS: no bonus item before 64 pellets");
        pulse_power;                                               // the 64th (a power pellet counts)
        check(n_spawn == 1, "MRS: bonus item at the 64th pellet");
        for (f = 65; f <= 175; f = f + 1) pulse_pellet;
        check(n_spawn == 1, "MRS: no second item before 176");
        pulse_pellet;
        check(n_spawn == 2, "MRS: bonus item at the 176th pellet");
        for (f = 177; f <= 260; f = f + 1) pulse_pellet;
        check(n_spawn == 2, "MRS: only two items per level");
        // bonus points; one extra life at 10,000
        m = score;
        pulse_bonus(5000);
        check(score == m + 5000 && last_sound == 3, "MRS: bonus item +5000, sound 3");
        check(lives == 2, "MRS: no extra life below 10,000");
        pulse_bonus(5000); repeat (3) @(posedge clk);
        check(score >= 10000 && lives == 3 && last_sound == 6, "MRS: extra life at 10,000");
        pulse_bonus(5000); pulse_bonus(5000); repeat (3) @(posedge clk);
        check(score >= 20000 && lives == 3, "MRS: only one extra life");
        // next level: pellet count restarts, first scatter again
        clear_level; repeat (3) @(posedge clk);
        check(level == 2 && first_scatter, "MRS level 2: first scatter again");
        frames(6); n_spawn = 0;
        for (f = 1; f <= 64; f = f + 1) pulse_pellet;
        check(n_spawn == 1, "MRS level 2: pellet count restarted (item at 64)");
        quit_to_menu;
        press_btn(2); press_btn(0);                                // SUPER SPECIAL
        repeat (3) @(posedge clk);
        check(state == 2 && game_mode == 4 && lives == 3 && maze_sel == 0, "SUPER SPECIAL: standard maze");
        check(!mrs && tun_a == 13 && tun_b == 13 && !first_scatter, "SUPER SPECIAL: no MRS rules, tunnel row 13");
        // ---- the wheel ----
        check(super_m && wheel_on && wheel_phase == 0, "SUPER: wheel up at the start");
        frames(10);
        check(state == 2 && wheel_on, "SUPER: READY waits for the wheel");
        n_spin = 0;
        press_btn(0);
        check(n_spin == 1 && wheel_phase == 1 && last_sound == 7, "SUPER: center spins the wheel");
        press_btn(0); frames(3);
        check(n_spin == 1 && wheel_phase == 1 && state == 2, "SUPER: center while spinning does nothing");
        @(negedge clk); w_slice = 0; w_done = 1;
        @(negedge clk); w_done = 0;
        check(wheel_phase == 2 && wheel_on, "SUPER: stopped, waits for center");
        frames(10);
        check(state == 2 && wheel_on, "SUPER: still waiting after the stop");
        press_btn(0);
        check(!wheel_on && pu_type == 0 && state == 2, "SUPER: center -> READY with the slice");
        frames(6);
        check(state == 3, "SUPER: READY -> PLAYING");
        n_spawn = 0;
        for (f = 1; f <= 70; f = f + 1) pulse_pellet;
        pulse_bonus(5000); pulse_bonus(5000); repeat (3) @(posedge clk);
        check(n_spawn == 0 && score >= 10000 && lives == 3, "other modes: no bonus items, no extra life");

        // ---- NORMAL slice ----
        place(0, 0, 0); plx = 13 * 16; ply = 21 * 16;
        power_at(0);
        check(mode == 2 && !max_munch && !ice && !p_hold, "SUPER NORMAL: frightened as usual");
        frames(14);
        // ---- MAX MUNCH ----
        clear_level;
        check(state == 2 && level == 2 && wheel_on && wheel_phase == 0, "SUPER: a new wheel after a level clear");
        wheel_pick(1);
        check(pu_type == 1 && state == 3, "SUPER: MAX MUNCH level");
        power_at(1);
        check(max_munch && mode != 2 && power_left == 10, "MAX MUNCH: on, not frightened, fright length");
        t0 = dut.phase_timer;
        place(0, plx, ply); frames(2);
        check(state == 3 && n_eaten == 0 + n_eaten && eaten == 0, "MAX MUNCH: enemy touch is harmless");
        check(dut.phase_timer != t0, "MAX MUNCH: scatter/chase timer keeps running");
        r = score; pulse_pellet;
        check(score == r + 10, "MAX MUNCH: an enemy's pellet scores 10");
        place(0, 0, 0); frames(12);
        check(!max_munch && power_left == 0, "MAX MUNCH: ends after fright length");
        // ---- MAGNETIC ICE ----
        clear_level; wheel_pick(2);
        check(pu_type == 2, "SUPER: ICE level");
        power_at(2);
        check(ice && !max_munch && mode != 2 && power_left == 300, "ICE: on for 5 s, not frightened");
        t0 = dut.phase_timer;
        place(1, plx, ply); frames(3);
        check(state == 3 && dut.phase_timer == t0, "ICE: harmless, scatter/chase paused");
        r = power_left;
        power_at(3);
        check(power_left == r + 300, "ICE: another power-up adds 5 s");
        for (f = 0; f < 6; f = f + 1) power_at(0);
        check(power_left == 2047, "ICE: +5 s stops at 2047 frames");
        place(0, 0, 0);
        // ---- PORTAL ----
        clear_level; wheel_pick(3);
        check(pu_type == 3 && portal_lvl, "SUPER: PORTAL level");
        r = score;
        power_at(0);
        check(running(0) == 4 && mode != 2, "PORTAL: a power-up pulse starts nothing");
        n_tp = 0;
        munch_at(0); repeat (3) @(negedge clk);
        check(p_hold && swirl_on && swirl_spot == 0, "PORTAL: Munch on a spot waits, swirl there");
        frames(13);
        check(p_hold && n_tp == 0, "PORTAL: still waiting before 15 frames");
        frames(3);
        check(!p_hold && n_tp == 1 && tp_spot == 3, "PORTAL: sent to the diagonal spot after 0.25 s");
        check(portal_open == 4'b0001 && aim_on && aim_spot == 0, "PORTAL: used spot open for enemies, aimed");
        munch_at(3); frames(3);
        check(!p_hold && n_tp == 1, "PORTAL: landing does not trigger it");
        plx = 414; repeat (3) @(negedge clk);
        munch_at(3); repeat (3) @(negedge clk);
        check(p_hold && swirl_spot == 3, "PORTAL: stepping off and back on triggers it");
        frames(16);
        check(n_tp == 2 && tp_spot == 0, "PORTAL: second jump back to spot 0");
        check(portal_open == 4'b1001 && aim_spot == 3, "PORTAL: both used spots open, aim at newest");
        munch_at(0); frames(42);
        check(portal_open == 4'b0000 && !aim_on, "PORTAL: spots close again after 3 s");
        plx = 13 * 16; ply = 21 * 16; frames(1);
        munch_at(1); repeat (3) @(negedge clk);
        check(p_hold, "PORTAL: waiting on spot 1");
        place(2, plx, ply); frames(2);
        check(state == 4 && !p_hold, "PORTAL: caught while waiting");
        place(0, 0, 0); plx = 13 * 16; ply = 21 * 16;
        frames(6);
        check(state == 2 && !wheel_on && pu_type == 3, "SUPER: no wheel after a lost life");
        frames(6);
        pellets_left = 4; frames(1);
        check(state == 5, "PORTAL: clears with the 4 portals left");
        pellets_left = 100; frames(7);
        // ---- COMBO ----
        for (k = 0; k < 5; k = k + 1) cnt[k] = 0;
        n_dead_q = 0;
        for (r = 0; r < 10; r = r + 1) begin
            wheel_pick(4);
            check(pu_type == 4 && state == 3, "SUPER: COMBO level");
            place(0, 0, 0); plx = 13 * 16; ply = 21 * 16;
            n_tp = 0;
            power_at(1);
            k = running(0);
            cnt[k] = cnt[k] + 1;
            check(k != 4, "COMBO: a power-up starts something");
            if (k == 3) check(swirl_spot == 1 && portal_open == 0, "COMBO: portal swirl at the eaten spot");
            f = power_left;
            power_at(2); power_at(3); power_at(0);
            check(dut.q_n == 3, "COMBO: power-ups eaten while one runs are queued");
            if (k == 2) check(power_left <= f, "COMBO: no +5 s for Ice");
            for (sp = 0; sp < 3; sp = sp + 1) cnt[dut.q_type[sp]] = cnt[dut.q_type[sp]] + 1;
            if (r == 0) begin
                // let the queue run: each starts in order, portals jump diagonally
                for (sp = 0; sp < 3; sp = sp + 1) begin
                    m = dut.q_type[0]; t0 = dut.q_spot[0];
                    while (running(0) != 4) frames(1);
                    frames(1);
                    check(running(0) == m, "COMBO: the queue starts the next one in order");
                    if (m == 3) begin
                        f = n_tp;
                        while (running(0) == 3) frames(1);
                        check(n_tp == f + 1 && tp_spot == 3 - t0 && portal_open == 0,
                              "COMBO: queued portal goes diagonal to where it was eaten");
                    end
                end
                check(dut.q_n == 0, "COMBO: queue empty at the end");
                while (running(0) != 4) frames(1);
            end else if (k == 0 || k == 3) begin
                // a lost life empties the queue
                place(0, plx, ply); frames(2);
                check(state == 4, "COMBO: caught (not harmless)");
                place(0, 0, 0); frames(6);
                check(dut.q_n == 0 && running(0) == 4, "COMBO: a lost life ends the queue");
                n_dead_q = n_dead_q + 1;
                frames(6);
            end
            quit_to_menu;
            press_btn(0);                                 // SUPER SPECIAL again
            repeat (3) @(posedge clk);
        end
        check(cnt[0] > 0 && cnt[1] > 0 && cnt[2] > 0 && cnt[3] > 0, "COMBO: all 4 types come up");
        check(n_dead_q > 0, "COMBO: the lost-life case was tested");
        $display("COMBO types seen: normal %0d, max %0d, ice %0d, portal %0d", cnt[0], cnt[1], cnt[2], cnt[3]);

        check(e4_seen[0] + e4_seen[1] + e4_seen[2] + e4_seen[3] >= 2, "e4_kind is redrawn (saw at least 2 values)");
        $display("e4_kind values seen: %b", e4_seen);

        $display("frame_ticks that lost a life: %0d, freeze wrong on %0d", n_ft_lost, ft_bad);
        check(n_ft_lost >= 5 && ft_bad == 0, "freeze exactly on the frame_ticks that lose a life");

        if (errors == 0) $display("tb_game_fsm: PASS");
        else             $display("tb_game_fsm: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
