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
#   sprite_mrs.mem     2048 x 3 bits: {dir[1:0], frame, row[3:0], col[3:0]}  Mrs. Munch
#   sprite_item.mem    2048 x 2 bits: {item[2:0], row[3:0], col[3:0]}  bonus items
#   font.mem            512 x 8 bits: {char[5:0], row[2:0]}, bit 7 = left pixel
#   screens.mem       32768 x 8 bits: {screen[3:0], text_row[4:0], text_col[5:0]}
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

# Mrs. Munch (MRS. MUNCH mode): the player in pink, with a bow, eyelashes and
# lips. Drawn facing right; frame 0 = mouth open, frame 1 = shut. Rotated like
# Munch for the other directions.
#   .  transparent   #  body (pink)   o  white   X  dark   b  bow / lips (red)
set mrs_art {
  {
    b.....b.........
    bb###bb#######..
    bbbXbbb#X#X####.
    bb###bb#ooo####.
    b#####b#oXX####.
    .#######oXX####.
    .##############.
    .########bbbbbb.
    .########.o.o.o.
    .########.......
    .########.......
    .########..o.o..
    .########bbbbbb.
    .##############.
    ..############..
    ................
  }
  {
    b.....b.........
    bb###bb#######..
    bbbXbbb#X#X####.
    bb###bb#ooo####.
    b#####b#oXX####.
    .#######oXX####.
    .##############.
    .##############.
    .##############.
    .##############.
    .########bbbbbb.
    .##############.
    .##############.
    .##############.
    ..############..
    ................
  }
}

# turn a picture (list of strings) into pixel values; chars = the characters
# for values 0, 1, 2, ...
proc art_img {lines chars} {
    set img {}
    foreach line $lines {
        set row {}
        foreach ch [split $line ""] { lappend row [string first $ch $chars] }
        lappend img $row
    }
    return $img
}

set t "// Mrs. Munch sprite. Address = {dir\[1:0\], frame, row\[3:0\], col\[3:0\]}\n"
append t "// 0 transparent, 1 body (pink), 2 white, 3 dark, 4 bow/lips (red).\n"
append t "// Generated by tools/gen_assets.tcl\n"
for {set d 0} {$d < 4} {incr d} {
    for {set f 0} {$f < 2} {incr f} {
        set img [orient [art_img [lindex $mrs_art $f] ".#oXb"] $d]
        append t [sprite_text $img "dir $d ([lindex $dirname $d]), frame $f"]
    }
}
write_text sprite_mrs.mem $t

