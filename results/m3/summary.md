# M3 results: evaluation of the M1 chip `genasm_top`

**Status: draft, 2026-12-15 01:30.** This file is M3 task S3-3 ([docs/milestones/M3.md](../../docs/milestones/M3.md)).
The scope is D-015: the final chip is M1, unchanged. Each section names the task that fills it in. Rows marked
**pending** wait for Lixuan (L3-1, L3-2) or Haseeb (H3-1, H3-2), and the numbers freeze at 17:00 on 2026-12-15.

Every CSV in this directory comes from a script in the repository:

| File | Script | From |
|---|---|---|
| `chip_area.csv`, `area_hier.csv`, `chip_timing.csv`, `chip_paths.csv`, `chip_power.csv`, `stage_runtime.csv`, `chip_checks.csv`, `chip_meta.csv` | `make results MS=m1 DESIGN=genasm_top SRC_RUNS=$HOME/ASOC/Project/GenASM-16nm/runs/m1 RESULTS_DIR=results/m3` (`eval/collect.sh`, `eval/collect.py`) | the run of record, read only |
| `throughput.csv`, `throughput_sweep.csv`, `throughput_check.csv` | `python3 -I eval/throughput.py --results results/m3 --check-pairs <m1_dc_regress pairs> --check-log <its xrun.log>` | the model of spec §4.5, the areas and power above, and the M1 regression's measured times |
| `submission.md5` | by hand, checked with `md5sum -c` | the submitted files |
| `edlib.csv` | **pending** (L3-1, `baselines/cpu/`) | `ecs04` |
| `workloads.csv`, `power_workloads.csv` | **pending** (L3-2, `verif/chip/m1_power`) | Lixuan's clone at 9da33cf |
| `fmax.csv` | **pending** (H3-1, `make fmax`) | the run of record |
| `compare_genasm.csv` | **pending** (H3-2) | the CSVs above and GenASM's Table 1 |

## The chip and the submitted files

The chip is `genasm_top` at tag `m1`. All its sign-off numbers are in [results/m1/summary.md](../m1/summary.md),
which come from the run at `d65b623` in `sg9109`'s `~/ASOC/Project/GenASM-16nm`. `make results` reads that run again,
and every value agrees with `results/m1/summary.md`, with one difference. The signal pads add up to 51,169 µm² from
`area.rpt`, because each pad wrapper holds one to four small cells besides the pad. The M1 summary gives 31 × 1,650 =
51,154.

[submission.md5](submission.md5) has the GDS and the LVS netlist that went to the course. The GDS was written from
the filled OASIS of record, and Calibre DRC (0 of 2299 checks), antenna (0 of 48) and LVS (CORRECT) were run again
on the GDS itself. Our LVS boxes our SRAM macro `TS6N16ADFPCLLLVTA128X64M4FWSHOD`; without that box the result is
INCORRECT.

`chip_checks.csv` lists every PASS/FAIL line of every stage summary of the run: 76 lines, 0 FAIL.

## Workloads (D-015)

| Name | m | n | k | Use case |
|---|---|---|---|---|
| `S70` | 64 | 70 | 6 | short-read filter: only the text that can change the result |
| `L80` | 64 | 80 | 16 | one 64-base window of a long read at 10 to 15 % error |
| `T16K` | 64 | 16384 | 6 | the longest text, not cut by the host |

The model rows below use these nominal lengths. The measured rows use the pairs of `verif/chip/m1_power` (L3-2),
whose patterns are at most 64 bases long.

## Area (`chip_area.csv`, cell area after routing)

| Block | µm² | mm² |
|---|---|---|
| DC array (64 PEs) | 17,059 | 0.0171 |
| `dc_ctrl` | 2,365 | 0.0024 |
| DC-SRAM: 8 TS6 macros + 1,021 µm² of registers and muxes | 47,567 | 0.0476 |
| **Accelerator** (DC array + `dc_ctrl` + DC-SRAM, D-015) | **66,990** | **0.0670** |
| of which logic (DC array + `dc_ctrl`) | 19,423 | 0.0194 |
| Streams (`stream_rx`, `stream_tx`), SPI, other core logic | 2,055 | 0.0021 |
| Clocks and resets, with the PLL macro (360 × 360 µm) | 129,613 | 0.1296 |
| Signal pads (31) | 51,169 | 0.0512 |
| All cells | 249,841 | 0.2498 |
| Core box / die | 1,656,183 / 2,838,793 | 1.656 / 2.839 |

