# -----------------------------------------------------------------------------
# gen_assets.tcl  --  makes the ROM files for the sprites, the font and the
# on-screen text (Role 2). All art is original.
#
# Run it from the Vivado Tcl Console (or any tclsh):
#     source <path-to-repo>/tools/gen_assets.tcl
#
# Writes into pacman_EC311.srcs/sources_1/new/:
#   sprite_player.mem  2048 x 2 bits: {dir[1:0], frame, row[3:0], col[3:0]}
#   sprite_enemy.mem   1024 x 2 bits: {frightened, frame, row[3:0], col[3:0]}
#   font.mem            512 x 8 bits: {char[5:0], row[2:0]}, bit 7 = left pixel
#   screens.mem       16384 x 8 bits: {screen[2:0], text_row[4:0], text_col[5:0]}
#                                     each entry = {colour[1:0], char[5:0]}
#
# Sprite pixels: 0 = transparent, 1 = body, 2 = white detail, 3 = dark detail.
# The sprite files are written 16 values per line so the pictures can be read
# (and edited) straight from the .mem file.
# -----------------------------------------------------------------------------
set out_dir [file normalize [file join [file dirname [info script]] .. pacman_EC311.srcs sources_1 new]]

proc write_text {name text} {
    global out_dir
    set f [open [file join $out_dir $name] w]
    fconfigure $f -translation lf
    puts -nonewline $f $text
    close $f
    puts "wrote $name"
}

# ============================== sprites ======================================
# A sprite is a list of 16 rows, each a list of 16 pixel values.

# Player, "Munch": a rounded amber box with one eye and a chomping slot mouth.
# Drawn facing right; frame 0 = mouth open, frame 1 = mouth shut.
proc player_right {frame} {
    set img {}
    for {set y 0} {$y < 16} {incr y} {
        set row {}
        for {set x 0} {$x < 16} {incr x} {
            set dx [expr {abs($x - 7.5)}]
            set dy [expr {abs($y - 7.5)}]
            set v [expr {pow($dx,4) + pow($dy,4) <= pow(7.3,4) ? 1 : 0}]
            if {$v} {
                # eye: white 3x3 with a 2x2 pupil looking forward
                if {$x >= 7 && $x <= 9 && $y >= 3 && $y <= 5} { set v 2 }
                if {$x >= 8 && $x <= 9 && $y >= 4 && $y <= 5} { set v 3 }
                if {$frame == 0} {
                    # open slot mouth with little teeth
                    if {$x >= 9 && $y >= 8 && $y <= 11} { set v 0 }
                    if {$y == 8  && ($x == 10 || $x == 12 || $x == 14)} { set v 2 }
                    if {$y == 11 && ($x == 11 || $x == 13)} { set v 2 }
                } else {
                    if {$x >= 9 && $x <= 14 && $y == 10} { set v 3 }
                }
            }
            lappend row $v
        }
        lappend img $row
    }
    return $img
}

proc px_at {img x y} { return [lindex [lindex $img $y] $x] }

# rotate / mirror a right-facing sprite to face direction d
# (shared encoding: 0 up, 1 right, 2 down, 3 left)
proc orient {img d} {
    set res {}
    for {set y 0} {$y < 16} {incr y} {
        set row {}
        for {set x 0} {$x < 16} {incr x} {
            switch $d {
                0 { lappend row [px_at $img [expr {15 - $y}] $x] }
                1 { lappend row [px_at $img $x $y] }
                2 { lappend row [px_at $img $y [expr {15 - $x}]] }
                3 { lappend row [px_at $img [expr {15 - $x}] $y] }
            }
        }
        lappend res $row
    }
    return $res
}

