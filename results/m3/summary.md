# M3 results: evaluation of the M1 chip `genasm_top`

**Status: draft, 2026-12-15 10:00.** This file is M3 task S3-3 ([docs/milestones/M3.md](../../docs/milestones/M3.md)).
The scope is D-015: the final chip is M1, unchanged. Each section names the task that fills it in. Lixuan's L3-1 and
L3-2 are in. Rows marked **pending** wait for Haseeb (H3-1, H3-2), and the numbers freeze at 17:00 on 2026-12-15.

Every CSV in this directory comes from a script in the repository:

| File | Script | From |
|---|---|---|
| `chip_area.csv`, `area_hier.csv`, `chip_timing.csv`, `chip_paths.csv`, `chip_power.csv`, `stage_runtime.csv`, `chip_checks.csv`, `chip_meta.csv` | `make results MS=m1 DESIGN=genasm_top SRC_RUNS=$HOME/ASOC/Project/GenASM-16nm/runs/m1 RESULTS_DIR=results/m3` (`eval/collect.sh`, `eval/collect.py`) | the run of record, read only |
| `throughput.csv`, `throughput_sweep.csv`, `throughput_check.csv` | `python3 -I eval/throughput.py --results results/m3 --check-pairs <m1_dc_regress pairs> --check-log <its xrun.log>` | the model of spec §4.5; the areas and power above; `workloads.csv` and `power_workloads.csv`; the M1 regression's measured times |
| `submission.md5` | by hand, checked with `md5sum -c` | the submitted files |
| `edlib.csv` | `bash baselines/cpu/run_edlib.sh` (L3-1) | Lixuan, on `ecs05` |
| `workloads.csv` | `make sim MS=m1 TEST=m1_power`, then `eval/workloads_csv.py` (L3-2) | RTL simulation in Lixuan's clone |
| `power_workloads.csv` | `make gls MS=m1 DESIGN=genasm_top GLS_TEST=m1_power CORNER=setup_ssm40 ACTIVITY=1`, `make power` per activity file, then `eval/power_workloads_csv.py` (L3-2) | Lixuan's clone, routed netlist of 9da33cf |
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

The pairs come from `verif/chip/m1_power/workloads.sh` (L3-2), with `gen_pairs.py` at error rates 0, 2, 5, 10 and
15 % and seeds 8100, 8200 and 8300. Every pattern has exactly 64 bases and every text exactly n: the script keeps only
the pairs whose pattern came out at 64 bases, so every task has the m of the model. k is fixed per workload, so at
10 and 15 % some pairs have more than k errors and are rejected, as in a real filter.

| Name | Chip test (`m1_power`) | Edlib (`edlib.csv`) |
|---|---|---|
| `S70`, `L80` | 100 pairs per rate: 500 tasks | 2,000 per rate: 10,000 pairs |
| `T16K` | 2 per rate: 10 tasks | 20 per rate: 100 pairs |

The chip's pairs are the first ones of Edlib's.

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

## Power (`chip_power.csv`, `power_workloads.csv`)

Of record: **34.87 mW** at `func_typ_tt25` with the gate-level activity of `m1_pll`. That is 188 tasks back to back at
1 GHz in 162.4 µs, or 30.1 nJ per task on that mix. The DC array takes 25.30 mW, `dc_ctrl` 3.11, the DC-SRAM 2.56, the
pads 0.69, the streams 0.81, SPI 0.25 and the rest 2.13. The accelerator blocks together take 30.97 mW. The PLL's
library reports 0.01 mW, so the PLL is effectively not in the total.

**The workloads** (L3-2). `m1_power` ran at gate level with SDF (`setup_ssm40`, 1 GHz core) on the routed netlist of
9da33cf in Lixuan's clone: PASS, 1,010 results equal to the model, no timing violation. Voltus then ran at
`func_typ_tt25` with each workload's activity, with all 49,758 nets annotated each time:

