#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir rc
PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
if [ ! -e "$PNR/dbs/export.db" ]; then
    echo "[rc] missing ${PNR#"$GENASM_ROOT"/}/dbs/export.db (run make pnr DESIGN=$DESIGN first)"
    exit 1
fi

out=logs/innovus_rc.out
rm -f logs/innovus_rc.log* logs/innovus_rc.cmd* "$out"
echo "[rc] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"
innovus -stylus -no_gui -files "$GENASM_ROOT/flow/rc/rc.tcl" -log logs/innovus_rc < /dev/null > "$out" 2>&1
status=$?

gf_check_log rc "$out" "$status" || exit 1
ls -l outputs/*.spef.gz