# Enemy, "Spikey": a round urchin with eight spikes and one big eye.
# frame 0 / 1 turn the spikes by 22.5 degrees so it looks like it is rolling.
# Frightened: no big eye, two small eyes and a wobbly mouth instead.
proc enemy {frightened frame} {
    set pi 3.14159265
    set img {}
    for {set y 0} {$y < 16} {incr y} {
        set row {}
        for {set x 0} {$x < 16} {incr x} {
            set dx [expr {$x - 7.5}]
            set dy [expr {$y - 7.5}]
            set d  [expr {sqrt($dx*$dx + $dy*$dy)}]
            set v 0
            if {$d <= 5.0} {
                set v 1
            } elseif {$d <= 7.8} {
                set a [expr {atan2($dy, $dx) * 180.0 / $pi + 360.0}]
                set a [expr {fmod($a - ($frame ? 22.5 : 0.0), 45.0)}]
                set off [expr {($a < 22.5 ? $a : 45.0 - $a) * $pi / 180.0 * $d}]
                set half [expr {1.25 * (7.8 - $d) / 2.8 + 0.3}]
                if {$off <= $half} { set v 1 }
            }
            if {!$frightened} {
                set de [expr {sqrt(($x - 7.5)*($x - 7.5) + ($y - 7.0)*($y - 7.0))}]
                if {$de <= 2.7} { set v 2 }
                if {$x >= 7 && $x <= 8 && $y >= 6 && $y <= 7} { set v 3 }
            } else {
                if {($x == 5 || $x == 6 || $x == 9 || $x == 10) && $y == 6} { set v 2 }
                if {$x >= 4 && $x <= 11 && $y == 10 + ($x % 2)} { set v 2 }
            }
            lappend row $v
        }
        lappend img $row
    }
    return $img
}

proc sprite_text {img label} {
    set t "// $label\n"
    foreach row $img { append t "[join $row { }]\n" }
    return $t
}

proc ascii {img} {
    set t ""
    foreach row $img {
        foreach v $row { append t [string index ".#oX" $v] }
        append t "\n"
    }
    return $t
}

set dirname {up right down left}
set t "// Player sprite (Munch). Address = {dir\[1:0\], frame, row\[3:0\], col\[3:0\]}\n"
append t "// 0 transparent, 1 body (amber), 2 white, 3 dark. Generated by tools/gen_assets.tcl\n"
for {set d 0} {$d < 4} {incr d} {
    for {set f 0} {$f < 2} {incr f} {
        set img [orient [player_right $f] $d]
        append t [sprite_text $img "dir $d ([lindex $dirname $d]), frame $f"]
    }
}
write_text sprite_player.mem $t

set t "// Enemy sprite (Spikey). Address = {frightened, frame, row\[3:0\], col\[3:0\]}\n"
append t "// 0 transparent, 1 body, 2 white, 3 dark. Generated by tools/gen_assets.tcl\n"
foreach fr {0 1} {
    foreach f {0 1} {
        append t [sprite_text [enemy $fr $f] "frightened $fr, frame $f"]
    }
}
write_text sprite_enemy.mem $t

if {[info exists ::show_sprites]} {
    puts [ascii [player_right 0]]
    puts [ascii [player_right 1]]
    puts [ascii [orient [player_right 0] 0]]
    puts [ascii [enemy 0 0]]
    puts [ascii [enemy 0 1]]
    puts [ascii [enemy 1 0]]
}

