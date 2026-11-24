#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir syn
gf_preflight || exit 1

out=logs/genus.out
rm -f logs/genus.log* logs/genus.cmd* "$out"
echo "[syn] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"
genus -batch -files "$GENASM_ROOT/flow/syn/syn.tcl" -log logs/genus < /dev/null > "$out" 2>&1
status=$?

gf_check_log syn "$out" "$status" || exit 1
gf_need "outputs/$TOP.v" outputs/rtl2syn.do || exit 1
echo "[syn] netlist: ${WORK#"$GENASM_ROOT"/}/outputs/$TOP.v"