# Bonus items (MRS. MUNCH mode), all original art. Each uses its own three
# colours a, b, c (palette in sprite_engine.v). Item k is worth
#   0 grapes 100, 1 lollipop 200, 2 cupcake 500, 3 donut 700,
#   4 melon slice 1000, 5 ice cream 2000, 6 diamond 5000.
set item_art {
  {
    ........b.bb....
    ........bbbb....
    ........b.......
    ....aa..aa..aa..
    ...caaacaaacaaa.
    ...aaaaaaaaaaaa.
    ...aaaaaaaaaaaa.
    ....aaaaaaaaaa..
    .....caaacaaa...
    .....aaaaaaaa...
    .....aaaaaaaa...
    ......aaaaaa....
    .......caaa.....
    .......aaaa.....
    .......aaaa.....
    ........aa......
  }
  {
    .......aa.......
    .....bbbbaa.....
    ....baaaabba....
    ...baaaaaabaa...
    ...aabbbbaaba...
    ..baabaabaabab..
    ..babaabaabaab..
    ...abaabbbbaa...
    ...aabaaaaaab...
    ....abbaaaab....
    .....aabbbb.....
    .......aa.......
    .......cc.......
    .......cc.......
    .......cc.......
    .......cc.......
  }
  {
    ................
    .......cc.......
    ......cccc......
    .......cc.......
    ....aaaaaaaa....
    ...aaaaaaaaaa...
    ..aaaaaaaaaaaa..
    .aaaaaaaaaaaaaa.
    .aaaaaaaaaaaaaa.
    ..acababacababa.
    ..bcbbcbbcbbcb..
    ...cbbcbbcbbc...
    ...cbbcbbcbbc...
    ....bbcbbcbb....
    ....bbcbbcbb....
    ....bbcbbcbb....
  }
  {
    ................
    .....aaaaaa.....
    ...aacbbcbbaa...
    ..aabbbbbbcbaa..
    ..abbbbbbbbbba..
    .abcbbb..bbbbba.
    .acbbb....bbbba.
    .abbb......bcba.
    .abbb......bbba.
    .abbbb....bbbba.
    .aabaab..baabaa.
    ..aaaaaaaaaaaa..
    ..aaaaaaaaaaaa..
    ...aaaaaaaaaa...
    .....aaaaaa.....
    ................
  }
  {
    ................
    ................
    ................
    bbaaaaaaaaaaaabb
    bbaaaaaaaaaaaabb
    .baacaaacaacaab.
    .bbaaaaaaaaaabb.
    ..baaacaaacaab..
    ..bbaaaaaaaabb..
    ...bbbaacabbb...
    .....bbbbbb.....
    ................
    ................
    ................
    ................
    ................
  }
  {
    .......cc.......
    .......cc.......
    .....aaccaa.....
    ....aaaaaaaa....
    ....aaaaaaaa....
    ...aaaaaaaaaa...
    ...aaaaaaaaaa...
    ....aaaaaaaa....
    ....aaaaaaaa....
    ...ababababab...
    ....bbbbbbbb....
    .....bbbbbb.....
    ......bbbb......
    ......bbbb......
    .......bb.......
    ................
  }
  {
    ................
    ................
    ...aaacaacaaa...
    ..aabbcaacaaaa..
    .aaabacaacaaaaa.
    cccccccccccccccc
    .aaacaaaaaacaaa.
    ..aaabaaaacaaa..
    ...aabaaaacaa...
    ...aaccaaccaa...
    ....aacaacaa....
    .....acaaca.....
    ......cccc......
    .......cc.......
    ................
    ................
  }
}
set item_names {grapes lollipop cupcake donut "melon slice" "ice cream" diamond}
set t "// Bonus item sprites. Address = {item\[2:0\], row\[3:0\], col\[3:0\]}\n"
append t "// 0 transparent, 1..3 the item's colours a, b, c. Item 7 is unused (empty).\n"
append t "// Generated by tools/gen_assets.tcl\n"
for {set k 0} {$k < 7} {incr k} {
    append t [sprite_text [art_img [lindex $item_art $k] ".abc"] "item $k ([lindex $item_names $k])"]
}
set empty {}
for {set y 0} {$y < 16} {incr y} { lappend empty [lrepeat 16 0] }
append t [sprite_text $empty "item 7 (unused)"]
write_text sprite_item.mem $t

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
#   45, 46   life slot 4, 5                                     }
#   57..61   menu cursor slot 0..4 ('>' if menu_sel == slot)    }
#   62       TIMED level dot (a round dot; pixel_mixer colours  }
#            it green / yellow / red by level)                   }
#   In TIMED the score digits 50, 51, 52 show the clock M, S tens, S ones.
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
# the TIMED level dot, also 7 columns wide
set rows {}
foreach r {..###... .#####.. #######. #######. #######. .#####.. ..###... ........} {
    set bits 0
    for {set i 0} {$i < 8} {incr i} {
        if {[string index $r $i] eq "#"} { set bits [expr {$bits | (1 << (7 - $i))}] }
    }
    lappend rows $bits
}
set font(62) $rows
# SUPER SPECIAL wheel legend: a filled colour box (12 x 12 px on screen)
set font(47) {0 126 126 126 126 126 126 0}

set t ""
set names [dict create 0 "nothing" 43 "heart" 47 "legend box" 62 "level dot" 63 "opaque blank"]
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
#   6 game + PAUSED menu (cursor slots 57 RESUME, 58 QUIT TO MENU)
#   7 TIMED overlay: in TIMED, pixel_mixer takes text row 0 and the right-hand
#     HUD (cols 34..39, rows 0..9) of every game screen from this page: the 8
#     level dots on row 0 (cols 13, 15, ... 27) and TIME (M:SS) in place of
#     SCORE. Everything else of the page is unused.
#   13 YOU WIN (TIMED, every level cleared): the GAME OVER screen with YOU WIN!
#   14 SUPER SPECIAL wheel: title, LEVEL n, the colour legend (box code 47 at
#      col 23, name at col 25, rows 9, 11, .. 17; pixel_mixer colours them by
#      slice). The wheel itself is drawn by wheel.v on the left.
#   15 wheel texts pixel_mixer puts on page 14's rows 26 and 28: rows 0..4 the
#      5 slice names (centred), row 5 the SPIN hint, row 6 the START hint
#   8..12  the same as 2..6 for XL. The XL maze is 39 x 28 tiles at screen
#          x 8..631, y 32..479: maze row r = text row r+2, and its centre is
#          screen x 320 like the standard maze, so banners keep their columns
#          and move one row down. The HUD is one line in the 32 px strip on top.
# Colours: 0 white, 1 yellow, 2 cyan, 3 red
for {set i 0} {$i < 32768} {incr i} { set scr($i) 0 }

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

# --- menus. Line k of a menu has cursor slot 57 + k; the order must match
# game_mode / difficulty in game_fsm.v (NUM_MODES / NUM_DIFFS).
foreach s {0 1} {
    centre $s 4 "MAZE MUNCHER" 1
    centre $s 6 "--------------" 2
}
centre 0 10 "SELECT GAME MODE" 2
set k 0
foreach m {"STANDARD" "XL" "TIMED" "MRS. MUNCH" "SUPER SPECIAL"} {
    put_code 0 [expr {12 + 2 * $k}] 13 [expr {57 + $k}] 1
    put 0 [expr {12 + 2 * $k}] 15 $m
    incr k
}
put 0 23 10 "UP/DOWN       CHOOSE"
put 0 25 10 "CENTER/SPACE  SELECT"