The DC-SRAM holds 8 KB, and M1 uses all of it: two task slots × 16,384 bases × 2 bits. The 8 macros take 46,546 µm²,
which is 70 % of the accelerator.

## Frequency (`chip_timing.csv`, `chip_paths.csv`; H3-1 pending)

Worst setup slack at 1 GHz: +0.044 ns at `ss0p72v125c`, +0.074 ns at `ss0p72vm40c`. The 50 worst setup paths of
both func views are full-cycle `clk_pll` paths (edge gap 1.000 ns). All of them run from `stream_rx` `state_q[2]` to
the `dc_ctrl` bitmask flops `pm_q`, at +0.044 to +0.066 ns (`ss0p72v125c`). The slack-derived limit 1 / (T − WNS)
therefore applies to them: **1.046 GHz** at `ss0p72v125c` and 1.080 GHz at `ss0p72vm40c`. H3-1 confirms it with STA
at that period, where the fixed `set_max_delay` constraints of the CDC paths also count. The frequency of record stays
1 GHz (D-015).

## Power (`chip_power.csv`; L3-2 pending)

Of record: **34.87 mW** at `func_typ_tt25` with the gate-level activity of `m1_pll`. That is 188 tasks back to back at
1 GHz in 162.4 µs, or 30.1 nJ per task on that mix. The DC array takes 25.30 mW, `dc_ctrl` 3.11, the DC-SRAM 2.56, the
pads 0.69, the streams 0.81, SPI 0.25 and the rest 2.13. The accelerator blocks together take 30.97 mW. The PLL's
library reports 0.01 mW, so the PLL is effectively not in the total.

**Pending (L3-2):** the power of `S70` and `T16K` with their own gate-level activity.

## Throughput (`throughput.csv`, `throughput_sweep.csv`, `throughput_check.csv`)

**The model against the measurement.** The model is that of spec §4.5, with two task slots, and with the loader taking
one token per core cycle. The 845 tasks of `m1_dc_regress` were sent back to back in the RTL simulation:

| Mode | Model (ns per task) | Measured (ns per task) | Measured over model |
|---|---|---|---|
| PLL, 1 GHz core (stream-bound) | 418 | 440 | +5.3 % |
| bypass, 25 MHz core (array-bound) | 6,971 | 7,587 | +8.8 % |

The model leaves out CDC latency and per-task hand-offs: about 22 ns per task in PLL mode, and about 15 core cycles in
bypass. **Pending (L3-2):** the same check on the D-015 workloads.

**The workloads** (model, 1 GHz core, 100 MHz stream):

| Workload | Load | DC run | Chip tasks/s (stream-bound) | Core tasks/s (array) | Array busy | Energy per task (34.87 mW of record) |
|---|---|---|---|---|---|---|
| `S70` | 420 ns | 140 ns | 2.38 M | 7.14 M | 33 % | 14.6 nJ |
| `L80` | 440 ns | 150 ns | 2.27 M | 6.67 M | 34 % | 15.3 nJ |
| `T16K` | 41.2 µs | 16.45 µs | 24.3 K | 60.8 K | 40 % | 1,437 nJ |

The 8-bit input stream bounds every workload. "Core" is the array fed at its own rate: this is GenASM's assumption
of in-memory bandwidth, not something this chip can do through its pads. The energy per task uses the power of
record, which was measured on another workload, until L3-2's numbers replace it.

| Per mm² | Chip tasks/s per mm² of the accelerator | per mm² of the core box | Core tasks/s per mm² of the accelerator |
|---|---|---|---|
| `S70` | 35.5 M | 1.44 M | 107 M |
| `L80` | 33.9 M | 1.37 M | 99.5 M |
| `T16K` | 0.36 M | 0.015 M | 0.91 M |

