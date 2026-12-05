`timescale 1ns / 1ps
// tb_game: the whole game engine without video, with a fast frame_tick:
// tile_map + player_ctrl + enemy_ai + game_fsm wired as in top.v.
// The testbench picks STANDARD / NORMAL in the menus, then steers the player
// with random buttons until GAME OVER, and checks every frame:
//   * the player and the enemies never overlap a wall, the player never the door
//   * score = 10 x pellets + 50 x power pellets + 200 x enemies eaten
//   * lives only go down by one per death, game states follow the rules
// Then it restarts from the menu and checks the maze and score were reset.
module tb_game;
    reg clk = 1'b0, rst = 1'b1;
    always #5 clk = ~clk;

    reg [8:0] div = 0;
    always @(posedge clk) div <= div + 1;
    wire frame_tick = (div == 9'd511);

    reg b_start = 0, b_up = 0, b_down = 0, b_left = 0, b_right = 0;

    wire [9:0]  raddr_p, raddr_e, waddr, pellets_left;
    wire [1:0]  rdata_p, rdata_e, wdata;
    wire        we, load_level, freeze, respawn, eat_pellet, eat_power, anim;
    wire [1:0]  mode, lives, game_mode, difficulty, menu_sel, player_dir;
    wire [3:0]  enemy_eaten, enemy_frightened, level;
    wire [2:0]  game_state, sound_cmd;
    wire [15:0] score;
    wire [4:0]  enemy_speed;
    wire [8:0]  player_x, player_y;
    wire [35:0] ex_all, ey_all;

    tile_map u_tiles (
        .clk(clk), .rst(rst), .load_level(load_level), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr_r(10'd0), .rdata_r(), .raddr_p(raddr_p), .rdata_p(rdata_p),
        .raddr_e(raddr_e), .rdata_e(rdata_e), .pellets_left(pellets_left)
    );
    game_fsm #(.READY_FRAMES(20), .DYING_FRAMES(20), .CLEAR_FRAMES(20)) u_game (
        .clk(clk), .rst(rst), .frame_tick(frame_tick),
        .btn_start(b_start), .btn_up(b_up), .btn_down(b_down), .btn_left(b_left),
        .eat_pellet(eat_pellet), .eat_power(eat_power), .pellets_left(pellets_left),
        .player_x(player_x), .player_y(player_y), .enemy_x_all(ex_all), .enemy_y_all(ey_all),
        .enemy_frightened(enemy_frightened),
        .freeze(freeze), .respawn(respawn), .load_level(load_level),
        .mode(mode), .enemy_eaten(enemy_eaten), .game_state(game_state),
        .score(score), .lives(lives), .level(level), .sound_cmd(sound_cmd),
        .game_mode(game_mode), .difficulty(difficulty), .menu_sel(menu_sel),
        .enemy_speed(enemy_speed)
    );
    player_ctrl u_player (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .btn_up(b_up), .btn_down(b_down), .btn_left(b_left), .btn_right(b_right),
        .raddr_p(raddr_p), .rdata_p(rdata_p), .we(we), .waddr(waddr), .wdata(wdata),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir),
        .anim_frame(anim), .eat_pellet(eat_pellet), .eat_power(eat_power), .moving()
    );
    enemy_ai #(.N(4)) u_enemies (
        .clk(clk), .rst(rst), .frame_tick(frame_tick), .freeze(freeze), .respawn(respawn),
        .mode(mode), .enemy_eaten(enemy_eaten),
        .player_x(player_x), .player_y(player_y), .player_dir(player_dir), .speed(enemy_speed),
        .raddr_e(raddr_e), .rdata_e(rdata_e),
        .enemy_x_all(ex_all), .enemy_y_all(ey_all), .enemy_frightened(enemy_frightened)
    );

    integer errors = 0;
    function [1:0] tile(input integer r, input integer c);
        tile = u_tiles.ram[r * 32 + (c % 28)];
    endfunction
    function hits_wall(input integer x, input integer y, input door_too);
        integer r0, r1, c0, c1;
        begin
            r0 = y >> 4; r1 = (y + 15) >> 4; c0 = x >> 4; c1 = ((x + 15) >> 4) % 28;
            hits_wall = tile(r0, c0) == 1 || tile(r0, c1) == 1 || tile(r1, c0) == 1 || tile(r1, c1) == 1 ||
                        (door_too && ((r0 == 11 && (c0 == 13 || c0 == 14 || c1 == 13 || c1 == 14)) ||
                                      (r1 == 11 && (c0 == 13 || c0 == 14 || c1 == 13 || c1 == 14))));
        end
    endfunction

    // bookkeeping
    integer n_pellet = 0, n_power = 0, n_enemy = 0, deaths = 0, frames_played = 0, power_frames = 0;
    reg [1:0] last_lives = 2'd3;
    reg [2:0] last_state = 3'd0;
    reg [7:0] visited = 8'd0;
    integer i;
    always @(posedge clk) begin
        if (eat_pellet) n_pellet = n_pellet + 1;
        if (eat_power)  n_power  = n_power + 1;
        if (enemy_eaten != 0) n_enemy = n_enemy + 1;
        if (div == 9'd400 && !rst && !u_tiles.loading && game_state >= 3'd2) begin
            if (hits_wall(player_x, player_y, 1'b1)) begin
                $display("ERROR %0t: player in a wall x=%0d y=%0d", $time, player_x, player_y); errors = errors + 1;
            end
            for (i = 0; i < 4; i = i + 1)
                if (hits_wall(ex_all[9*i +: 9], ey_all[9*i +: 9], 1'b0)) begin
                    $display("ERROR %0t: enemy %0d in a wall", $time, i); errors = errors + 1;
                end
            if (score != 10 * n_pellet + 50 * n_power + 200 * n_enemy) begin
                $display("ERROR %0t: score %0d, expected %0d", $time, score, 10 * n_pellet + 50 * n_power + 200 * n_enemy);
                errors = errors + 1;
            end
            if (game_state == 3'd3) frames_played = frames_played + 1;
            if (mode == 2'd2) power_frames = power_frames + 1;
        end
        visited[game_state] <= 1'b1;
        if (lives != last_lives) begin
            if (lives != last_lives - 1 && !(lives == 3 && game_state == 2)) begin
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
        last_lives <= lives;
        last_state <= game_state;
    end

    task press_start;
        begin @(negedge clk); b_start = 1; repeat (4) @(negedge clk); b_start = 0; repeat (4) @(negedge clk); end
    endtask

    integer seed = 2026, f, d;
    initial begin
        repeat (4) @(posedge clk);
        rst = 1'b0;
        wait (!u_tiles.loading);
        press_start;                       // STANDARD
        press_start;                       // NORMAL -> READY
        if (game_state != 3'd2 || game_mode != 0 || difficulty != 0) begin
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

        if (errors == 0) $display("tb_game: PASS");
        else             $display("tb_game: FAIL, %0d errors", errors);
        $finish;
    end
endmodule
