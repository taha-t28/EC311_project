# Switches the project back to the maze-only bring-up design (maze_test_top,
# pellets on the LEDs). Run add_full_game.tcl to switch to the full game again.
set s [file normalize [file join [file dirname [info script]] .. pacman_EC311.srcs]]
foreach x [get_files -of_objects [get_filesets constrs_1]] {
    set_property is_enabled [expr {[file tail $x] eq "nexys_a7_vga.xdc"}] $x
}
set_property top maze_test_top [get_filesets sources_1]
update_compile_order -fileset sources_1
puts "Top = maze_test_top"
