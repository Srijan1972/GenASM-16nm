if {[catch {
    set name $::env(PV_TOP)
    set top [layout create $::env(PV_IN) -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
    set added 0
    foreach gdsFile $::env(PV_DUMMY_LIST) {
        set toImport [layout create $gdsFile -dt_expand -preservePaths -preserveTextAttributes -preserveProperties]
        set checkTopCell [$toImport topcell]
        if {$checkTopCell eq ""} {
            puts "PV_INFO: skipped [file tail $gdsFile], it has no cells"
            continue
        }
        if {$checkTopCell eq $name} {
            error "the dummy layout [file tail $gdsFile] has the same top cell name as the design ($name)"
        }
        $top import layout $toImport FALSE overwrite -dt_expand -preservePaths -preserveTextAttributes -preserveProperties
        $top create ref $name $checkTopCell 0 0 0 0 1
        puts "PV_INFO: placed $checkTopCell from [file tail $gdsFile]"
        incr added
    }
    puts "PV_INFO: $added dummy layouts merged"
    $top oasisout $::env(PV_OUT) $name
} err]} {
    puts "PV_ERROR: $err"
    exit 1
}
puts "PV_OK"
exit 0
