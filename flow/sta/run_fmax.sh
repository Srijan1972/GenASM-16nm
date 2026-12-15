#!/usr/bin/env bash
# flow/sta/run_fmax.sh -- the highest closed core frequency (M3 task H3-1). Called by `make fmax`.
#
#   make fmax MS=m1 DESIGN=genasm_top [SRC_RUNS=<runs/m1 of another clone>] [FMAX_PERIODS="1.000 0.957 ..."]
#             [RESULTS_DIR=results/m3]
#
# Runs Tempus once per clk_pll period in FMAX_PERIODS (flow/sta/fmax.tcl), on the routed netlist and
# SPEF of $SRC_RUNS (default: this clone's runs/$MS), in func mode. It only reads $SRC_RUNS and writes
# into this clone's runs/$MS/fmax/$DESIGN/: p<period>/ per run, and outputs/fmax_runs.csv (every
# slack) and outputs/fmax.csv (one row per func setup view):
#   wns_1ghz_ns        worst setup slack at 1.000 ns (must equal the sign-off run's)
#   slack_fmax_ghz     1 / (1.000 - wns_1ghz): the estimate from the sign-off slack
#   closed_period_ns   walking down from 1.000 ns, the last period at which the view closes: setup slack
#                      >= 0 and no clock-period or pulse-width violation (the SRAM macros have a
#                      minimum clock period), with its setup slack
#   failed_period_ns   the next shorter period tried, and what fails there
#   pll_ghz            the highest PLL setting (25 MHz reference, 25 MHz steps) at or below fmax
# The default periods bracket the estimates of the M1 sign-off (0.956 ns at ss0p72v125c, 0.926 ns at
# ss0p72vm40c), the DC-SRAM's minimum clock period (between 0.952 and 0.930 ns at both slow corners,
# found on 2026-12-15) and include the PLL steps 1.025 GHz (0.976 ns) and 1.050 GHz (0.952 ns).
source "$GENASM_ROOT/flow/common/stage.sh"

gf_stage_dir fmax
SRC_RUNS="${SRC_RUNS:-$GENASM_ROOT/runs/$MS}"
SRC_RUNS="$(cd "$SRC_RUNS" && pwd)" || exit 1
PERIODS="${FMAX_PERIODS:-1.000 0.976 0.957 0.956 0.955 0.952 0.950 0.948 0.947 0.946 0.945 0.930 0.926 0.925}"
echo "[fmax] reading $SRC_RUNS (read only); periods: $PERIODS"

need=("$SRC_RUNS/pnr/$DESIGN/outputs/$TOP.v")
for rc in $(gf_query rc_corners sta); do
    need+=("$SRC_RUNS/rc/$DESIGN/outputs/$TOP.$rc.spef.gz")
done
gf_need "${need[@]}" || exit 1

rc_all=0
for p in $PERIODS; do
    dir="$WORK/p$p"
    rm -rf "$dir" && mkdir -p "$dir/logs" && cd "$dir" || exit 1
    echo "[fmax] period $p ns: Tempus in ${dir#"$GENASM_ROOT"/}"
    FMAX_PERIOD="$p" SRC_RUNS="$SRC_RUNS" \
        tempus -stylus -no_gui -files "$GENASM_ROOT/flow/sta/fmax.tcl" -log logs/tempus < /dev/null \
        > logs/tempus.out 2>&1
    status=$?
    if gf_check_log sta logs/tempus.out "$status" > logs/check.txt 2>&1 && [ -s outputs/slack.csv ]; then
        grep '^FLOW_INFO: wns_setup' logs/tempus.out | sed 's/^/  /'
    else
        echo "[fmax] period $p ns FAILED:"; sed 's/^/  /' logs/check.txt
        rc_all=1
    fi
    cd "$WORK" || exit 1
done

# Summary. A period closes in a setup view when the worst setup slack is >= 0 and the clock-period
# (minimum period of the SRAM macros' clock pins) and pulse-width checks have no violation in that view.
python3 -I - "$WORK" "$SRC_RUNS" $PERIODS <<'EOF' || rc_all=1
import csv, math, os, re, sys
work, src, periods = sys.argv[1], sys.argv[2], sys.argv[3:]
runs = []   # period, view, check, worst slack ("" = no violation), worst endpoint
for p in periods:
    d = os.path.join(work, f"p{p}")
    sl = os.path.join(d, "outputs", "slack.csv")
    if not os.path.isfile(sl):
        continue
    views = []
    for r in csv.DictReader(open(sl)):
        runs.append([float(p), r["view"], r["check"], r["wns_ns"], ""])
        if r["check"] == "setup":
            views.append(r["view"])
    for check in ("clock_period", "pulse_width"):
        rpt = os.path.join(d, "reports", f"{check}.rpt")
        text = open(rpt).read() if os.path.isfile(rpt) else None
        worst = {}
        if text is not None:
            found = 0
            for m in re.finditer(r"^\s*(\S+)\s+[rf]?\s*\n\s*(-?\d+\.\d+)\s+VIOLATED\s+(\S+)", text, re.M):
                pin, slack, view = m.group(1), float(m.group(2)), m.group(3)
                found += 1
                if view not in worst or slack < worst[view][0]:
                    worst[view] = (slack, pin)
            if found != len(re.findall(r"VIOLATED", text)):
                sys.exit(f"[fmax] read {found} of {len(re.findall('VIOLATED', text))} violations of {rpt}")
        for v in views:
            if text is None:
                runs.append([float(p), v, check, "NA", "report missing"])
            elif v in worst:
                runs.append([float(p), v, check, f"{worst[v][0]:.3f}", worst[v][1]])
            else:
                runs.append([float(p), v, check, "", "no violation"])
