#!/usr/bin/env python3
"""Area, power and energy of the M1 chip against GenASM's Table 1, scaled to 16 nm (M3 task H3-2, D-015).

    python3 -I eval/compare_genasm.py --results results/m3

Reads chip_area.csv and chip_power.csv (make results), power_workloads.csv and workloads.csv (L3-2) and
throughput.csv (S3-2) from --results; writes compare_genasm.csv there.

GenASM (Senol Cali et al., MICRO 2020), Table 1: 28 nm low-power process, 1 GHz, one vault.
  GenASM-DC (64 PEs) 0.049 mm2, 33 mW; DC-SRAM (8 KB) 0.013 mm2, 9 mW. M1 has these two rows only.

Scaling: A. Stillmaker and B. Baas, "Scaling equations for the accurate prediction of CMOS device
performance from 180 nm to 7 nm", Integration 58 (2017) 74-81, as D-015 fixes it.
  Area    Table 3 (ITRS geometric sizes) with the method of Table 4: the area factor between two nodes
          is the geometric mean of the ratios of (minimum feature size)^2, (metal-1 half pitch)^2 and
          the 4-transistor logic gate size. 28 nm is not in the paper: its half pitch and gate size
          are interpolated linearly in log(size) against log(node) between 32 and 20 nm. 16 nm is
          in the paper (the 2013 ITRS "16/14" node).
  Energy  Eq. (6) with Table 5: EnergyFactor = ae2 V^2 + ae1 V + ae0, and E_x = E_y * EF_x / EF_y
          (Eq. 9). Each paper node at its nominal VDD of Table 2 (32 nm 0.97 V, 20 nm 0.9 V); 28 nm is
          interpolated in log(EF) against log(node) between them. Our 16 nm at 0.8 V, the voltage of
          our power numbers (func_typ_tt25, tt0p8v25c). Two device families, because neither matches
          exactly: "hp" (high-k HP 32 nm, multi-gate HP 20 and 16 nm) and "lp" (high-k LP 32 nm,
          multi-gate LSTP 20 and 16 nm; GenASM's process is low-power).
  Power   Both designs run at 1 GHz, so power scales with energy per cycle (Eq. 9). Eq. (10)'s
          PowerFactor models mostly standby power (1 MHz) and is not used. Leakage is 2 % of ours.
"""

import argparse
import csv
import math
import os
import sys

# Stillmaker and Baas 2017, Table 3: node -> (minimum feature size nm, metal-1 half pitch nm, 4T gate um2)
SIZES = {32: (32, 45, 0.71), 20: (20, 32, 0.35), 16: (16, 40, 0.248)}
# Table 2: nominal VDD (V)
VNOM = {32: 0.97, 20: 0.9, 16: 0.86}
# Table 5, energy coefficients (ae2, ae1, ae0) of Eq. (6)
ENERGY = {
    "hp": {32: (0.8367, -0.4341, 0.1701), 20: (0.373, -0.1582, 0.04104), 16: (0.2958, -0.1241, 0.03024)},
    "lp": {32: (0.9559, -0.7823, 0.471), 20: (0.2632, -0.14, 0.06841), 16: (0.2139, -0.1187, 0.05639)},
}
OUR_V = 0.8

# GenASM Table 1 (28 nm, 1 GHz)
G_DC_MM2, G_DC_MW = 0.049, 33.0
G_SRAM_MM2, G_SRAM_MW = 0.013, 9.0
# GenASM section 10.5 DC cycle model: P PEs of w bits
G_P, G_W = 64, 64


def interp_log(node, n_hi, n_lo, v_hi, v_lo):
    """Interpolate v linearly in log(v) against log(node) between nodes n_hi > node > n_lo."""
    t = (math.log(n_hi) - math.log(node)) / (math.log(n_hi) - math.log(n_lo))
    return math.exp(math.log(v_hi) * (1 - t) + math.log(v_lo) * t), t


def sizes28():
    hp, t = interp_log(28, 32, 20, SIZES[32][1], SIZES[20][1])
    gate, _ = interp_log(28, 32, 20, SIZES[32][2], SIZES[20][2])
    return (28, hp, gate), t


def area_factor(a, b):
    """Area at node a over area at node b, as Table 4 computes it from Table 3's sizes."""
    r = (a[0] / b[0]) ** 2 * (a[1] / b[1]) ** 2 * (a[2] / b[2])
    return r ** (1 / 3)


