PV_THREADS="${PV_THREADS:-8}"
PV_LMRETRY="${PV_LMRETRY:-loop,maxretry:5,interval:60}"
PV_DIR="$GENASM_ROOT/flow/pv"
unset MGC_FDI_OA_VERSION

pv_die() {
    echo "[$PV_STAGE] FAILED: $*"
    exit 1
}

pv_note() {
    echo "$1|$2" >> "$WORK/reports/pv_notes.txt"
}

pv_tools() {
    local t
    for t in "$@"; do
        if ! command -v "$t" > /dev/null 2>&1; then
            pv_die "$t is not in PATH (source env/setup.csh in this terminal, then make check-env)"
        fi
    done
}

pv_pdk() {
    tclsh "$GENASM_ROOT/env/pdk_query.tcl" "$1"
}

pv_newer_than() {
    [ "$1" -nt "$2" ]
}

pv_deck() {
    local kind="$1" src="$2" dst="$3" n
    [ -r "$src" ] || pv_die "cannot read the deck $src"
    mkdir -p "$(dirname "$dst")"
    rm -f "$dst"
    case "$kind" in
        fill)
            sed \
                -e 's/^LAYOUT PRIMARY/\/\/LAYOUT PRIMARY/g' \
                -e 's/^LAYOUT PATH/\/\/LAYOUT PATH/g' \
                -e 's/^LAYOUT SYSTEM/\/\/LAYOUT SYSTEM/g' \
                -e 's/^DRC RESULTS DATABASE/\/\/DRC RESULTS DATABASE/g' \
                -e 's/^DRC SUMMARY REPORT/\/\/DRC SUMMARY REPORT/g' \
                -e 's/  #DEFINE WITH_SEALRING/\/\/#DEFINE WITH_SEALRING/g' \
                -e 's/\/\/#DEFINE UseprBoundary/#DEFINE UseprBoundary/g' \
                "$src" > "$dst"
            ;;
        drc)
            sed \
                -e 's/^#DEFINE DUMMY_PRE_CHECK/\/\/#DEFINE DUMMY_PRE_CHECK/g' \
                -e 's/\/\/#DEFINE UseprBoundary/#DEFINE UseprBoundary/g' \
                -e 's/^LAYOUT SYSTEM/\/\/LAYOUT SYSTEM/g' \
                -e 's/^LAYOUT PATH/\/\/LAYOUT PATH/g' \
                -e 's/^LAYOUT PRIMARY/\/\/LAYOUT PRIMARY/g' \
                -e 's/^DRC RESULTS DATABASE "/\/\/DRC RESULTS DATABASE "/g' \
                -e 's/^DRC SUMMARY REPORT/\/\/DRC SUMMARY REPORT/g' \
                -e 's/^VARIABLE VDD_TEXT/\/\/VARIABLE VDD_TEXT/g' \
                "$src" > "$dst"
            ;;
        lvs)
            sed \
                -e 's/VARIABLE POWER_NAME/\/\/VARIABLE POWER_NAME/g' \
                -e 's/VARIABLE GROUND_NAME/\/\/VARIABLE GROUND_NAME/g' \
                -e 's/LAYOUT PRIMARY/\/\/LAYOUT PRIMARY/g' \
                -e 's/LAYOUT PATH/\/\/LAYOUT PATH/g' \
                -e 's/LAYOUT SYSTEM/\/\/LAYOUT SYSTEM/g' \
                -e 's/SOURCE PRIMARY/\/\/SOURCE PRIMARY/g' \
                -e 's/SOURCE PATH/\/\/SOURCE PATH/g' \
                -e 's/ERC RESULTS DATABASE/\/\/ERC RESULTS DATABASE/g' \
                -e 's/ERC SUMMARY REPORT/\/\/ERC SUMMARY REPORT/g' \
                -e 's/LVS REPORT \"/\/\/LVS REPORT \"/g' \
                "$src" > "$dst"
            ;;
        *)
            pv_die "pv_deck: unknown deck kind $kind"
            ;;
    esac
    n="$(diff -a "$src" "$dst" | grep -c '^>')"
    pv_note "deck_$(basename "$(dirname "$(dirname "$dst")")")" "$(basename "$src"): $n lines edited"
    if [ "$n" -eq 0 ]; then
        pv_die "none of the Lab's edits matched $(basename "$src"); the deck differs from the one the Lab scripts expect"
    fi
}

pv_calibre() {
    local dir="$1" log="$2"
    shift 2
    echo "[$PV_STAGE] calibre $* (log: ${log#"$GENASM_ROOT"/})"
    ( cd "$dir" && calibre "$@" < /dev/null > "$log" 2>&1 )
    local status=$?
    if [ "$status" -ne 0 ]; then
        tail -n 15 "$log" | sed 's/^/  /'
        pv_die "calibre exit status $status (${log#"$GENASM_ROOT"/})"
    fi
}

pv_drv() {
    local script="$1" log="$2"
    echo "[$PV_STAGE] calibredrv $(basename "$script") (log: ${log#"$GENASM_ROOT"/})"
    calibredrv -64 "$script" < /dev/null > "$log" 2>&1
    grep -E '^PV_INFO' "$log" | sed 's/^PV_INFO: //' | while IFS= read -r line; do
        pv_note "$(basename "$script" .tcl)" "$line"
    done
    if ! grep -q '^PV_OK' "$log"; then
        grep -E '^PV_ERROR' "$log" | sed 's/^/  /'
        tail -n 8 "$log" | sed 's/^/  /'
        pv_die "calibredrv $(basename "$script") did not finish (${log#"$GENASM_ROOT"/})"
    fi
}

pv_report() {
    local out="$WORK/logs/report.out"
    tclsh "$PV_DIR/pv.tcl" report "$PV_STAGE" > "$out" 2>&1
    local status=$?
    if ! grep -q '^FLOW_' "$out"; then
        cat "$out"
    fi
    gf_check_log pv "$out" "$status"
}
