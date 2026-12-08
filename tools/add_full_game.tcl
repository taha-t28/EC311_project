# -----------------------------------------------------------------------------
# add_full_game.tcl  --  sets up the open Vivado project for the complete game (top.v)
#
# In the Vivado Tcl Console, with your project open:
#     source <path-to-repo>/tools/add_full_game.tcl
#
#  * adds every Role 1-5 module, the .mem ROM files and all testbenches
#  * makes top the top module and nexys_a7.xdc the only enabled pin file
#  * takes the earlier stand-alone versions (game_top, player, player_sprite,
#    seven_seg_display) out of the project; their files stay on disk
#  * turns off synthesis' automatic incremental checkpoint and removes the old
#    maze_test_top.dcp reference (that was the "maze_test_top" critical warning)
# -----------------------------------------------------------------------------
set s [file normalize [file join [file dirname [info script]] .. pacman_EC311.srcs]]

proc add_if_missing {fileset files} {
    foreach f $files {
        if {[llength [get_files -quiet -of_objects [get_filesets $fileset] $f]] == 0} {
            add_files -norecurse -fileset $fileset $f
        }
    }
}
proc remove_if_present {files} {
    foreach f $files {
        set obj [get_files -quiet $f]
        if {[llength $obj] > 0} { remove_files $obj }
    }
}

# ---- design sources ----
set src $s/sources_1/new
add_if_missing sources_1 [list \
    $src/vga_sync.v $src/tile_map.v $src/maze_renderer.v $src/maze_test_top.v \
    $src/debounce.v $src/player_ctrl.v $src/ps2_rx.v $src/kbd_keys.v \
    $src/lfsr.v $src/enemy_ai.v $src/powerup_flash.v $src/bonus_item.v $src/wheel.v \
    $src/sprite_engine.v $src/pixel_mixer.v $src/top.v \
    $src/game_fsm.v $src/bin2bcd.v $src/seven_seg.v $src/audio_pwm.v \
    $src/mazes.mem $src/item_paths.mem $src/sprite_player.mem $src/sprite_enemy.mem     $src/sprite_mrs.mem $src/sprite_item.mem $src/wheel_angle.mem $src/swirl.mem $src/font.mem $src/screens.mem ]

# ---- constraints: only nexys_a7.xdc is used ----
add_if_missing constrs_1 [list $s/constrs_1/new/nexys_a7.xdc]
foreach x [get_files -of_objects [get_filesets constrs_1]] {
    set_property is_enabled [expr {[file tail $x] eq "nexys_a7.xdc"}] $x
}
set_property target_constrs_file $s/constrs_1/new/nexys_a7.xdc [current_fileset -constrset]

# ---- testbenches ----
set tb $s/sim_1/new
add_if_missing sim_1 [list \
    $tb/tb_vga_sync.v $tb/tb_tile_map.v $tb/tb_frame_dump.v \
    $tb/tb_debounce.v $tb/tb_player_ctrl.v $tb/tb_ps2_rx.v $tb/tb_kbd_keys.v \
    $tb/tb_lfsr.v $tb/tb_enemy_ai.v $tb/tb_powerup_flash.v $tb/tb_bonus_item.v $tb/tb_wheel.v \
    $tb/tb_sprite_engine.v $tb/tb_pixel_mixer.v $tb/tb_top.v \
    $tb/tb_game_fsm.v $tb/tb_bin2bcd.v $tb/tb_seven_seg.v $tb/tb_audio_pwm.v \
    $tb/tb_game.v ]

# ---- earlier stand-alone versions: out of the project (files kept on disk) ----
remove_if_present [list \
    $src/maze.mem \
    $src/game_top.v $src/player.v $src/player_sprite.v $src/seven_seg_display.v \
    $s/constrs_1/new/nexys_a7_game.xdc $tb/tb_player.v ]

# ---- tops ----
set_property top top     [get_filesets sources_1]
set_property top tb_game [get_filesets sim_1]
set_property -name {xsim.simulate.runtime} -value {all} -objects [get_filesets sim_1]

# ---- no automatic incremental synthesis (stale maze_test_top.dcp) ----
set r [get_runs synth_1]
catch { set_property AUTO_INCREMENTAL_CHECKPOINT 0 $r }
catch { reset_property INCREMENTAL_CHECKPOINT $r }
foreach d [get_files -quiet -of_objects [get_filesets -quiet utils_1] *.dcp] {
    if {[string match *maze_test_top* $d]} { remove_files -fileset utils_1 $d }
}

update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Maze Muncher ready: top = top, constraints = nexys_a7.xdc, sim top = tb_game"
