proc seam_nums {s} {
    set out {}
    foreach t [split [string map {"\{" " " "\}" " " "," " "} $s]] {
        if {[string is double -strict $t]} {
            lappend out $t
        }
    }
    return $out
}

proc seam_um {v} {
    return [format %.3f [expr {$v / double($::DBU)}]]
}

proc seam_parse {r} {
    set d [dict create name [lindex $r 0] x [lindex $r 1] y [lindex $r 2] \
        mirror [lindex $r 3] angle [lindex $r 4] mag [lindex $r 5] nx 1 ny 1 dx 0 dy 0 raw $r]
    if {[llength $r] >= 10 && [string is integer -strict [lindex $r 6]] && [string is integer -strict [lindex $r 7]] \
        && [string is double -strict [lindex $r 8]] && [string is double -strict [lindex $r 9]]} {
        dict set d arr 1
        dict set d nx [lindex $r 6]
        dict set d ny [lindex $r 7]
        dict set d dx [lindex $r 8]
        dict set d dy [lindex $r 9]
    }
    return $d
}

proc seam_plain {d} {
    return [expr {[dict get $d mirror] == 0 && abs([dict get $d angle]) < 1e-9 && abs([dict get $d mag] - 1.0) < 1e-9}]
}

proc seam_find {d seam} {
    lassign $seam sname cx1 cx2 yseam dir
    lassign $::BOX([dict get $d name]) bx1 by1 bx2 by2
    set x0 [dict get $d x]
    set y0 [dict get $d y]
    set cols {}
    for {set i 0} {$i < [dict get $d nx]} {incr i} {
        set x [expr {$x0 + $i * [dict get $d dx]}]
        if {$x + $bx1 < $cx2 && $x + $bx2 > $cx1} {
            lappend cols $i
        }
    }
    if {[llength $cols] == 0} {
        return {}
    }
    set best {}
    for {set j 0} {$j < [dict get $d ny]} {incr j} {
        set y [expr {$y0 + $j * [dict get $d dy]}]
        if {$dir > 0} {
            set g [expr {$y + $by1 - $yseam}]
        } else {
            set g [expr {$yseam - ($y + $by2)}]
        }
        if {$g < 0} continue
        if {$best eq "" || $g < [lindex $best 1]} {
            set best [list $j $g]
        }
    }
    if {$best eq ""} {
        return {}
    }
    lassign $best j g
    if {$g <= $::GAP} {
        return {}
    }
    if {$g > $::GAP + $::REACH} {
        if {$g <= $::GAP + 4 * $::STEP} {
            set ::LEFT($sname) $g
        }
        return {}
    }
    set lo [lindex $cols 0]
    set hi [lindex $cols end]
    if {[llength $cols] != $hi - $lo + 1} {
        return {}
    }
    set move [expr {(($g - $::GAP) / $::STEP) * $::STEP}]
    if {$move <= 0} {
        set ::LEFT($sname) $g
        return {}
    }
    return [list $lo $hi $j $move]
}

proc seam_piece {d i0 n j0 m shift} {
    if {$n <= 0 || $m <= 0} {
        return {}
    }
    set x [expr {[dict get $d x] + $i0 * [dict get $d dx]}]
    set y [expr {[dict get $d y] + $j0 * [dict get $d dy] + $shift}]
    return [list [list $x $y $n $m]]
}

proc seam_create {top d piece} {
    lassign $piece x y n m
    set cmd [list $::L create ref $top [dict get $d name] $x $y 0 0 1]
    if {$n > 1 || $m > 1} {
        lappend cmd $n $m [dict get $d dx] [dict get $d dy]
    }
    eval $cmd
}

proc seam_delete {top d} {
    set cmd [list $::L delete ref $top [dict get $d name] [dict get $d x] [dict get $d y] \
        [dict get $d mirror] [dict get $d angle] [dict get $d mag]]
    if {[dict exists $d arr]} {
        lappend cmd [dict get $d nx] [dict get $d ny] [dict get $d dx] [dict get $d dy]
    }
    eval $cmd
}

proc seam_pending {top seams} {
    set out {}
    foreach r [$::L iterator ref $top range 0 end] {
        set d [seam_parse $r]
        if {![info exists ::BOX([dict get $d name])]} continue
        foreach seam $seams {
            if {![seam_plain $d]} {
                lassign $seam sname cx1 cx2 yseam dir
                lassign $::BOX([dict get $d name]) bx1 by1 bx2 by2
                set span [expr {max(abs($bx1), abs($bx2), abs($by1), abs($by2)) + $::GAP + $::REACH}]
                if {[dict get $d x] > $cx1 - $span && [dict get $d x] < $cx2 + $span && abs([dict get $d y] - $yseam) < $span} {
                    incr ::ODD
                }
                continue
            }
            set hit [seam_find $d $seam]
            if {[llength $hit]} {
                lappend out [list $d $seam $hit]
                break
            }
        }
    }
    return $out
}

