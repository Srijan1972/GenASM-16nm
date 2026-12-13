#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir power
PNR="$GENASM_ROOT/runs/$MS/pnr/$DESIGN"
RC="$GENASM_ROOT/runs/$MS/rc/$DESIGN"
need=("$PNR/outputs/$TOP.v")
for rc in $(gf_query rc_corners power); do
    need+=("$RC/outputs/$TOP.$rc.spef.gz")
done
gf_need "${need[@]}" || exit 1
if [ -n "${POWER_ACTIVITY:-}" ] && [ ! -s "$POWER_ACTIVITY" ]; then
    echo "[power] POWER_ACTIVITY=$POWER_ACTIVITY is not a readable file"
    exit 1
fi

out=logs/voltus.out
rm -f logs/voltus.log* logs/voltus.cmd* "$out" reports/power*.rpt reports/summary.rpt
echo "[power] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"
voltus -stylus -no_gui -batch -file "$GENASM_ROOT/flow/power/pwr.tcl" -log logs/voltus < /dev/null > "$out" 2>&1
status=$?

gf_check_log power "$out" "$status" || exit 1
ls -l reports/power*.rpt
