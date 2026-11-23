#!/usr/bin/env bash
source "$GENASM_ROOT/flow/common/stage.sh"

ALL_STEPS="init floorplan power place cts route finish export"
FROM="${FROM:-init}"
TO="${TO:-export}"

steps=""
prev=""
last=""
active=0
for s in $ALL_STEPS; do
    if [ "$s" = "$FROM" ]; then
        active=1
        prev="$last"
    fi
    if [ "$active" = 1 ]; then
        steps="$steps $s"
    fi
    if [ "$s" = "$TO" ] && [ "$active" = 1 ]; then
        active=2
    fi
    last="$s"
done
if [ -z "$steps" ] || [ "$active" != 2 ]; then
    echo "[pnr] bad step range FROM=$FROM TO=$TO. Steps, in order: $ALL_STEPS"
    exit 2
fi

if [ "$(gf_query chip)" = 1 ]; then
    echo "[pnr] DESIGN=$DESIGN is a chip-level design (pad ring, bumps, PLL). That is task H-8 and flow/pnr does not implement it yet. Use DESIGN=pc0_core."
    exit 2
fi

gf_stage_dir pnr
mkdir -p dbs
gf_preflight || exit 1
gf_need "$GENASM_ROOT/runs/$MS/syn/$DESIGN/outputs/$TOP.v" || exit 1
if [ -n "$prev" ] && [ ! -e "dbs/$prev.db" ]; then
    echo "[pnr] FROM=$FROM needs dbs/$prev.db, which does not exist. Run the earlier steps first."
    exit 1
fi

export PNR_STEPS="${steps# }"
export PNR_PREV="$prev"
tag="innovus_${FROM}_${TO}"
out="logs/$tag.out"
rm -f "logs/$tag".log* "logs/$tag".cmd* "$out"
echo "[pnr] steps: $PNR_STEPS${prev:+ (starting from dbs/$prev.db)}"
echo "[pnr] follow the run with: tail -f ${WORK#"$GENASM_ROOT"/}/$out"

innovus -stylus -no_gui -files "$GENASM_ROOT/flow/pnr/run.tcl" -log "logs/$tag" < /dev/null > "$out" 2>&1
status=$?

gf_check_log pnr "$out" "$status" || exit 1
case " $PNR_STEPS " in
    *" export "*)
        gf_need "outputs/$TOP.v" "outputs/$TOP.def.gz" "outputs/$TOP.gds.gz" || exit 1
        echo "[pnr] routed netlist: ${WORK#"$GENASM_ROOT"/}/outputs/$TOP.v"
        ;;
esac
