#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir sta
PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
RC="$GENASM_ROOT/runs/$MS/rc/$DESIGN"
need=("$PNR/outputs/$TOP.v")
for rc in $(gf_query rc_corners sta); do
    need+=("$RC/outputs/$TOP.$rc.spef.gz")
done
gf_need "${need[@]}" || exit 1

out=logs/tempus.out
rm -f logs/tempus.log* logs/tempus.cmd* "$out"
echo "[sta] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"
tempus -stylus -no_gui -files "$GENASM_ROOT/flow/sta/sta.tcl" -log logs/tempus < /dev/null > "$out" 2>&1
status=$?

gf_check_log sta "$out" "$status" || exit 1
ls -l outputs/*.sdf.gz