if {[catch {
    set L [layout create $::env(PV_IN) -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
    set top [$L topcell]
    if {$top eq ""} {
        puts "PV_INFO: the dummy layout has no cells, nothing to check at the pad-ring corners"
        $L oasisout $::env(PV_OUT)
    } else {
        set DBU [expr {round(1.0 / [$L units user])}]
        set W [expr {round($::env(PV_DIE_W) * $DBU)}]
        set H [expr {round($::env(PV_DIE_H) * $DBU)}]
        set C [expr {round($::env(PV_SEAM_CORNER) * $DBU)}]
        set D [expr {round($::env(PV_SEAM_DEPTH) * $DBU)}]
        set GAP [expr {round($::env(PV_SEAM_GAP) * $DBU)}]
        set REACH [expr {round($::env(PV_SEAM_REACH) * $DBU)}]
        set STEP [expr {round($::env(PV_SEAM_STEP) * $DBU)}]
        set ODD 0
        set seams [list \
            [list bottom_left  0 $D $C 1] \
            [list bottom_right [expr {$W - $D}] $W $C 1] \
            [list top_left     0 $D [expr {$H - $C}] -1] \
            [list top_right    [expr {$W - $D}] $W [expr {$H - $C}] -1]]
        set names {}
        foreach c [$L cells] {
            foreach pat $::env(PV_SEAM_CELLS) {
                if {[string match $pat $c]} {
                    set BOX($c) [lrange [seam_nums [$L bbox $c]] 0 3]
                    lappend names $c
                    break
                }
            }
        }
        if {[llength $names] == 0} {
            puts "PV_INFO: no fill cell matches '$::env(PV_SEAM_CELLS)', nothing moved"
        }
        foreach seam $seams {
            set MOVED([lindex $seam 0]) 0
            set BY([lindex $seam 0]) {}
        }
        set rounds 0
        while {1} {
            set ODD 0
            set todo [seam_pending $top $seams]
            if {[llength $todo] == 0} break
            if {[incr rounds] > 8} {
                error "[llength $todo] fill rows are still too far from a pad-ring corner after 8 passes"
            }
            foreach item $todo {
                lassign $item d seam hit
                lassign $hit lo hi j move
                set sname [lindex $seam 0]
                set dir [lindex $seam 4]
                set nx [dict get $d nx]
                set ny [dict get $d ny]
                set pieces {}
                set pieces [concat $pieces [seam_piece $d 0 $lo 0 $ny 0]]
                set pieces [concat $pieces [seam_piece $d [expr {$hi + 1}] [expr {$nx - $hi - 1}] 0 $ny 0]]
                set pieces [concat $pieces [seam_piece $d $lo [expr {$hi - $lo + 1}] 0 $j 0]]
                set pieces [concat $pieces [seam_piece $d $lo [expr {$hi - $lo + 1}] [expr {$j + 1}] [expr {$ny - $j - 1}] 0]]
                set pieces [concat $pieces [seam_piece $d $lo [expr {$hi - $lo + 1}] $j 1 [expr {-$dir * $move}]]]
                seam_delete $top $d
                foreach p $pieces {
                    seam_create $top $d $p
                }
                incr MOVED($sname) [expr {$hi - $lo + 1}]
                if {[lsearch -exact $BY($sname) [seam_um $move]] < 0} {
                    lappend BY($sname) [seam_um $move]
                }
                puts "seam: [dict get $d name] at [seam_um [dict get $d x]] [seam_um [dict get $d y]] ${nx}x${ny}: row $j, columns $lo to $hi moved [seam_um $move] toward $sname"
            }
        }
        set total 0
        foreach seam $seams {
            set sname [lindex $seam 0]
            incr total $MOVED($sname)
            if {$MOVED($sname) > 0} {
                puts "PV_INFO: $sname corner: moved $MOVED($sname) fill cells by [join $BY($sname) {, }] um toward the corner"
            } else {
                puts "PV_INFO: $sname corner: fill already within reach, nothing moved"
            }
            if {[info exists LEFT($sname)]} {
                puts "PV_INFO: $sname corner: a fill row [seam_um $LEFT($sname)] um from the corner was left where the fill deck put it (only rows [seam_um [expr {$GAP + $STEP}]] um away are moved, by [seam_um $STEP] um)"
            }
        }
        if {$ODD > 0} {
            puts "PV_INFO: $ODD rotated or mirrored fill placements near a corner were left alone"
        }
        puts "PV_INFO: $total fill cells moved in total"
        $L oasisout $::env(PV_OUT) $top
    }
} err]} {
    puts "PV_ERROR: $err"
    exit 1
}
puts "PV_OK"
exit 0
