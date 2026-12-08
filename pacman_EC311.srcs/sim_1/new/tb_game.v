`timescale 1ns / 1ps
// tb_game: the whole game engine without video, with a fast frame_tick:
// tile_map + player_ctrl + enemy_ai + game_fsm wired as in top.v.
// The testbench picks STANDARD / NORMAL in the menus, then steers the player
// with random buttons until GAME OVER, and checks every frame:
//   * the player and the enemies never overlap a wall, the player never the door
//   * score = 10 x pellets + 50 x power pellets + 200 x enemies eaten
//   * lives only go down by one per death, game states follow the rules
// Then it restarts from the menu and checks the maze and score were reset.
// Then it quits through the pause menu, starts XL / NORMAL (39-column maze,
// 5 enemies) and plays that to GAME OVER with the same checks, using the XL
// maze's width and door, and checks that the 5th enemy took part.
// Last, TIMED (4 frames per second here, so the clock also runs out): played
// to GAME OVER; lives are lost to enemies and to time-outs (3 in all), the
// clock never goes above its cap, and a time-out never moves anyone.
// Then MRS. MUNCH (bonus_item wired in as in top.v): played to GAME OVER on
// maze A; the score also counts the bonus items eaten, the item never sits
// in a wall, items come out only after 64 / 176 pellets (as many as were due),
// and enemies keep out of walls with the tunnel slowdown.
// Then SUPER SPECIAL (wheel.v and the shared tile write port wired in as in
// top.v): games are played to GAME OVER, spinning the real wheel before every
// level, until every one of the 5 slices has come up (at most 30 games). The
// score also counts the pellets enemies eat during Max Munch, a PORTAL level
// never eats a power-up, and the same wall / lives / state checks run.
// Last, steered SUPER games: Munch walks a fixed route from the start tile to
// the power-up at (19,1) on MAX MUNCH, MAGNETIC ICE and COMBO levels (new
// games until each has been done): Max Munch starts, enemies eat pellets
// during it (scored) and nobody dies; Ice freezes every enemy, the magnet
// clears the 5 x 5 square round Munch; Combo starts one of the four.
module tb_game;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [8:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 9'd511);

    reg b_start = 0, b_up = 0, b_down = 0, b_left = 0, b_right = 0, b_pause = 0;

    wire [10:0] raddr_p, raddr_e, waddr, waddr_p, waddr_e;
    wire [9:0]  pellets_left;
    wire [1:0]  rdata_p, rdata_e, wdata, wdata_p;
    wire        we_p, we_e, e_pellet;
    // tile_map's one write port, as in top.v
    wire        we = we_p | we_e;
    assign waddr = we_p ? waddr_p : waddr_e;
    assign wdata = we_p ? wdata_p : 2'd0;
    wire        super_m, wheel_on, wheel_spin, wheel_done, max_munch, ice, portal_lvl, p_hold, tp_go, aim_on;
    wire [1:0]  wheel_phase, tp_spot, aim_spot;
    wire [2:0]  wheel_slice, pu_type;
    wire [3:0]  portal_open;
    wire        load_level, freeze, respawn, eat_pellet, eat_power, anim;
    wire [1:0]  mode, difficulty, player_dir;
    wire [2:0]  lives, game_mode, menu_sel;
    wire [3:0]  maze_sel;
    wire [4:0]  enemy_eaten, enemy_frightened, enemy_on;
    wire [3:0]  level;
    wire        xl;
    wire [1:0]  e4_kind;
    wire        timed, won;
    wire [8:0]  tsecs;
    wire [2:0]  game_state, sound_cmd;
    wire [15:0] score;
    wire [4:0]  enemy_speed;
    wire [9:0]  player_x;
    wire [8:0]  player_y;
    wire [49:0] ex_all;
    wire [44:0] ey_all;
    wire        mrs, first_scatter, bonus_spawn, bonus_eaten, item_on;
    wire [4:0]  tun_a, tun_b;
    wire [12:0] bonus_points;
    wire [9:0]  item_x;
    wire [8:0]  item_y;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(load_level), .maze_sel(maze_sel), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(11'd0), .rdata_r(), .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left(pellets_left)
    );
    game_fsm #(.READY_FRAMES(20), .DYING_FRAMES(20), .CLEAR_FRAMES(20), .SEC_FRAMES(4)) u_game (
        .eat_addr(waddr_p), .wheel_done(wheel_done), .wheel_slice(wheel_slice),
        .super_m(super_m), .wheel_on(wheel_on), .wheel_phase(wheel_phase), .wheel_spin(wheel_spin),
        .pu_type(pu_type), .max_munch(max_munch), .ice(ice), .portal_lvl(portal_lvl),
        .p_hold(p_hold), .tp_go(tp_go), .tp_spot(tp_spot),
        .swirl_on(), .swirl_spot(), .swirl_phase(),
        .portal_open(portal_open), .aim_on(aim_on), .aim_spot(aim_spot),
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(b_start), .btn_up(b_up), .btn_down(b_down), .btn_left(b_left), .btn_pause(b_pause),
        .eat_pellet(eat_pellet | e_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(player_x), .player_y(player_y), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(enemy_frightened),
        .bonus_eaten(bonus_eaten), .bonus_points(bonus_points),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(enemy_eaten), .game_state(game_state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound_cmd),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(enemy_speed), .maze_sel(maze_sel), .power_left(),
        .xl(xl), .e4_kind(e4_kind),
        .timed(timed), .won(won), .time_secs(tsecs), .clock_mss(),
        .mrs(mrs), .bonus_spawn(bonus_spawn), .first_scatter(first_scatter),
        .tun_a(tun_a), .tun_b(tun_b)
    );
    bonus_item u_bonus (
        .clk(clk), .rst(rst), .en(mrs), .frame_tick(frame_tick), .freeze(freeze),
        .respawn(respawn), .load_level(load_level), .spawn(bonus_spawn), .level(level),
        .maze_sel(maze_sel), .tun_a(tun_a), .tun_b(tun_b), .player_x(player_x), .player_y(player_y),
        .active(item_on), .item_x(item_x), .item_y(item_y), .draw_y(), .kind(),
        .eaten(bonus_eaten), .points(bonus_points)
    );
    wheel u_wheel (
        .clk(clk), .frame_tick(frame_tick), .spin(wheel_spin), .px(10'd0), .py(10'd0),
        .busy(), .done(wheel_done), .slice(wheel_slice), .pix_on(), .pix_rgb()
    );
    player_ctrl u_player (
        .no_power(portal_lvl), .hold(p_hold), .tp_go(tp_go), .tp_spot(tp_spot), .magnet(ice),
        .clk(clk), .rst(rst), .xl(xl), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .btn_up(b_up), .btn_down(b_down), .btn_left(b_left), .btn_right(b_right),
        .raddr_p(raddr_p), .rdata_p(rdata_p), .we(we_p), .waddr(waddr_p), .wdata(wdata_p),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .anim_frame(anim), .eat_pellet(eat_pellet), .eat_power(eat_power), .moving()
    );
    enemy_ai #(.N(5)) u_enemies (
        .max_munch(max_munch), .wr_busy(we_p), .portal_open(portal_open), .aim_on(aim_on),
        .aim_spot(aim_spot), .we_e(we_e), .waddr_e(waddr_e), .e_pellet(e_pellet),
        .clk(clk), .rst(rst), .xl(xl), .e4_kind(e4_kind), .frame_tick(frame_tick), .freeze(freeze | ice), .respawn(respawn),
        .mode(mode), .enemy_eaten(enemy_eaten),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir), .speed(enemy_speed),
        .mrs(mrs), .first_scatter(first_scatter), .tun_a(tun_a), .tun_b(tun_b),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(enemy_frightened),
        .enemy_on(enemy_on)
    );

    integer errors = 0;
    integer W;                      // maze columns: 28, or 39 in XL
    always @* W = xl ? 39 : 28;
    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 64 + (c % W)];
    endfunction
    function is_door(input integer r, input integer c);
        is_door = (r == 11) && (xl ? (c == 19) : (c == 13 || c == 14));
    endfunction
    function hits_wall(input integer x, input integer y, input door_too);
        integer r0, r1, c0, c1;
        begin
            r0 = y >> 4; r1 = (y + 15) >> 4; c0 = x >> 4; c1 = ((x + 15) >> 4) % W;
            hits_wall = tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1 ||
                        (door_too && (is_door(r0, c0) || is_door(r0, c1) || is_door(r1, c0) || is_door(r1, c1)));
        end
    endfunction

    // bookkeeping
    integer n_pellet = 0, n_power = 0, n_enemy = 0, deaths = 0, frames_played = 0, power_frames = 0;
    integer n_epel = 0, n_tp = 0, mm_frames = 0, ice_frames = 0, portal_power = 0, n_spins = 0;
    reg [4:0] seen_pu = 5'd0;
    integer n_bonus_pts = 0, n_bonus = 0, n_items = 0, n_spawns = 0, eaten_level = 0, due = 0, extra = 0;
    reg     last_item = 1'b0;
    reg [2:0] last_lives = 3'd3;
    reg [2:0] last_state = 3'd0;
    reg [7:0] visited = 8'd0;
    integer i, e4_moves = 0, timeouts = 0, min_secs = 999, max_secs = 0;
    reg [9:0] tx_before;
    reg [8:0] ty_before;
    reg [9:0] e4_last = 10'd0;
    always @(posedge clk) begin
        if (eat_pellet) n_pellet = n_pellet + 1;
        // eating only while PLAYING (or PAUSED: a frame started just before Esc);
        // a lost life freezes everyone on that frame_tick, so nothing is eaten then
        if ((eat_pellet || eat_power || e_pellet) && game_state != 3'd3 && game_state != 3'd7) begin
            $display("ERROR %0t: eaten in game_state %0d", $time, game_state); errors = errors + 1;
        end
        if (e_pellet) n_epel = n_epel + 1;
        if (tp_go) n_tp = n_tp + 1;
        if (wheel_spin) n_spins = n_spins + 1;
        if (eat_power && portal_lvl) begin
            $display("ERROR %0t: a PORTAL level ate a power-up", $time); errors = errors + 1;
        end
        if (we_p && we_e) begin $display("ERROR %0t: two writes at once", $time); errors = errors + 1; end
        if (eat_power)  n_power  = n_power + 1;
        if (enemy_eaten != 0) n_enemy = n_enemy + 1;
        if (bonus_eaten) begin n_bonus = n_bonus + 1; n_bonus_pts = n_bonus_pts + bonus_points; end
        if (bonus_spawn) n_spawns = n_spawns + 1;
        if (item_on && !last_item) n_items = n_items + 1;
        last_item = item_on;
        // pellets eaten this level, and how many items that makes due
        if (load_level) eaten_level = 0;
        if (eat_pellet || eat_power) begin
            eaten_level = eaten_level + 1;
            if (mrs && (eaten_level == 64 || eaten_level == 176)) due = due + 1;
        end
        if (item_on && !u_tiles.loading && hits_wall(item_x, item_y, 1'b1)) begin
            $display("ERROR %0t: bonus item in a wall x=%0d y=%0d", $time, item_x, item_y); errors = errors + 1;
        end
        if (div == 9'd400 && !rst && !u_tiles.loading && game_state >= 3'd2) begin
            if (hits_wall(player_x, player_y, 1'b1)) begin
                $display("ERROR %0t: player in a wall x=%0d y=%0d", $time, player_x, player_y); errors = errors + 1;
            end
            if (player_x > 16 * W - 1) begin
                $display("ERROR %0t: player x=%0d outside the maze", $time, player_x); errors = errors + 1;
            end
            for (i = 0; i < 5; i = i + 1)
                if (enemy_on[i] && (hits_wall(ex_all[10*i +: 10], ey_all[9*i +: 9], 1'b0) ||
                                    ex_all[10*i +: 10] > 16 * W - 1)) begin
                    $display("ERROR %0t: enemy %0d in a wall", $time, i); errors = errors + 1;
                end
            if (enemy_on[4] != xl) begin
                $display("ERROR %0t: enemy_on[4] = %b in mode %0d", $time, enemy_on[4], game_mode); errors = errors + 1;
            end
            if (game_state == 3'd3 && ex_all[49:40] != e4_last) e4_moves = e4_moves + 1;
            e4_last = ex_all[49:40];
            if (max_munch) mm_frames = mm_frames + 1;
            if (ice) ice_frames = ice_frames + 1;
            if (score != 10 * (n_pellet + n_epel) + 50 * n_power + 200 * n_enemy + n_bonus_pts) begin
                $display("ERROR %0t: score %0d, expected %0d", $time, score,
                         10 * (n_pellet + n_epel) + 50 * n_power + 200 * n_enemy + n_bonus_pts);
                errors = errors + 1;
            end
            if (game_state == 3'd3) frames_played = frames_played + 1;
            if (mode == 2'd2) power_frames = power_frames + 1;
        end
        visited[game_state] <= 1'b1;
        if (lives != last_lives) begin
            if (mrs && lives == last_lives + 1 && score >= 10000 && extra == 0)
                extra = 1;                                   // MRS. MUNCH extra life
            else if (lives != last_lives - 1 && !(lives == 3 && game_state == 2)) begin
                $display("ERROR %0t: lives went %0d -> %0d", $time, last_lives, lives); errors = errors + 1;
            end
            if (lives == last_lives - 1) deaths = deaths + 1;
        end
        if (game_state != last_state) begin
            case (game_state)
                3'd4: if (last_state != 3'd3) begin $display("ERROR: DYING not from PLAYING"); errors = errors + 1; end
                3'd6: if (last_state != 3'd4) begin $display("ERROR: GAME OVER not from DYING"); errors = errors + 1; end
                3'd3: if (last_state != 3'd2) begin $display("ERROR: PLAYING not from READY"); errors = errors + 1; end
            endcase
        end
        // TIMED: the clock's range, and a time-out moves nobody
        if (timed && game_state == 3'd3) begin
            if (tsecs < min_secs) min_secs = tsecs;
            if (tsecs > max_secs) max_secs = tsecs;
        end
        if (timed && lives == last_lives - 1 && game_state == 3'd3 && last_state == 3'd3) begin
            timeouts = timeouts + 1;
            if (respawn) begin $display("ERROR %0t: time-out respawned", $time); errors = errors + 1; end
        end
        last_lives <= lives;
        last_state <= game_state;
    end

    // steer in direction d (0 up, 1 down, 2 left, 3 right) until x (isx) or
    // y equals v, or 400 frames, or play stops
    task walk(input integer d, input integer isx, input integer v);
        integer t;
        begin
            {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
            t = 0;
            while (t < 400 && (isx ? player_x != v : player_y != v) && game_state == 3'd3) begin
                @(posedge clk);
                if (frame_tick) t = t + 1;
            end
        end
    endtask
    task quit_game;                    // from READY / PLAYING / DYING to the menu
        begin
            {b_up, b_down, b_left, b_right} = 4'b0000;
            while (game_state != 3'd3 && game_state != 3'd6) @(posedge frame_tick);
            if (game_state == 3'd3) begin
                @(negedge clk); b_pause = 1; repeat (4) @(negedge clk); b_pause = 0; repeat (4) @(negedge clk);
                @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
            end
            press_start;
        end
    endtask

    task press_start;
        begin @(negedge clk); b_start = 1; repeat (4) @(negedge clk); b_start = 0; repeat (4) @(negedge clk); end
    endtask

    integer seed = 2026, f, d, g, k, d0, p0, r, c, left_sq;
    reg [2:0]  done_pu;
    reg [49:0] snap;
    reg [44:0] snap_y;
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        press_start;                       // STANDARD
        press_start;                       // NORMAL -> READY
        if (game_state != 3'd2 || game_mode != 0 || difficulty != 1) begin
            $display("ERROR: menus did not start a STANDARD / NORMAL game"); errors = errors + 1;
        end

        // random steering until GAME OVER
        f = 0;
        while (game_state != 3'd6 && f < 60000) begin
            if (($random(seed) & 31) == 0) begin
                d = $random(seed) & 3;
                {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
            end else if (($random(seed) & 3) == 0)
                {b_up, b_down, b_left, b_right} = 4'b0000;
            @(posedge frame_tick);
            f = f + 1;
        end
        {b_up, b_down, b_left, b_right} = 4'b0000;
        $display("game over after %0d frames (%0d playing): score %0d = %0d pellets, %0d power, %0d enemies; %0d deaths; %0d frightened frames",
                 f, frames_played, score, n_pellet, n_power, n_enemy, deaths, power_frames);
        if (game_state != 3'd6) begin $display("ERROR: never reached GAME OVER"); errors = errors + 1; end
        if (deaths != 3) begin $display("ERROR: expected 3 deaths, saw %0d", deaths); errors = errors + 1; end
        if (visited[6:2] != 5'b10111) begin
            $display("ERROR: states visited %b (expected READY, PLAYING, DYING, GAME OVER)", visited); errors = errors + 1;
        end

        // restart
        repeat (2) @(posedge frame_tick);
        press_start;
        if (game_state != 3'd0) begin $display("ERROR: GAME OVER -> menu"); errors = errors + 1; end
        n_pellet = 0; n_power = 0; n_enemy = 0;
        press_start; press_start;
        wait (!u_tiles.loading);
        repeat (2) @(posedge clk);
        $display("restart: state %0d score %0d lives %0d pellets_left %0d", game_state, score, lives, pellets_left);
        if (game_state != 3'd2 || score != 0 || lives != 3 || pellets_left != 270) begin
            $display("ERROR: restart did not reset the game"); errors = errors + 1;
        end
        repeat (30) @(posedge frame_tick);
        if (game_state != 3'd3) begin $display("ERROR: not playing after restart"); errors = errors + 1; end
        if (e4_moves != 0) begin $display("ERROR: enemy 4 moved in STANDARD (%0d frames)", e4_moves); errors = errors + 1; end

        // ---- XL: quit through the pause menu, choose XL / NORMAL ----
        @(negedge clk); b_pause = 1; repeat (4) @(negedge clk); b_pause = 0; repeat (4) @(negedge clk);
        @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
        press_start;                       // QUIT TO MENU
        if (game_state != 3'd0 || menu_sel != 0) begin $display("ERROR: did not quit to the menu"); errors = errors + 1; end
        @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
        press_start;                       // XL -> difficulty menu
        if (game_state != 3'd1 || menu_sel != 1) begin $display("ERROR: XL did not open the difficulty menu on NORMAL"); errors = errors + 1; end
        n_pellet = 0; n_power = 0; n_enemy = 0; deaths = 0; frames_played = 0; power_frames = 0;
        e4_moves = 0; visited = 8'd0;
        press_start;                       // NORMAL -> READY
        wait (!u_tiles.loading);
        repeat (2) @(posedge clk);
        $display("XL start: state %0d xl %0d maze_sel %0d e4_kind %0d lives %0d pellets_left %0d player row %0d col %0d",
                 game_state, xl, maze_sel, e4_kind, lives, pellets_left, player_y >> 4, player_x >> 4);
        if (game_state != 3'd2 || !xl || maze_sel != 3 || lives != 3 || pellets_left != 356 || score != 0 ||
            player_x != 19 * 16 || player_y != 21 * 16) begin
            $display("ERROR: XL / NORMAL did not start correctly"); errors = errors + 1;
        end

        f = 0;
        while (game_state != 3'd6 && f < 80000) begin
            if (($random(seed) & 31) == 0) begin
                d = $random(seed) & 3;
                {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
            end else if (($random(seed) & 3) == 0)
                {b_up, b_down, b_left, b_right} = 4'b0000;
            @(posedge frame_tick);
            f = f + 1;
        end
        {b_up, b_down, b_left, b_right} = 4'b0000;
        $display("XL game over after %0d frames (%0d playing): score %0d = %0d pellets, %0d power, %0d enemies; %0d deaths; %0d frightened frames; enemy 4 moved on %0d frames",
                 f, frames_played, score, n_pellet, n_power, n_enemy, deaths, power_frames, e4_moves);
        if (game_state != 3'd6) begin $display("ERROR: XL never reached GAME OVER"); errors = errors + 1; end
        if (deaths != 3) begin $display("ERROR: XL expected 3 deaths, saw %0d", deaths); errors = errors + 1; end
        if (e4_moves < 50) begin $display("ERROR: XL enemy 4 hardly moved"); errors = errors + 1; end

        // ---- TIMED ----
        repeat (2) @(posedge frame_tick);
        press_start;                                   // GAME OVER -> menu (on XL)
        @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
        n_pellet = 0; n_power = 0; n_enemy = 0; deaths = 0; frames_played = 0; power_frames = 0;
        timeouts = 0; min_secs = 999; max_secs = 0;
        press_start;                                   // TIMED -> READY at once
        wait (!u_tiles.loading);
        repeat (2) @(posedge clk);
        $display("TIMED start: state %0d timed %0d maze_sel %0d lives %0d pellets_left %0d clock %0d s",
                 game_state, timed, maze_sel, lives, pellets_left, tsecs);
        if (game_state != 3'd2 || !timed || xl || maze_sel != 0 || lives != 3 || pellets_left != 270 || tsecs != 240) begin
            $display("ERROR: TIMED did not start correctly"); errors = errors + 1;
        end
        f = 0;
        while (game_state != 3'd6 && f < 80000) begin
            if (($random(seed) & 31) == 0) begin
                d = $random(seed) & 3;
                {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
            end else if (($random(seed) & 3) == 0)
                {b_up, b_down, b_left, b_right} = 4'b0000;
            @(posedge frame_tick);
            f = f + 1;
        end
        {b_up, b_down, b_left, b_right} = 4'b0000;
        $display("TIMED game over after %0d frames: %0d pellets, %0d power, %0d enemies; %0d lives lost (%0d to time-outs); clock %0d..%0d s",
                 f, n_pellet, n_power, n_enemy, deaths, timeouts, min_secs, max_secs);
        if (game_state != 3'd6 || won) begin $display("ERROR: TIMED never reached GAME OVER"); errors = errors + 1; end
        if (deaths != 3) begin $display("ERROR: TIMED expected 3 lives lost, saw %0d", deaths); errors = errors + 1; end
        if (max_secs > 270 || min_secs > 200) begin $display("ERROR: TIMED clock range"); errors = errors + 1; end

        // ---- MRS. MUNCH ----
        repeat (2) @(posedge frame_tick);
        press_start;                                   // GAME OVER -> menu (on TIMED)
        @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
        n_pellet = 0; n_power = 0; n_enemy = 0; deaths = 0; frames_played = 0; power_frames = 0;
        n_bonus = 0; n_bonus_pts = 0; n_items = 0; n_spawns = 0; due = 0; eaten_level = 0;
        press_start;                                   // MRS. MUNCH -> READY at once
        wait (!u_tiles.loading);
        repeat (2) @(posedge clk);
        $display("MRS start: state %0d mrs %0d maze_sel %0d tunnels %0d/%0d lives %0d pellets_left %0d",
                 game_state, mrs, maze_sel, tun_a, tun_b, lives, pellets_left);
        if (game_state != 3'd2 || !mrs || xl || timed || maze_sel != 6 || lives != 3 || pellets_left != 256 ||
            tun_a != 3 || tun_b != 23) begin
            $display("ERROR: MRS. MUNCH did not start correctly"); errors = errors + 1;
        end
        f = 0;
        while (game_state != 3'd6 && f < 80000) begin
            if (($random(seed) & 31) == 0) begin
                d = $random(seed) & 3;
                {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
            end else if (($random(seed) & 3) == 0)
                {b_up, b_down, b_left, b_right} = 4'b0000;
            @(posedge frame_tick);
            f = f + 1;
        end
        {b_up, b_down, b_left, b_right} = 4'b0000;
        $display("MRS game over after %0d frames (%0d playing): score %0d = %0d pellets, %0d power, %0d enemies, %0d items (%0d pts); %0d deaths; level %0d; items due %0d, requested %0d, came out %0d",
                 f, frames_played, score, n_pellet, n_power, n_enemy, n_bonus, n_bonus_pts, deaths, level,
                 due, n_spawns, n_items);
        if (game_state != 3'd6) begin $display("ERROR: MRS never reached GAME OVER"); errors = errors + 1; end
        if (deaths != 3 + extra) begin $display("ERROR: MRS expected %0d deaths, saw %0d", 3 + extra, deaths); errors = errors + 1; end
        if (n_spawns != due || n_items > due) begin $display("ERROR: MRS bonus items: due %0d, requested %0d, out %0d", due, n_spawns, n_items); errors = errors + 1; end
        if (due == 0) $display("note: MRS random play ate fewer than 64 pellets in a level; no item came out");

        // ---- SUPER SPECIAL: games until every slice has come up ----
        repeat (2) @(posedge frame_tick);
        press_start;                                   // GAME OVER -> menu (on MRS. MUNCH)
        @(negedge clk); b_down = 1; repeat (4) @(negedge clk); b_down = 0; repeat (4) @(negedge clk);
        for (g = 0; g < 30 && seen_pu != 5'b11111; g = g + 1) begin
            if (g > 0) begin
                repeat (2) @(posedge frame_tick);
                press_start;                           // GAME OVER -> menu (on SUPER)
            end
            n_pellet = 0; n_power = 0; n_enemy = 0; deaths = 0; frames_played = 0; power_frames = 0;
            n_bonus = 0; n_bonus_pts = 0; n_epel = 0; n_tp = 0; mm_frames = 0; ice_frames = 0;
            press_start;                               // SUPER SPECIAL -> the wheel
            wait (!u_tiles.loading);
            repeat (2) @(posedge clk);
            if (game_state != 3'd2 || !super_m || !wheel_on || maze_sel != 0 || lives != 3 || pellets_left != 270) begin
                $display("ERROR: SUPER SPECIAL did not start on the wheel"); errors = errors + 1;
            end
            f = 0;
            while (game_state != 3'd6 && f < 80000) begin
                if (wheel_on && wheel_phase == 2'd0) press_start;            // spin
                else if (wheel_on && wheel_phase == 2'd2) begin              // start the level
                    press_start;
                    seen_pu[pu_type] = 1'b1;
                    $display("SUPER game %0d level %0d: wheel gave %0d", g, level, pu_type);
                end
                if (($random(seed) & 31) == 0) begin
                    d = $random(seed) & 3;
                    {b_up, b_down, b_left, b_right} = 4'b1000 >> d;
                end else if (($random(seed) & 3) == 0)
                    {b_up, b_down, b_left, b_right} = 4'b0000;
                @(posedge frame_tick);
                f = f + 1;
            end
            {b_up, b_down, b_left, b_right} = 4'b0000;
            $display("SUPER game %0d over after %0d frames: score %0d = %0d pellets + %0d by enemies, %0d power, %0d enemies; %0d deaths; max munch %0d / ice %0d frames, %0d portal jumps",
                     g, f, score, n_pellet, n_epel, n_power, n_enemy, deaths, mm_frames, ice_frames, n_tp);
            if (game_state != 3'd6) begin $display("ERROR: SUPER never reached GAME OVER"); errors = errors + 1; end
            if (deaths != 3) begin $display("ERROR: SUPER expected 3 deaths, saw %0d", deaths); errors = errors + 1; end
        end
        $display("SUPER slices seen: %b over %0d games, %0d spins", seen_pu, g, n_spins);
        if (seen_pu != 5'b11111) begin $display("ERROR: not every wheel slice came up"); errors = errors + 1; end

        // ---- steered SUPER games: eat the power-up at (19,1) ----
        repeat (2) @(posedge frame_tick);
        press_start;                                   // GAME OVER -> menu (on SUPER)
        done_pu = 3'b000;
        for (g = 0; g < 30 && done_pu != 3'b111; g = g + 1) begin
            n_pellet = 0; n_power = 0; n_enemy = 0; n_bonus_pts = 0; n_epel = 0;
            press_start;                               // SUPER SPECIAL -> the wheel
            wait (!u_tiles.loading);
            press_start;                               // spin
            while (wheel_phase != 2'd2) @(posedge frame_tick);
            press_start;                               // start the level
            k = (pu_type == 3'd1) ? 0 : (pu_type == 3'd2) ? 1 : (pu_type == 3'd4) ? 2 : 3;
            if (k == 3 || done_pu[k]) begin quit_game; end
            else begin
                while (game_state != 3'd3) @(posedge frame_tick);
                d0 = deaths; n_epel = 0; p0 = n_power;
                walk(2, 1, 9 * 16);  walk(0, 0, 19 * 16); walk(2, 1, 6 * 16);
                walk(0, 0, 17 * 16); walk(2, 1, 16);      walk(1, 0, 19 * 16);
                repeat (3) @(posedge frame_tick);
                {b_up, b_down, b_left, b_right} = 4'b0000;
                if (n_power == p0 || deaths != d0 || game_state != 3'd3) begin
                    $display("SUPER steered game %0d (type %0d): did not reach the power-up (caught?)", g, pu_type);
                    quit_game;
                end else if (k == 0) begin
                    if (!max_munch) begin $display("ERROR: MAX MUNCH did not start"); errors = errors + 1; end
                    while (max_munch) @(posedge frame_tick);
                    $display("SUPER steered: MAX MUNCH, enemies ate %0d pellets, deaths during it %0d", n_epel, deaths - d0);
                    if (n_epel == 0) begin $display("ERROR: enemies ate nothing during MAX MUNCH"); errors = errors + 1; end
                    if (deaths != d0) begin $display("ERROR: died during MAX MUNCH"); errors = errors + 1; end
                    done_pu[0] = 1'b1;
                    quit_game;
                end else if (k == 1) begin
                    snap = ex_all; snap_y = ey_all;
                    left_sq = 0;
                    for (r = 17; r <= 21; r = r + 1)
                        for (c = 0; c <= 3; c = c + 1) if (u_tiles.ram[r * 64 + c][1]) left_sq = left_sq + 1;
                    repeat (60) @(posedge frame_tick);
                    if (!ice) begin $display("ERROR: ICE did not start / ended early"); errors = errors + 1; end
                    if (ex_all != snap || ey_all != snap_y) begin $display("ERROR: enemies moved during ICE"); errors = errors + 1; end
                    if (left_sq != 0) begin $display("ERROR: magnet left %0d pellets round (19,1)", left_sq); errors = errors + 1; end
                    while (ice) @(posedge frame_tick);
                    $display("SUPER steered: ICE ran, enemies frozen, magnet square clean, deaths during it %0d", deaths - d0);
                    if (deaths != d0) begin $display("ERROR: died during ICE"); errors = errors + 1; end
                    done_pu[1] = 1'b1;
                    quit_game;
                end else begin
                    $display("SUPER steered: COMBO started mode %0d max %0d ice %0d hold %0d",
                             mode, max_munch, ice, p_hold);
                    if (!(mode == 2'd2 || max_munch || ice || p_hold || n_tp > 0)) begin
                        $display("ERROR: COMBO power-up started nothing"); errors = errors + 1;
                    end
                    done_pu[2] = 1'b1;
                    quit_game;
                end
            end
        end
        if (done_pu != 3'b111) begin
            $display("ERROR: steered SUPER runs done only %b (max munch, ice, combo)", done_pu); errors = errors + 1;
        end

        if (errors == 0) $display("tb_game: PASS");
        else             $display("tb_game: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
