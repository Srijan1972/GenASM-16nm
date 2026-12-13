#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"
PV_STAGE=fill
source "$GENASM_ROOT/flow/pv/pv_lib.sh"

gf_stage_dir fill
pv_tools calibre calibredrv

PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
gf_need "$PNR/outputs/$TOP.gds.gz" || exit 1

rm -rf work reports/pv_notes.txt reports/summary.rpt outputs/*.oas.gz logs/*
mkdir -p work/feol work/beol
: > reports/pv_notes.txt

read -r die_w die_h <<< "$(gf_query fp_die)"
if [ -z "${die_h:-}" ]; then
    pv_die "CFG(fp_die) is not set for DESIGN=$DESIGN (flow/common/design_config.tcl)"
fi

export PV_TOP="$TOP"
export PV_PR_LAYER="$(tclsh "$PV_DIR/pv.tcl" tech pr_boundary_layer)"
export PV_IN="$PNR/outputs/$TOP.gds.gz"
export PV_OUT="$WORK/outputs/$TOP.merged.oas.gz"
export PV_GDS_LIST="$(tclsh "$PV_DIR/pv.tcl" gds_list)"
export PV_DIE_W="$die_w"
export PV_DIE_H="$die_h"
[ -n "$PV_GDS_LIST" ] || pv_die "no IP layouts to merge (CFG(gds_merge))"
pv_drv "$PV_DIR/drv_merge.tcl" "$WORK/logs/merge.log"
gf_need "$WORK/outputs/$TOP.merged.oas.gz" || exit 1

dummies=""
for kind in feol beol; do
    KIND="$(echo "$kind" | tr a-z A-Z)"
    src="$(pv_pdk "calibre_fill_$kind")" || exit 1
    deck="$WORK/work/$kind/scr/$(basename "$src").modified"
    pv_deck fill "$src" "$deck"
    cat > "work/$kind/runset.cmd" <<RUNSET
LAYOUT SYSTEM OASIS
LAYOUT PATH "$WORK/outputs/$TOP.merged.oas.gz"
LAYOUT PRIMARY "$TOP"

DRC RESULTS DATABASE "$WORK/work/$kind/$KIND.db"
DRC SUMMARY REPORT "$WORK/reports/fill_$kind.sum"

include $deck
RUNSET
    pv_calibre "$WORK/work/$kind" "$WORK/logs/fill_$kind.log" \
        -drc -hier -64 -turbo "$PV_THREADS" -hyper -lmretry "$PV_LMRETRY" runset.cmd
    export PV_FILL_DIR="$WORK/work/$kind"
    export PV_OUT="$WORK/outputs/$TOP.dummy_$kind.oas.gz"
    pv_drv "$PV_DIR/drv_tooas.tcl" "$WORK/logs/tooas_$kind.log"
    [ -e "$PV_OUT" ] || pv_die "calibredrv did not write ${PV_OUT#"$GENASM_ROOT"/}"
    if [ "$kind" = feol ] && [ -n "$(gf_query io_pads)" ]; then
        dummy="$PV_OUT"
        export PV_IN="$dummy"
        export PV_OUT="$WORK/work/$kind/seam.oas.gz"
        export PV_SEAM_CORNER="$(tclsh "$PV_DIR/pv.tcl" tech io_corner_size)"
        export PV_SEAM_DEPTH="$(tclsh "$PV_DIR/pv.tcl" tech io_pad_depth)"
        export PV_SEAM_CELLS="$(tclsh "$PV_DIR/pv.tcl" tech fill_seam_cells)"
        export PV_SEAM_GAP="$(tclsh "$PV_DIR/pv.tcl" tech fill_seam_gap)"
        export PV_SEAM_REACH="$(tclsh "$PV_DIR/pv.tcl" tech fill_seam_reach)"
        export PV_SEAM_STEP="$(tclsh "$PV_DIR/pv.tcl" tech fill_seam_step)"
        pv_drv "$PV_DIR/drv_fill_seam.tcl" "$WORK/logs/fill_seam.log"
        [ -s "$PV_OUT" ] || pv_die "calibredrv did not write ${PV_OUT#"$GENASM_ROOT"/}"
        cp -f "$dummy" "$WORK/work/$kind/before_seam.oas.gz"
        mv -f "$PV_OUT" "$dummy"
        export PV_OUT="$dummy"
    fi
    dummies="$dummies $PV_OUT"
done

export PV_IN="$WORK/outputs/$TOP.merged.oas.gz"
export PV_DUMMY_LIST="${dummies# }"
export PV_OUT="$WORK/outputs/$TOP.filled.oas.gz"
pv_drv "$PV_DIR/drv_dummy_merge.tcl" "$WORK/logs/dummy_merge.log"

pv_report || exit 1
ls -l outputs/*.oas.gz