with open(os.path.join(work, "outputs", "fmax_runs.csv"), "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["period_ns", "view", "check", "worst_slack_ns", "note"])
    for r in runs:
        w.writerow([f"{r[0]:.3f}"] + r[1:])

setup_views = sorted({r[1] for r in runs if r[2] == "setup"})
if not setup_views:
    sys.exit("[fmax] no setup slack was recorded")
res = []
for v in setup_views:
    per = {}
    for p, view, check, s, note in runs:
        if view == v:
            per.setdefault(p, {})[check] = (s, note)
    at1 = per.get(1.0, {}).get("setup")
    if not at1:
        sys.exit("[fmax] FMAX_PERIODS must include 1.000 (the sign-off period)")
    wns1 = float(at1[0])
    def ok(p):
        c = per[p]
        if "setup" not in c or c["setup"][0] in ("", "NA") or float(c["setup"][0]) < 0:
            return False
        return all(c.get(k, ("NA", ""))[0] == "" for k in ("clock_period", "pulse_width"))
    def why(p):
        c = per[p]
        out = []
        if float(c["setup"][0]) < 0:
            out.append(f"setup {float(c['setup'][0]):.3f}")
        for k in ("clock_period", "pulse_width"):
            if c.get(k, ("", ""))[0] not in ("",):
                out.append(f"{k} {c[k][0]} ({c[k][1]})")
        return "; ".join(out)
    tried = sorted(per, reverse=True)
    closed = None
    for p in tried:               # walk down from 1.000 ns; stop at the first period that fails
        if ok(p):
            closed = p
        else:
            break
    shorter = [p for p in tried if closed is not None and p < closed]
    failed = max(shorter) if shorter else None
    fmax = 1.0 / closed if closed else None
    pll = math.floor(fmax * 1000 / 25 + 1e-9) * 25 / 1000 if fmax else None   # 25 MHz steps
    res.append({
        "view": v, "wns_1ghz_ns": f"{wns1:.3f}", "slack_period_ns": f"{1.0 - wns1:.3f}",
        "slack_fmax_ghz": f"{1.0 / (1.0 - wns1):.3f}",
        "closed_period_ns": f"{closed:.3f}" if closed else "",
        "closed_setup_slack_ns": f"{float(per[closed]['setup'][0]):.3f}" if closed else "",
        "closed_fmax_ghz": f"{fmax:.3f}" if fmax else "",
        "failed_period_ns": f"{failed:.3f}" if failed else "",
        "failed_because": why(failed) if failed else "",
        "pll_ghz": f"{pll:.3f}" if pll else "",
        "periods_tried": " ".join(f"{p:.3f}" for p in tried),
        "source": src,
    })
with open(os.path.join(work, "outputs", "fmax.csv"), "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(res[0]))
    w.writeheader()
    w.writerows(res)
for r in res:
    print(f"[fmax] {r['view']}: WNS {r['wns_1ghz_ns']} ns at 1 GHz -> slack estimate {r['slack_fmax_ghz']} GHz; "
          f"closed at {r['closed_period_ns']} ns ({r['closed_fmax_ghz']} GHz, setup slack {r['closed_setup_slack_ns']}); "
          f"fails at {r['failed_period_ns']} ns: {r['failed_because']}; PLL step {r['pll_ghz']} GHz")
EOF
chmod 644 outputs/fmax.csv outputs/fmax_runs.csv 2>/dev/null

if [ -n "${RESULTS_DIR:-}" ] && [ -s outputs/fmax.csv ]; then
    mkdir -p "$GENASM_ROOT/$RESULTS_DIR"
    cp outputs/fmax.csv outputs/fmax_runs.csv "$GENASM_ROOT/$RESULTS_DIR/"
    chmod 644 "$GENASM_ROOT/$RESULTS_DIR/fmax.csv" "$GENASM_ROOT/$RESULTS_DIR/fmax_runs.csv"
    echo "[fmax] copied fmax.csv and fmax_runs.csv to $RESULTS_DIR/"
fi
exit "$rc_all"