# ================================ font =======================================
# Character codes (6 bits) used by screens.mem and pixel_mixer.v:
#    0        nothing (transparent: the maze / sprites show through)
#    1..26    A..Z
#   27..36    0..9
#   37 >   38 !   39 :   40 -   41 .   42 /   43 heart (a life)   44 <
#   48..52   score digits (48 = ten-thousands ... 52 = ones)    } filled in
#   53       level digit                                        } by
#   54..56   life slot 1..3 (a heart if lives >= slot)          } pixel_mixer
#   57..60   menu cursor slot 0..3 ('>' if menu_sel == slot)    }
#   63       blank but opaque (black box behind banner text)
# Glyphs are 5x7, drawn at columns 1..5 and rows 0..6 of an 8x8 cell.
array set glyph {
  A {.###. #...# #...# ##### #...# #...# #...#}
  B {####. #...# #...# ####. #...# #...# ####.}
  C {.###. #...# #.... #.... #.... #...# .###.}
  D {####. #...# #...# #...# #...# #...# ####.}
  E {##### #.... #.... ####. #.... #.... #####}
  F {##### #.... #.... ####. #.... #.... #....}
  G {.###. #...# #.... #.### #...# #...# .####}
  H {#...# #...# #...# ##### #...# #...# #...#}
  I {.###. ..#.. ..#.. ..#.. ..#.. ..#.. .###.}
  J {..### ...#. ...#. ...#. #..#. #..#. .##..}
  K {#...# #..#. #.#.. ##... #.#.. #..#. #...#}
  L {#.... #.... #.... #.... #.... #.... #####}
  M {#...# ##.## #.#.# #.#.# #...# #...# #...#}
  N {#...# #...# ##..# #.#.# #..## #...# #...#}
  O {.###. #...# #...# #...# #...# #...# .###.}
  P {####. #...# #...# ####. #.... #.... #....}
  Q {.###. #...# #...# #...# #.#.# #..#. .##.#}
  R {####. #...# #...# ####. #.#.. #..#. #...#}
  S {.#### #.... #.... .###. ....# ....# ####.}
  T {##### ..#.. ..#.. ..#.. ..#.. ..#.. ..#..}
  U {#...# #...# #...# #...# #...# #...# .###.}
  V {#...# #...# #...# #...# #...# .#.#. ..#..}
  W {#...# #...# #...# #.#.# #.#.# #.#.# .#.#.}
  X {#...# #...# .#.#. ..#.. .#.#. #...# #...#}
  Y {#...# #...# .#.#. ..#.. ..#.. ..#.. ..#..}
  Z {##### ....# ...#. ..#.. .#... #.... #####}
  0 {.###. #...# #..## #.#.# ##..# #...# .###.}
  1 {..#.. .##.. ..#.. ..#.. ..#.. ..#.. .###.}
  2 {.###. #...# ....# ...#. ..#.. .#... #####}
  3 {##### ...#. ..#.. ...#. ....# #...# .###.}
  4 {...#. ..##. .#.#. #..#. ##### ...#. ...#.}
  5 {##### #.... ####. ....# ....# #...# .###.}
  6 {..##. .#... #.... ####. #...# #...# .###.}
  7 {##### ....# ...#. ..#.. .#... .#... .#...}
  8 {.###. #...# #...# .###. #...# #...# .###.}
  9 {.###. #...# #...# .#### ....# ...#. .##..}
  >  {.#... ..#.. ...#. ....# ...#. ..#.. .#...}
  !  {..#.. ..#.. ..#.. ..#.. ..#.. ..... ..#..}
  :  {..... .##.. .##.. ..... .##.. .##.. .....}
  -  {..... ..... ..... ##### ..... ..... .....}
  .  {..... ..... ..... ..... ..... .##.. .##..}
  /  {....# ....# ...#. ..#.. .#... #.... #....}
  <  {...#. ..#.. .#... #.... .#... ..#.. ...#.}
}
# the heart uses 7 columns, so it is stored as full 8-wide rows
set heart {.##.##.. #######. #######. #######. .#####.. ..###... ...#.... ........}

proc char_code {ch} {
    set alpha "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    set i [string first $ch $alpha]
    if {$i >= 0} { return [expr {$i + 1}] }
    set i [string first $ch "0123456789"]
    if {$i >= 0} { return [expr {$i + 27}] }
    switch -- $ch {
        ">" { return 37 }   "!" { return 38 }   ":" { return 39 }
        "-" { return 40 }   "." { return 41 }   "/" { return 42 }
        "*" { return 43 }   "<" { return 44 }   " " { return 63 }
    }
    error "no glyph for '$ch'"
}

# font rows indexed by code
for {set c 0} {$c < 64} {incr c} { set font($c) {0 0 0 0 0 0 0 0} }
foreach ch [array names glyph] {
    set rows {}
    foreach r $glyph($ch) {
        set bits 0
        for {set i 0} {$i < 5} {incr i} {
            if {[string index $r $i] eq "#"} { set bits [expr {$bits | (1 << (6 - $i))}] }
        }
        lappend rows $bits
    }
    lappend rows 0
    set font([char_code $ch]) $rows
}
set rows {}
foreach r $heart {
    set bits 0
    for {set i 0} {$i < 8} {incr i} {
        if {[string index $r $i] eq "#"} { set bits [expr {$bits | (1 << (7 - $i))}] }
    }
    lappend rows $bits
}
set font(43) $rows

set t ""
set names [dict create 0 "nothing" 43 "heart" 63 "opaque blank"]
foreach ch [array names glyph] { dict set names [char_code $ch] "'$ch'" }
for {set c 0} {$c < 64} {incr c} {
    set label [expr {[dict exists $names $c] ? [dict get $names $c] : "unused / placeholder"}]
    append t "// $c $label\n"
    foreach b $font($c) {
        set s ""
        for {set i 7} {$i >= 0} {incr i -1} { append s [expr {($b >> $i) & 1}] }
        append t "$s\n"
    }
}
write_text font.mem $t

# =============================== screens =====================================
# 40 x 30 text cells of 16x16 pixels (8x8 font drawn 2x) cover 640x480.
# The maze covers text columns 6..33 and rows 1..28 (maze col c = text col c+6,
# maze row r = text row r+1). Screens:
#   0 game-mode menu      1 difficulty menu
#   2 game (HUD only)     3 game + READY      4 game + LEVEL CLEAR   5 game + GAME OVER
# Colours: 0 white, 1 yellow, 2 cyan, 3 red
for {set i 0} {$i < 16384} {incr i} { set scr($i) 0 }

proc put {s r c text {colour 0}} {
    global scr
    for {set i 0} {$i < [string length $text]} {incr i} {
        set code [char_code [string index $text $i]]
        set scr([expr {($s << 11) | ($r << 6) | ($c + $i)}]) [expr {($colour << 6) | $code}]
    }
}
proc put_code {s r c code {colour 0}} {
    global scr
    set scr([expr {($s << 11) | ($r << 6) | $c}]) [expr {($colour << 6) | $code}]
}
proc centre {s r text {colour 0}} {
    put $s $r [expr {20 - [string length $text] / 2}] $text $colour
}
# opaque black box (rows r0..r1, cols c0..c1) so banner text is readable over the maze
proc box {s r0 r1 c0 c1} {
    for {set r $r0} {$r <= $r1} {incr r} {
        for {set c $c0} {$c <= $c1} {incr c} { put_code $s $r $c 63 }
    }
}

# --- menus. To add a game mode or difficulty: add a line with the next cursor
# slot (58, 59, ...) here and raise NUM_MODES / NUM_DIFFS in game_fsm.v.
foreach s {0 1} {
    centre $s 4 "MAZE MUNCHER" 1
    centre $s 6 "--------------" 2
}
centre 0 10 "SELECT GAME MODE" 2
put_code 0 13 14 57 1
put 0 13 16 "STANDARD"
centre 0 22 "UP/DOWN  CHOOSE"
centre 0 24 "CENTER   SELECT"

centre 1 10 "SELECT DIFFICULTY" 2
put_code 1 13 15 57 1
put 1 13 17 "NORMAL"
centre 1 22 "UP/DOWN  CHOOSE"
centre 1 24 "CENTER   START "
centre 1 26 "LEFT     BACK  "

# --- in-game HUD (left: lives, right: score and level), on screens 2..5
foreach s {2 3 4 5} {
    put $s 2 0 "LIVES" 2
    put_code $s 4 1 54 3
    put_code $s 4 2 55 3
    put_code $s 4 3 56 3
    put $s 2 34 "SCORE" 2
    for {set k 0} {$k < 5} {incr k} { put_code $s 4 [expr {34 + $k}] [expr {48 + $k}] }
    put $s 7 34 "LEVEL" 2
    put_code $s 9 36 53
}
# banners on maze row 17 (text row 18), centred on the maze
box 3 18 18 16 23
put 3 18 17 "READY!" 1
box 4 18 18 13 26
put 4 18 14 "LEVEL CLEAR!" 1
box 5 17 20 13 26
put 5 18 15 "GAME OVER" 3
put 5 19 14 "PRESS CENTER"

set t ""
for {set i 0} {$i < 16384} {incr i} { append t [format "%02x\n" $scr($i)] }
write_text screens.mem $t
