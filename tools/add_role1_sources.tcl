# Adds the Role 1 (VGA + maze) files to the currently open Vivado project.
# Files are referenced in place (not copied), so edits in this repo show up in Vivado.
# In the Vivado Tcl Console:  source <path-to-repo>/tools/add_role1_sources.tcl
set s [file normalize [file join [file dirname [info script]] .. pacman_EC311.srcs]]

add_files -norecurse -fileset sources_1 [list \
    $s/sources_1/new/vga_sync.v \
    $s/sources_1/new/tile_map.v \
    $s/sources_1/new/maze_renderer.v \
    $s/sources_1/new/maze_test_top.v \
    $s/sources_1/new/mazes.mem ]
add_files -norecurse -fileset constrs_1 $s/constrs_1/new/nexys_a7_vga.xdc
add_files -norecurse -fileset sim_1 [list \
    $s/sim_1/new/tb_vga_sync.v \
    $s/sim_1/new/tb_tile_map.v \
    $s/sim_1/new/tb_frame_dump.v ]

set_property top maze_test_top [get_filesets sources_1]
set_property top tb_tile_map   [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1
puts "Role 1 sources added from $s. Top = maze_test_top, sim top = tb_tile_map"
