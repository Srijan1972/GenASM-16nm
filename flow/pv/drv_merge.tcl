if {[catch {
    set name  $::env(PV_TOP)
    set layer $::env(PV_PR_LAYER)
    set top [layout create $::env(PV_IN) -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
    if {[lsearch -exact [$top cells] $name] < 0} {
        error "cell $name is not in $::env(PV_IN); top cell there is [$top topcell]"
    }
    set unit "unknown"
    catch {set unit [$top units microns]}
    puts "PV_INFO: [file tail $::env(PV_IN)] units setting $unit"
    foreach gdsFile $::env(PV_GDS_LIST) {
        set toImport [layout create $gdsFile -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
        set ipUnit "unknown"
        catch {set ipUnit [$toImport units microns]}
        if {$unit ne "unknown" && $ipUnit ne "unknown" && $ipUnit != $unit} {
            error "[file tail $gdsFile] has units setting $ipUnit but the design layout has $unit"
        }
        $top import layout $toImport FALSE overwrite -dt_expand -preservePaths -preserveTextAttributes -preserveProperties
        puts "PV_INFO: merged [file tail $gdsFile]"
    }
    if {[lsearch -exact [$top layers] $layer] < 0} {
        $top create layer $layer
    }
    $top create polygon $name $layer 0 0 $::env(PV_DIE_W)u $::env(PV_DIE_H)u
    puts "PV_INFO: boundary polygon on layer $layer, 0 0 to $::env(PV_DIE_W) $::env(PV_DIE_H) um"
    $top oasisout $::env(PV_OUT) $name
} err]} {
    puts "PV_ERROR: $err"
    exit 1
}
puts "PV_OK"
exit 0