**The 16-bit input of D-013.** With a 16-bit stream, loading takes half as many stream cycles: 210 ns for `S70`,
220 ns for `L80` and 20.6 µs for `T16K`. Every workload is still stream-bound, and the chip rate doubles: 4.76 M,
4.54 M and 48.5 K tasks/s. The array would then be busy 67 %, 68 % and 80 % of the time. A 16-bit stream needs 8 more
signal pads (39); the pads already set the die (D-014). No RTL change in M3 (D-015).

**GenASM's cycle model** (section 10.5 of the paper), for the same (m, k):

| Workload | Ours, per task (n + 70) | GenASM, m(m+k)k / (P·w) | GenASM, windowed |
|---|---|---|---|
| `S70` | 140 | 6.6 | 10.5 |
| `L80` | 150 | 20 | 32 |
| `T16K` | 16,454 | 6.6 | 10.5 |

GenASM's model divides the bitvector work by the 64 PEs, so it is reached only when all 64 PEs are busy. Our
`dc_ctrl` keeps one task in the array at a time:
- k + 1 of the 64 PEs compute (7 for `S70`);
- each task costs 70 cycles of fill, drain and result besides its n text bases.

GenASM's model also takes the text to be m + k long, as a host that cuts the text to the bases that matter would
send (D-012). On cycles per task we therefore do not reproduce GenASM's numbers. This was the proposal's success
criterion for the aligner. The report says so (§9.5, §9.8).

## Comparison with GenASM's Table 1 (H3-2 pending)

GenASM's numbers are at 28 nm, not scaled. Ours are at 16 nm. Scaling follows D-015 (Stillmaker and Baas), done in
H3-2.

| | GenASM, 28 nm | Ours, 16 nm |
|---|---|---|
| DC logic (GenASM-DC, 64 PEs / our DC array + `dc_ctrl`) | 0.049 mm², 33 mW | 0.0194 mm², 28.4 mW |
| DC-SRAM (8 KB) | 0.013 mm², 9 mW | 0.0476 mm², 2.56 mW |
| Sum | 0.062 mm², 42 mW | 0.0670 mm², 31.0 mW |

- Our SRAM is 3.7 times GenASM's area for the same 8 KB. The PDK has fixed 1 KB macros and no SRAM compiler (plan,
  finding 1).
- Our power is at stream-bound utilization: the array is busy about a third of the time (`m1_pll`). GenASM's is
  from their model. H3-2 compares energy per busy DC cycle.

## Edlib (L3-1 pending)

`edlib.csv`: SHW mode with the task's k, on `ecs04` (Xeon Gold 6338N), 1 process and N processes, per workload. It
also gives the agreement with the C model on every FILTER pair, and the false-accept and false-reject rates against
Edlib.

## Not compared, and why (D-015)

- **GACT (Darwin) and Minimap2.** Both are aligners. The M1 chip returns an edit distance, not an alignment, so
  these were M2's comparisons. GenASM's published comparisons with them are cited in the report.
- **Shouji's data sets.** Their patterns are 100 and 250 bases long; M1 takes at most 64 (D-012). Shouji's and
  GenASM's accuracy numbers are cited. Our accuracy is measured against Edlib (L3-1).
- **Throughput for 100 to 250 bp and 1 to 10 kbp reads** (proposal §8): not possible with patterns of at most 64
  bases. `throughput_sweep.csv` gives the rate per text length, 64 to 16,384 bases.

## Where each number comes from

| Numbers | Run |
|---|---|
| Area, timing, paths, power of record, stage times, checks | the run of record: `d65b623`, `~/ASOC/Project/GenASM-16nm` (`sg9109`, `ecs04`), 2026-12-14 |
| Model check | `m1_dc_regress` RTL simulation in `sg9109`'s `genasm-n16` (2026-12-11, RTL of `m1-rtl-v1`) and in the E1-3 run (same pairs, same result): 440 ns and 7,587 ns per task |
| Submitted GDS | `genasm-n16/runs/submit_m1`, 2026-12-14 |
| Workload power (pending) | Lixuan's clone at 9da33cf: same RTL and flow as the run of record, same worst slacks, not the same layout |
| Edlib (pending) | `ecs04`, with the load at the time of each run |
