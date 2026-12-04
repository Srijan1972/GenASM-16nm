#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"
PV_STAGE=lvs
source "$GENASM_ROOT/flow/pv/pv_lib.sh"

gf_stage_dir lvs
pv_tools calibre v2lvs

FILL="$GENASM_ROOT/runs/$MS/fill/$DESIGN"
PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
LAYOUT="$FILL/outputs/$TOP.merged.oas.gz"
NETLIST="$PNR/outputs/$TOP.lvs.v"
gf_need "$LAYOUT" "$NETLIST" || exit 1
if pv_newer_than "$PNR/outputs/$TOP.gds.gz" "$LAYOUT"; then
    pv_die "the P&R GDS is newer than the merged layout: run make fill DESIGN=$DESIGN first"
fi

rm -rf work reports/* outputs/* logs/*
mkdir -p work
: > reports/pv_notes.txt

pg_pins="$(grep -c -E '\.VDD[[:space:]]*\(' "$NETLIST")"
pv_note lvs_netlist "$(basename "$NETLIST"): $pg_pins VDD pin connections"
if [ "$pg_pins" -eq 0 ]; then
    pv_die "the LVS netlist has no power pin connections; write_netlist in flow/pnr/steps/export.tcl has to include them"
fi

SUBCKT="$WORK/outputs/${TOP}_subckt.spi"
SOURCE="$WORK/outputs/$TOP.spi"
echo "[lvs] v2lvs (log: ${WORK#"$GENASM_ROOT"/}/logs/v2lvs.log)"
RAW="$WORK/work/${TOP}_v2lvs.spi"
v2lvs -v "$NETLIST" -o "$RAW" ${PV_V2LVS_OPTS:-} < /dev/null > "$WORK/logs/v2lvs.log" 2>&1
status=$?
if [ "$status" -ne 0 ] || [ ! -s "$RAW" ]; then
    tail -n 15 "$WORK/logs/v2lvs.log" | sed 's/^/  /'
    pv_die "v2lvs exit status $status (logs/v2lvs.log)"
fi
sed \
    -e 's/^\.GLOBAL.*/**\.GLOBAL/' \
    -e 's/^XBUMP/****XBUMP/' \
    -e 's/^\.INCLUDE.*/**\.INCLUDE/' \
    "$RAW" > "$RAW.edited"
dropped="$(tclsh "$PV_DIR/pv.tcl" filter_spi "$RAW.edited" "$SUBCKT")" || pv_die "cannot filter the source netlist"
pv_note lvs_source_filter "$dropped"
tclsh "$PV_DIR/pv.tcl" spi_includes > "$SOURCE" || pv_die "cannot build the source netlist header"
echo ".INCLUDE $SUBCKT" >> "$SOURCE"
pv_note lvs_source "$(grep -c -i '^\.INCLUDE' "$SOURCE") included files, $(grep -c -E '^X' "$SUBCKT") instances in $(basename "$SUBCKT")"

tclsh "$PV_DIR/pv.tcl" hcell > "$WORK/work/hcell" || pv_die "cannot build the hcell list"
tclsh "$PV_DIR/pv.tcl" box   > "$WORK/work/box.cmd" || pv_die "cannot build the LVS BOX list"
pv_note lvs_hcells "$(wc -l < "$WORK/work/hcell") cells"
pv_note lvs_boxes "$(grep -c '^LVS BOX' "$WORK/work/box.cmd") cells ($(grep '^//' "$WORK/work/box.cmd" | sed 's/^\/\/ *//'))"

src="$(pv_pdk calibre_lvs)" || exit 1
deck="$WORK/work/lvs/scr/$(basename "$src").modified"
pv_deck lvs "$src" "$deck"

{
    echo "VARIABLE POWER_NAME $(tclsh "$PV_DIR/pv.tcl" quoted power_nets)"
    echo "VARIABLE GROUND_NAME $(tclsh "$PV_DIR/pv.tcl" quoted ground_nets)"
    echo ""
    echo "LAYOUT PRIMARY \"$TOP\""
    echo "LAYOUT PATH \"$LAYOUT\""
    echo "LAYOUT SYSTEM OASIS"
    echo ""
    echo "SOURCE PRIMARY \"$TOP\""
    echo "SOURCE PATH \"$SOURCE\""
    echo ""
    echo "ERC RESULTS DATABASE \"$WORK/outputs/erc.db\" ASCII"
    echo "ERC SUMMARY REPORT \"$WORK/reports/erc.sum\""
    echo ""
    echo "LVS REPORT \"$WORK/reports/lvs.rep\""
    echo ""
    grep '^LVS BOX' "$WORK/work/box.cmd"
    echo ""
    echo "include $deck"
} > work/runset.cmd

LAYSPI="$WORK/outputs/$TOP.layspi"
pv_calibre "$WORK/work" "$WORK/logs/lvs_extract.log" \
    -hcell "$WORK/work/hcell" -64 -hier -turbo "$PV_THREADS" -hyper -spice "$LAYSPI" runset.cmd -lmretry "$PV_LMRETRY"
gf_need "$LAYSPI" || exit 1
pv_calibre "$WORK/work" "$WORK/logs/lvs_compare.log" \
    -lvs -hcell "$WORK/work/hcell" -64 -hier -turbo "$PV_THREADS" -hyper -layout "$LAYSPI" runset.cmd -lmretry "$PV_LMRETRY"

pv_report || exit 1