def ef(coef, v):
    a2, a1, a0 = coef
    return a2 * v * v + a1 * v + a0


def read_csv(path):
    if not os.path.isfile(path):
        return []
    with open(path, newline="") as f:
        return list(csv.DictReader(l for l in f if l.strip() and not l.startswith("#")))


def pick(rows, key, name, col):
    for r in rows:
        if r.get(key) == name and r.get(col) not in (None, ""):
            return float(r[col])
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--results", required=True)
    a = ap.parse_args()
    R = lambda n: os.path.join(a.results, n)
    area, power = read_csv(R("chip_area.csv")), read_csv(R("chip_power.csv"))
    wpow, wmeas, thr = read_csv(R("power_workloads.csv")), read_csv(R("workloads.csv")), read_csv(R("throughput.csv"))
    if not area or not power or not wpow or not wmeas:
        sys.exit("[compare_genasm] needs chip_area.csv, chip_power.csv, power_workloads.csv and workloads.csv")

    # ---------------------------------------------------------------- factors
    # The method must reproduce the paper's own Table 4 entries (printed to two significant figures).
    for a_node, b_node, printed in ((32, 16, 2.4), (20, 16, 1.1)):
        got = area_factor(SIZES[a_node], SIZES[b_node])
        if f"{got:.2g}" != f"{printed:.2g}":
            sys.exit(f"[compare_genasm] area factor {a_node} -> {b_node} nm is {got:.3f}, Table 4 prints {printed}")
    s28, t28 = sizes28()
    a_f = area_factor(s28, SIZES[16])                      # area(28) / area(16)
    e_f = {}
    for fam, c in ENERGY.items():
        ef28, _ = interp_log(28, 32, 20, ef(c[32], VNOM[32]), ef(c[20], VNOM[20]))
        e_f[fam] = (ef28, ef(c[16], OUR_V), ef(c[16], VNOM[16]))   # EF(28 nominal), EF(16, 0.8 V), EF(16 nominal)
    k_e = {fam: v[1] / v[0] for fam, v in e_f.items()}     # energy(16 nm, 0.8 V) / energy(28 nm)

    # ---------------------------------------------------------------- ours
    um2 = lambda b: pick(area, "block", b, "area_um2")
    o_logic = (um2("dc_array") + um2("dc_ctrl")) / 1e6
    o_sram = um2("dc_sram") / 1e6
    o_sram_macros = um2("dc_sram_macros") / 1e6
    rec = lambda b: pick(power, "block", b, "power_mw")
    w = lambda name, col: pick(wpow, "workload", name, col)
    m = lambda name, col: pick(wmeas, "workload", name, col)

    def acc_mw(name):
        return w(name, "dc_array_mw") + w(name, "dc_ctrl_mw") + w(name, "dc_sram_mw")

    # Full-utilization estimate: S70 and T16K have the same k (6) and differ only in how busy the array
    # is (32.8 and 38.4 %); extrapolate the accelerator's power linearly in utilization to 100 %.
    u1, u2 = m("S70", "utilization"), m("T16K", "utilization")
    p1, p2 = acc_mw("S70"), acc_mw("T16K")
    slope = (p2 - p1) / (u2 - u1)
    p_full = p1 + slope * (1 - u1)

    rows = []

    def row(item, unit, g28, kind, ours, ours_src, note=""):
        out = {"item": item, "unit": unit, "genasm_28nm": g(g28)}
        for fam in ("hp", "lp"):
            if g28 is None:
                s = None
            elif kind == "area":
                s = g28 / a_f
            elif kind == "energy":
                s = g28 * k_e[fam]
            else:
                s = g28
            out[f"genasm_16nm_{fam}"] = g(s)
            out[f"ours_over_genasm_{fam}"] = g(ours / s, 3) if (s and ours is not None) else ""
        out.update({"ours_16nm": g(ours), "ours_source": ours_src, "note": note})
        rows.append(out)

    row("area: DC logic (GenASM-DC 64 PEs; ours DC array + dc_ctrl)", "mm2", G_DC_MM2, "area", o_logic,
        "chip_area.csv dc_array + dc_ctrl")
    row("area: DC-SRAM 8 KB", "mm2", G_SRAM_MM2, "area", o_sram, "chip_area.csv dc_sram",
        f"8 TS6 1 KB macros take {o_sram_macros:.4f} mm2; GenASM used an SRAM compiler")
    row("area: DC logic + DC-SRAM (the accelerator)", "mm2", G_DC_MM2 + G_SRAM_MM2, "area", o_logic + o_sram,
        "chip_area.csv accelerator")
    for name in ("S70", "L80", "T16K"):
        row(f"power: DC logic, {name} workload", "mW", G_DC_MW, "energy",
            w(name, "dc_array_mw") + w(name, "dc_ctrl_mw"), "power_workloads.csv dc_array + dc_ctrl",
            f"ours at {m(name, 'utilization') * 100:.1f} % array utilization; GenASM's from their model")
        row(f"power: DC-SRAM, {name} workload", "mW", G_SRAM_MW, "energy", w(name, "dc_sram_mw"),
            "power_workloads.csv dc_sram")
        row(f"power: accelerator, {name} workload", "mW", G_DC_MW + G_SRAM_MW, "energy", acc_mw(name),
            "power_workloads.csv dc_array + dc_ctrl + dc_sram")
    row("power: accelerator, record (m1_pll)", "mW", G_DC_MW + G_SRAM_MW, "energy",
        rec("dc_array") + rec("dc_ctrl") + rec("dc_sram"), "chip_power.csv dc_array + dc_ctrl + dc_sram")
    row("energy per busy DC cycle, S70 (measured, includes the idle cycles' energy)", "pJ",
        G_DC_MW + G_SRAM_MW, "energy", w("S70", "dc_energy_per_busy_cycle_pj"),
        "power_workloads.csv dc_energy_per_busy_cycle_pj",
        "GenASM: 42 mW at 1 GHz = 42 pJ per cycle, array busy every cycle")
    row("energy per DC cycle at full utilization (estimate)", "pJ", G_DC_MW + G_SRAM_MW, "energy", p_full,
        "power_workloads.csv: S70 and T16K extrapolated linearly in utilization to 100 %",
        f"{p1:.2f} mW at {u1 * 100:.1f} %, {p2:.2f} mW at {u2 * 100:.1f} %: {slope / 100:.3f} mW per point")
    for name, k in (("S70", 6), ("L80", 16)):
        gc = 64 * (64 + k) * k / (G_P * G_W)
        oc = m(name, "dc_cycles_per_task")
        row(f"DC cycles per task, {name} (m = 64, k = {k})", "cycles", gc, "same", oc,
            "workloads.csv dc_cycles_per_task", "GenASM: m(m+k)k/(P w), section 10.5, no windows")
        row(f"DC energy per task at the array rate, {name}", "pJ", (G_DC_MW + G_SRAM_MW) * gc, "energy",
            p_full * oc, "full-utilization estimate x DC cycles per task",
            "GenASM: 42 pJ per cycle x its model's cycles")

    fac = [
        f"# Scaling (Stillmaker and Baas 2017, D-015): area(28 nm) / area(16 nm) = {a_f:.4f}; 28 nm interpolated "
        f"between 32 and 20 nm at t = {t28:.4f} in log(node) (half pitch {s28[1]:.2f} nm, gate {s28[2]:.4f} um2)",
    ]
    for fam in ("hp", "lp"):
        ef28, ef16, ef16n = e_f[fam]
        fac.append(f"# energy {fam}: EF(28 nm, interpolated at nominal VDD) = {ef28:.4f}; EF(16 nm, 0.8 V) = {ef16:.4f} "
                   f"(at its nominal 0.86 V: {ef16n:.4f}); energy and power at 1 GHz scale by {k_e[fam]:.4f}")
    fac.append("# GenASM: Senol Cali et al., MICRO 2020, Table 1 (28 nm LP, 1 GHz). Ours: the run of record and "
               "Lixuan's gate-level workload power (power_workloads.csv). Written by eval/compare_genasm.py.")
    out = R("compare_genasm.csv")
    with open(out, "w", newline="") as f:
        for line in fac:
            f.write(line + "\n")
        wr = csv.DictWriter(f, fieldnames=list(rows[0]))
        wr.writeheader()
        wr.writerows(rows)
    os.chmod(out, 0o644)
    for line in fac:
        print(line[2:])
    for r in rows:
        print(f"  {r['item']}: GenASM {r['genasm_28nm']} -> {r['genasm_16nm_hp']} (hp) / {r['genasm_16nm_lp']} (lp) "
              f"{r['unit']}; ours {r['ours_16nm']} = {r['ours_over_genasm_hp']}x / {r['ours_over_genasm_lp']}x")


def g(x, nd=4):
    return "" if x is None else f"{x:.{nd}g}"


if __name__ == "__main__":
    main()