| Activity | Total | DC array | `dc_ctrl` | DC-SRAM | Window, tasks | Energy per task | DC energy per busy cycle |
|---|---|---|---|---|---|---|---|
| `S70` | 35.08 mW | 25.41 | 3.09 | 2.53 | 215.2 µs, 500 | 15.1 nJ | 94.7 pJ |
| `L80` | 35.42 mW | 25.77 | 3.10 | 2.53 | 225.2 µs, 500 | 16.0 nJ | 93.7 pJ |
| `T16K` | 35.23 mW | 25.57 | 3.20 | 2.62 | 428.6 µs, 10 | 1,510 nJ | 81.8 pJ |
| `m1_pll` (record) | 34.87 mW | 25.30 | 3.11 | 2.56 | 162.4 µs, 188 | 30.1 nJ | – |

- **The power does not follow the utilization.** All four activities are within 2 % of each other, while the array is
  busy for 33 to 38 % of the cycles. "DC energy per busy cycle" (DC array + `dc_ctrl` + DC-SRAM, power × window /
  `DC_CYCLES`) therefore includes the energy of the idle cycles. The full-utilization power (H3-2) is not the measured
  power divided by the utilization.
- 80 % of the total is internal power (28.1 of 35.1 mW for `S70`). The DC array takes 25.4 mW of it.
- Energy per task is power × window / tasks (D-015). It is 30.1 nJ for `m1_pll` because that test's mix holds
  longer tasks: WINDOW tasks and corner cases with texts of up to 5,000 bases.
- The netlist is from Lixuan's clone at 9da33cf, not the run of record. It has the same RTL and flow, and the same
  worst slacks (M1.md L1-7).

## Throughput (`throughput.csv`, `throughput_sweep.csv`, `throughput_check.csv`)

**The model against the measurement.** The model is that of spec §4.5, with two task slots, and with the loader taking
one token per core cycle. The 845 tasks of `m1_dc_regress` were sent back to back in the RTL simulation:

| Mode | Model (ns per task) | Measured (ns per task) | Measured over model |
|---|---|---|---|
| PLL, 1 GHz core (stream-bound) | 418 | 440 | +5.3 % |
| bypass, 25 MHz core (array-bound) | 6,971 | 7,587 | +8.8 % |

The model leaves out CDC latency and per-task hand-offs: about 22 ns per task in PLL mode, and about 15 core cycles in
bypass. On the D-015 workloads, `m1_power` (L3-2) measured the steady state, the mean time between two results, in RTL
simulation. The gate-level run gives the same numbers:

| Workload | Model (ns per task) | Measured, steady state | Measured over model |
|---|---|---|---|
| `S70` | 420.2 | 430 | +2.3 % |
| `L80` | 440.2 | 450 | +2.2 % |
| `T16K` | 41,216 | 41,210 | −0.02 % |

The 10 ns on `S70` and `L80` is one stream cycle per task. Exit item 8 (within 10 %) passes.

**The workloads** (1 GHz core, 100 MHz stream). Load, DC run and core rate are the model's. The chip rate is measured:
tasks / window, from the first header byte to the last result. Energy uses each workload's own power.

| Workload | Load | DC run | Chip tasks/s, measured (model) | Core tasks/s (array) | Array busy, measured | Energy per task | Tasks per joule |
|---|---|---|---|---|---|---|---|
| `S70` | 420 ns | 140 ns | 2.32 M (2.38 M) | 7.14 M | 32.8 % | 15.1 nJ | 66 M |
| `L80` | 440 ns | 150 ns | 2.22 M (2.27 M) | 6.67 M | 33.5 % | 16.0 nJ | 63 M |
| `T16K` | 41.2 µs | 16.45 µs | 23.3 K (24.3 K) | 60.8 K | 38.4 % | 1,510 nJ | 0.66 M |

The 8-bit input stream bounds every workload. "Core" is the array fed at its own rate: this is GenASM's assumption
of in-memory bandwidth, not something this chip can do through its pads. `T16K`'s window of 10 tasks ends with a
whole DC run, so its measured rate is 4 % under its steady state (24.3 K). The chip's counter `DC_CYCLES` counts
n + 71 cycles per task with a task in the runner (141, 151, 16,455), one more than `LAST_CYCLES`, which ends at the
result; from it the core rate is 7.09 M, 6.62 M and 60.8 K.

