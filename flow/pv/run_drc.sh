#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"
PV_STAGE=drc
source "$GENASM_ROOT/flow/pv/pv_lib.sh"

gf_stage_dir drc
pv_tools calibre

FILL="$GENASM_ROOT/runs/$MS/fill/$DESIGN"
PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
LAYOUT="$FILL/outputs/$TOP.filled.oas.gz"
gf_need "$LAYOUT" || exit 1
if pv_newer_than "$PNR/outputs/$TOP.gds.gz" "$LAYOUT"; then
    pv_die "the P&R GDS is newer than the filled layout: run make fill DESIGN=$DESIGN first"
fi

rm -rf work reports/* outputs/* logs/*
: > reports/pv_notes.txt

checks="drc"
if [ "${PV_ANTENNA:-1}" = 1 ]; then
    checks="drc ant"
fi
for check in $checks; do
    mkdir -p "work/$check"
    src="$(pv_pdk "calibre_$check")" || exit 1
    deck="$WORK/work/$check/scr/$(basename "$src").modified"
    pv_deck drc "$src" "$deck"
    cat > "work/$check/runset.cmd" <<RUNSET
LAYOUT SYSTEM OASIS
LAYOUT PATH "$LAYOUT"
LAYOUT PRIMARY "$TOP"

DRC RESULTS DATABASE "$WORK/outputs/$check.db"
DRC SUMMARY REPORT "$WORK/reports/$check.rep"

VARIABLE VDD_TEXT "?VDD?"

include $deck
RUNSET
    pv_calibre "$WORK/work/$check" "$WORK/logs/$check.log" \
        -drc -hier -64 -turbo "$PV_THREADS" -hyper -lmretry "$PV_LMRETRY" runset.cmd
    mkdir -p "reports/$check"
    find "work/$check" -maxdepth 1 -type f \( -name '*.density' -o -name '*.rep' \) -exec mv -f {} "reports/$check/" \;
done

pv_report || exit 1