centre 1 10 "SELECT DIFFICULTY" 2
set k 0
foreach d {"EASY" "NORMAL" "HARDCORE" "IMPOSSIBLE"} {
    put_code 1 [expr {12 + 2 * $k}] 14 [expr {57 + $k}] 1
    put 1 [expr {12 + 2 * $k}] 16 $d
    incr k
}
put 1 22 10 "UP/DOWN       CHOOSE"
put 1 24 10 "CENTER/SPACE  START"
put 1 26 10 "LEFT          BACK"

# --- in-game HUD (left: lives, right: score and level), on screens 2..5
foreach s {2 3 4 5 6} {
    put $s 2 0 "LIVES" 2
    put_code $s 4 1 54 3
    put_code $s 4 2 55 3
    put_code $s 4 3 56 3
    put_code $s 4 4 45 3
    put_code $s 4 5 46 3
    put $s 2 34 "SCORE" 2
    for {set k 0} {$k < 5} {incr k} { put_code $s 4 [expr {34 + $k}] [expr {48 + $k}] }
    put $s 7 34 "LEVEL" 2
    put_code $s 9 36 53
}
# --- TIMED overlay (page 7): level dots, TIME M:SS, LEVEL
for {set k 0} {$k < 8} {incr k} { put_code 7 0 [expr {13 + 2 * $k}] 62 }
put 7 2 34 "TIME" 2
put_code 7 4 35 50
put 7 4 36 ":"
put_code 7 4 37 51
put_code 7 4 38 52
put 7 7 34 "LEVEL" 2
put_code 7 9 36 53

# --- YOU WIN (page 13): standard HUD + banner like GAME OVER
put 13 2 0 "LIVES" 2
put_code 13 4 1 54 3
put_code 13 4 2 55 3
put_code 13 4 3 56 3
put_code 13 4 4 45 3
put_code 13 4 5 46 3
box 13 17 20 13 26
put 13 18 16 "YOU WIN!" 1
put 13 19 14 "PRESS CENTER"

# --- SUPER SPECIAL wheel (pages 14 and 15); slice order as in wheel.v
centre 14 1 "SUPER SPECIAL" 1
put 14 3 17 "LEVEL" 2
put_code 14 3 23 53 2
set k 0
foreach n {"NORMAL" "MAX MUNCH" "MAGNETIC ICE" "PORTAL" "COMBO"} {
    put_code 14 [expr {9 + 2 * $k}] 23 47
    put 14 [expr {9 + 2 * $k}] 25 $n
    centre 15 $k $n
    incr k
}
put 15 5 11 "CENTER/SPACE  SPIN"
put 15 6 11 "CENTER/SPACE  START"

# --- XL HUD: one line across the top strip (text row 0), on screens 8..12
foreach s {8 9 10 11 12} {
    put $s 0 1 "LIVES" 2
    put_code $s 0 7 54 3
    put_code $s 0 8 55 3
    put_code $s 0 9 56 3
    put_code $s 0 10 45 3
    put_code $s 0 11 46 3
    put $s 0 17 "LEVEL" 2
    put_code $s 0 23 53
    put $s 0 28 "SCORE" 2
    for {set k 0} {$k < 5} {incr k} { put_code $s 0 [expr {34 + $k}] [expr {48 + $k}] }
}

# banners on maze row 17 (text row 18; in XL text row 19), centred on the maze.
# s0 = first game screen minus 2 (0 standard, 6 XL), dr = rows down.
foreach {s0 dr} {0 0 6 1} {
    set s [expr {3 + $s0}]
    box $s [expr {18 + $dr}] [expr {18 + $dr}] 16 23
    put $s [expr {18 + $dr}] 17 "READY!" 1
    set s [expr {4 + $s0}]
    box $s [expr {18 + $dr}] [expr {18 + $dr}] 13 26
    put $s [expr {18 + $dr}] 14 "LEVEL CLEAR!" 1
    set s [expr {5 + $s0}]
    box $s [expr {17 + $dr}] [expr {20 + $dr}] 13 26
    put $s [expr {18 + $dr}] 15 "GAME OVER" 3
    put $s [expr {19 + $dr}] 14 "PRESS CENTER"
    set s [expr {6 + $s0}]
    box $s [expr {15 + $dr}] [expr {22 + $dr}] 12 27
    put $s [expr {16 + $dr}] 17 "PAUSED" 1
    put_code $s [expr {18 + $dr}] 13 57 1
    put $s [expr {18 + $dr}] 15 "RESUME"
    put_code $s [expr {19 + $dr}] 13 58 1
    put $s [expr {19 + $dr}] 15 "QUIT TO MENU"
    put $s [expr {21 + $dr}] 13 "ESC" 2
    put $s [expr {21 + $dr}] 17 "RESUME" 2
}

set t ""
for {set i 0} {$i < 32768} {incr i} { append t [format "%02x\n" $scr($i)] }
write_text screens.mem $t