| Per mm² (measured chip rate) | Chip tasks/s per mm² of the accelerator | per mm² of the core box | Core tasks/s per mm² of the accelerator |
|---|---|---|---|
| `S70` | 34.7 M | 1.40 M | 107 M |
| `L80` | 33.1 M | 1.34 M | 99.5 M |
| `T16K` | 0.35 M | 0.014 M | 0.91 M |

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
- Our power is at stream-bound utilization: the array is busy about a third of the time. GenASM's is from their
  model. H3-2 compares energy per busy DC cycle. The workload runs show that our power hardly changes with the
  utilization (see Power), so it must not be scaled up by 1 / utilization.

## Edlib (`edlib.csv`, L3-1)

Edlib v1.2.7 (ec2310e), built by `baselines/cpu/run_edlib.sh` with `g++ -O3`, in SHW mode with the workload's k,
distance only. It ran on `ecs05`, not `ecs04` as planned, because `ecs04` was not reachable from Lixuan's session.
`ecs05` has the same processor (Xeon Gold 6338N, 2.2 GHz, 2 × 32 cores). Processes were pinned to separate cores of
socket 0. The 1-minute load was 5 to 9 during the runs (per row in the CSV).

**Correctness and filter accuracy.** Edlib's distance equals the C model's on all 20,573 pairs: the 425 FILTER pairs
of the M1 regression, the 48 corner cases (texts up to 16,384) and the 20,100 workload pairs. With Edlib as ground
truth, the filter's decision (ed ≤ k) has **0 false accepts and 0 false rejects** on every set. The rates are the C
model's. The chip returned the model's result on every task it ran (the 1,010 workload tasks of L3-2 and the M1
regression), so on those pairs they are also the chip's. Accepted: 7,827 of 10,000 `S70` pairs, 9,995 of
10,000 `L80` pairs and 78 of 100 `T16K` pairs.

**Throughput** (tasks/s, all error rates together; per rate, Edlib varies by at most 11 %):

| Workload | Edlib, 1 process | 12 processes | 32 processes (one socket) | Chip, measured | Chip over 1 process |
|---|---|---|---|---|---|
| `S70` | 583 K | 6.69 M | 18.1 M | 2.32 M | 4.0× |
| `L80` | 535 K | 6.42 M | 16.9 M | 2.22 M | 4.1× |
| `T16K` | 47.1 K | 575 K | 1.53 M | 23.3 K | 0.50× |

- On `S70` and `L80` the chip is 4× one Edlib process; one socket of 32 processes is 7.8× and 7.6× the chip.
- On `T16K` one Edlib process is 2× the chip. Edlib's time hardly grows with the text: 12× fewer tasks per second
  than `S70` for 234× the text. With k = 6 its work ends early in the text. The chip receives all 16,384 bases over
  its 100 MHz stream and runs n + 70 cycles. Cutting the text to the bases that can change the result (D-012) is
  the host's job, as `S70` assumes.

**Energy.** We cannot read the CPU's power (RAPL is root-only), so Edlib's power is an estimate from the TDP: 185 W /
32 cores = 5.78 W per process. Per joule:

| Workload | Edlib, 1 process (TDP estimate) | Chip (gate-level power) | Chip over Edlib |
|---|---|---|---|
| `S70` | 101 K | 66.2 M | ≈ 660× |
| `L80` | 92.6 K | 62.7 M | ≈ 680× |
| `T16K` | 8.15 K | 0.66 M | ≈ 81× |

Neither number includes DRAM or the host. Edlib's is a share of the TDP, not a measurement, and the report says
so.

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
| Workload throughput | `m1_power` RTL simulation in Lixuan's clone; the gate-level run gives the same numbers |
| Workload power | Lixuan's clone at 9da33cf: same RTL and flow as the run of record, same worst slacks, not the same layout |
| Edlib | `ecs05` (same CPU as `ecs04`), 2026-12-15, with the load at the time of each run |
