# Physical design flow notes

Owner: Haseeb. Task H-1 of `docs/milestones/M0.md`, extended for M1 (the `m1/genasm_top` design
and the power stage, 47d5b7c): what the flow does at each stage, which values come from TSMC's
N16 reference (keep) and which belong to our design (change), and the legacy to Stylus command
map. It describes our flow; it does not walk through the Lab's own scripts stage by stage. The
numbers of the M0 chip are in `results/m0/summary.md`; the floorplan values are in spec §7.

## 1. What is where

| Path | What it does |
|---|---|
| `flow/common/tech.tcl` | every N16 cell name, layer, rule name and supply number the flow uses. Edit only this file when the PDK disagrees |
| `flow/common/design_config.tcl` | per design (`<ms>/<design>`): top, filelist, modes and SDCs, views, die and margins, macros, pads, bumps, power blocks; `CFG_DEFAULT_DESIGN` is the chip of each milestone |
| `flow/common/mmmc.tcl` | the 5 corners of D-004 times the design's constraint modes; shared by Genus, Innovus and Tempus |
| `flow/common/preflight.tcl` | plain `tclsh`, no license: checks `tech.tcl` and `design_config.tcl` against the real LEFs, libraries and RTL before any tool starts |
| `flow/common/procs.tcl`, `setup.tcl`, `stage.sh`, `query.tcl` | shared helpers: gates, summaries, filelist reader, log checks |
| `flow/syn/` | Genus |
| `flow/pnr/` | Innovus in Stylus mode, eight steps with a saved database after each; `chip_procs.tcl` holds the pad ring, bumps, RDL and PLL supplies |
| `flow/rc/`, `flow/sta/` | Quantus SPEF per RC corner; Tempus, all views, SDF |
| `flow/power/` | Voltus: static power at `typ_tt25`, total and per block |
| `flow/pv/` | Calibre: dummy fill, DRC and antenna, LVS |
| `flow/lec/`, `flow/gls/` | Conformal and gate-level simulation (Lixuan) |
| `flow/pnr/run_fp_study.sh`, `fp_study.tcl`, `flow/common/fp_study.tcl` | macro floorplan study (`make fpstudy`, spec §7.3) |

Designs, `MS=m0`: `pc0_core` (core only: one SRAM, an LFSR, 4 ports), `pc_top` (the M0 chip),
`fp_study_top` (placeholder netlist for the floorplan study, synthesis and `make fpstudy` only).
`MS=m1`: `genasm_top` (the M1 chip, spec §7.4).

## 2. Running it

```sh
source env/setup.csh      # tcsh; env/setup.sh for bash
make check-env
make signoff MS=m1 DESIGN=genasm_top     # syn pnr lec rc sta fill drc lvs
make power   MS=m1 DESIGN=genasm_top     # after pnr and rc; not part of signoff
```

The M0 chip is `MS=m0 DESIGN=pc_top`, the defaults.

- Every stage runs the preflight first where it matters (`syn`, `pnr`, `fpstudy`) and stops if
  it fails. `tclsh flow/common/preflight.tcl` runs it alone in a few seconds.
- Outputs go to `runs/<ms>/<stage>/<design>/` with `logs/`, `reports/`, `outputs/` and, for
  P&R, `dbs/` (the floorplan study uses `runs/<ms>/fpstudy/<arrangement>/`). Each stage writes
  `reports/summary.rpt` with one PASS/FAIL/INFO line per check and exits nonzero on a FAIL or a
  Tcl error. `syn`, `pnr`, `rc`, `sta` and `power` also fail on a tool error line that is not listed in
  `flow/<stage>/waivers.txt` (one regular expression per line); the Calibre stages judge the
  result databases instead, and the floorplan study only counts error lines.
- P&R steps: `init floorplan power place cts route finish export`. `make pnr DESIGN=pc_top
  FROM=cts` reruns from `dbs/place.db`; `FROM=power TO=power` runs one step. To look at a result:
  `innovus -stylus`, then `read_db runs/m0/pnr/pc_top/dbs/route.db`.
- Keep the clone in the home directory. Under `/tmp` on `ecs04` Innovus cannot create its
  timing-graph backup directory during post-route hold optimization, and `make pnr` stops at
  once there (`PNR_ALLOW_TMP=1` runs anyway).
- Pass `MS=` and `DESIGN=` on every `make` line. Without `MS=m1` a stage runs on the M0 chip, and
  in tcsh a `setenv DESIGN` from an earlier command selects that design with no warning.

| Variable | Default | Effect |
|---|---|---|
| `PNR_LAB_COMMON` | 1 | source TSMC's `aprCommonSetting_N16.tcl` through `eval_legacy` at the start of every P&R and floorplan-study session |
| `PNR_QRC_MAP` | 0 | 1 sets `extract_rc_lef_tech_file_map` to the PDK map. Off: the map names a `VIA0` layer the qrcTechFile lacks, and Innovus 25.1 rejects it with that line (IMPEXT-1237) and without it (IMPEXT-1240). Without a map, layers are matched by name |
| `PNR_STDCELL_FMT` | ccs | `lib` loads NLDM instead (faster; the floorplan study uses it) |
| `PNR_RC_EFFORT` | medium | post-route extraction effort inside P&R |
| `RC_EFFORT` | signoff | extraction effort of `make rc` |
| `PNR_ALLOW_TMP` | 0 | 1 lets `make pnr` run under `/tmp` |
| `PV_ANTENNA` | 1 | 0 skips the Calibre antenna deck in `make drc` |
| `PV_THREADS` | 8 | Calibre threads |
| `FP_ARR` | all | arrangements `make fpstudy` runs, for example `FP_ARR=a_ring` |
| `FP_PLOT_ONLY` | 0 | 1 makes `make fpstudy` draw the floorplans and skip Innovus |
| `FROM`, `TO` | all steps | first and last P&R step of `make pnr` |
| `PREFLIGHT` | 1 | 0 skips the preflight |
| `POWER_ACTIVITY` | none | activity file for `make power` (absolute path). Without it the run is vectorless: `TECH(power_input_activity)` and `TECH(power_sequential_activity)`, both 0.2 |
| `POWER_SCOPE` | none | instance path of the top in that simulation, for example `tb/h/dut`; required with `POWER_ACTIVITY` |
| `POWER_ACTIVITY_FORMAT` | from the file name | `VCD`, `SAIF`, `FSDB`, `TCF` or `SHM` |
| `POWER_START`, `POWER_END` | whole file | time window of the activity file |
| `THREADS` | 16 | Genus, Innovus and Tempus threads |

## 3. Conventions that touch other people

- Run directories are per milestone and design: `runs/m1/syn/genasm_top/outputs/`.
- View names are `<mode>_<corner view>`: `func_setup_ssm40`, `bypass_hold_ff125`. Setup is
  checked in the ss views and hold in the ff views (D-004); `func_typ_tt25` is the power view.
- Hand-off files, in `runs/<ms>/`:
  - `syn/<design>/outputs/<top>.v`, `rtl2syn.do`, `<top>.<mode>.sdc`
  - `pnr/<design>/outputs/<top>.v` (no physical cells), `<top>.lvs.v`, `<top>.def.gz`, `<top>.gds.gz`
  - `sta/<design>/outputs/<top>.<mode>_setup_ssm40.sdf.gz` (max) and `<top>.<mode>_hold_ff125.sdf.gz` (min)
  - `fill/<design>/outputs/<top>.filled.oas.gz`: the final layout, checked by DRC and
    antenna. LVS compares `<top>.merged.oas.gz` (before fill) with `<top>.lvs.v`
  - `power/<design>/reports/power.rpt` and `power_<block>.rpt` (`CFG(power_blocks)`)
- Hierarchy is kept in synthesis (`auto_ungroup none`). The SDC's `u_clk_rst_gen/u_pll/FOUT`, the
  GLS `-defparam` on the PLL and the `*_sync_q1` flop names depend on it.
- `u_clk_rst_gen/u_clk_mux` and every other `CK*` cell instantiated in RTL are preserved;
  synthesis fails if the mux is missing afterwards.
- `make rc` runs Quantus from inside Innovus on the routed database (signoff effort, coupled),
  not standalone `qrc` with a command file.

## 4. What each stage checks

The main gates. The scripts are the full list (`gf_gate` in `flow/`, `pf_fail` in the preflight).

| Stage | FAIL if |
|---|---|
| preflight | a file, cell, site, layer, NDR or supply pin used by the flow is not in the PDK; die, margins or a macro are off the site and row grid; an odd row count; a macro is rotated by 90°, does not fit or overlaps; a pad is off grid, overlaps, or is on a side its cell variant does not allow (bus pads bit by bit, from the `H_<SIGNAL>` vector in the RTL); a bump is outside the die, a signal pad has no bump, or the PLL supply bumps are not where `TECH(pll_pg_bumps)` puts them; an instance path is not in the RTL. The AP plan (see below) |
| syn | a latch or an unresolved reference; the dont_use list matches nothing; a preserved cell is gone; negative setup slack; no netlist or LEC dofile |
| pnr | odd row count or wrong first-row orientation; a macro not at its position; no endcaps or taps; at chip level: pads, pad fillers, bumps, AP routes, PLL supply islands or their vias not as configured; open supply connections after the power step; unplaced instances; Innovus DRC or real connectivity problems, or a report whose count cannot be read; negative or missing setup or hold slack in any P&R view; missing netlist, DEF or GDS |
| rc | a SPEF is missing |
| sta | negative or missing slack in any view (including `-0.000`); a pin over the library's `max_transition`, `max_capacitance` or `max_fanout` in `reports/all_violators.rpt`, or a section of that report that cannot be read; an unconstrained endpoint that is not on the design's reviewed list (`CFG(unconstrained_ok)`), or a `check_timing` report whose endpoint records do not add up to its own count; a missing SDF |
| fill | a dummy layout or the merged layout is missing; the corner fill step did not run |
| drc | any DRC or antenna result that is not waived in `flow/pv/drc_waivers.txt` (one line: design, rule, reason); a filled layout older than the P&R GDS |
| lvs | the verdict is not CORRECT. ERC results are a warning only |
| power | no total in `reports/power.rpt`. There is no limit: the total is printed next to `CFG(power_budget_mw)` (312 mW, plan §7.2), and a block that is not found is a warning |

**AP plan (preflight, chip designs).** Before any tool starts, the preflight draws the AP shapes
the flow will make (bumps, stripes of the mesh bumps, the straps of `CFG(ap_ties)` and a straight
route per signal pad) and fails if shapes of different nets are closer than `TECH(ap_check_space)`
(2 µm), a mesh bump lies outside the core, a signal pad is more than 1 µm off the centre of its
bump or further away than the first two bump rings, a strap does not join a pad-ring bump to a
mesh bump, or a supply pad and its bump have no partner within reach. The routes of the supply
bumps are not modelled.

**Macro routing blockage.** `CFG(macro_route_block)` covers a macro with a routing blockage on
the listed layers for signal nets only. `genasm_top` uses it for M4 over the TS6 macros, whose
supply pins are on M4.

**Slew and hold repair after routing.** Tempus reads slews on long, weakly driven nets up to
19 % higher than Innovus does (0.407 ns against 0.343 ns on a PE enable with 68 loads, 2026-12-13;
P&R times with the NLDM libraries, `sta` with CCS and the Quantus SPEF). So the route step sets
`opt_drv_margin` to `TECH(drv_margin)` (0.22): Innovus repairs slews and loads to 78 % of the
library limit. After the first `opt_design -post_route -setup -hold` it runs up to
`TECH(route_fix_rounds)` (4) rounds of: `opt_design -post_route -hold` if a hold view is negative,
then `opt_design -post_route -drv`, then the hold check again (`route_hold_round<n>`,
`route_drv_round<n>` in the summary). During the hold passes of these rounds every cell is locked
to its size (`dont_touch` on the instances, released right after), so hold is fixed with delay
cells only. Without the lock the two passes undo each other: the slew pass makes the buffer of an
enable net larger, the enable arrives 70 ps earlier, and hold fixing makes the same buffer small
again. The P&R summary prints Innovus's own count of slew, load and fanout violations
(`pnr_max_*`) as a note; the `sta` stage is the gate.

**Clock source load.** `TECH(cts_source_max_cap)` limits what the source of a clock tree may
drive: `clk_pll`, the PLL's `FOUT`, 0.027 pF, which is 75 % of the library limit of 0.036 pF.
Left at `auto`, the clock tree step builds to the limit itself from its estimate before routing:
on `pc_top` it ran 184 µm of bare wire from `FOUT` to the clock mux, 0.037 pF once routed.

**Connectivity.** Every cell in this library has `VPP` on the `NW` layer and `VBB` on `PW`.
The flow ties them to `VDD`/`VSS`, and `check_connectivity` then reports each well shape as
unconnected, because no wire can reach a well layer. TSMC's Lab does not run the check, so
there is no reference setting. The gate classifies the report (`pnr_connectivity_classify`).
On supply nets it ignores well-layer pins, "regular routing with opens", a single "special
routes with opens" line per net, the ends of mesh stripes past their last crossing and the pad
ring's supply pins. Everything else, and anything on a signal net, is real and fails. At chip
level Innovus DRC markers on the forced PLL supply via stacks are ignored (`chip_drc_ignored`);
Calibre checks them.

**Antenna.** An Innovus antenna violation is a warning. The Calibre antenna deck decides.

**Unconstrained endpoints.** `sta` reads every record of `check_timing` (Tempus spreads a record
over up to three lines), and fails if the records it read do not add up to the count in the
report's own summary. A pin not on the reviewed list is written to
`reports/unconstrained_unexpected.rpt` with its views, and the path into it to
`reports/unconstrained_unexpected_paths.rpt`. The lists name instances, not pin kinds, so that a
new flop cleared straight from a pad is not covered by an old entry. They hold, for `pc_top`
(63 pins) and `genasm_top` (683 pins): the status outputs `pll_lock` and `heartbeat`; the SRAM
pins tied to constants; the `CDN` pins of the flops that `rst_n` clears directly, behind its
false path (the reset synchronizers and the SPI-clock side of `spi_slave`); the `D` pins of the
first synchronizer stages (D-011); and, for `genasm_top`, `CLKR` and `CLKW` of the 8 TS6 macros
in the hold views. The library checks these two clocks against each other with a recovery check
only (`check_twrcc`, `check_trwcc`: a read and a write in the same cycle), so there is nothing to
check on the hold side. The check cannot see addresses: what keeps a read and a write of one word
apart is the RTL (spec 8.2, `sram_2p_128x64.sv`). The list of `pc0_core` is unchanged. An entry
that matches nothing produces a warning in the summary, not a FAIL.

## 5. From TSMC's reference (keep) and ours (change)

The reference is the Lab chip in `$ADFP_KIT/Lab/Work/top/02_netlist_to_gds`.

| Item | Value | Keep or change |
|---|---|---|
| Site, row flip, row count | `core` 0.09 × 0.576; `-flip s` with the lowest row R0; an even number of rows | keep. Without them Calibre reports `CCPC.R.1` and a floating N-well that Innovus does not see |
| Boundary cells | `BOUNDARY_LEFT/RIGHT`, `PCORNER/NCORNER`, `PROW1-4/NROW1-4`, `FILL3` at the inner edges, boundary taps `BOUNDARY_NTAP/PTAP`, all `BWP20P90LVT` | keep |
| Well taps | `TAPCELLBWP20P90LVT`, interval 50.76, checkerboard | keep |
| Tie cells | `TIEHBWP16P90`, `TIELBWP16P90` (`add_tieoffs` takes two cells at most) | keep |
| Supply pin map | VDD: `VDD VDDM VPP TVDD`; VSS: `VSS VBB` and the PLL's `AHVSS DVSS`; pads `VDDPST`; PLL `AHVDD` to `AVDD`, `DVDD` to `DVDD` | keep |
| Routing layers | signals M2 to M9; clock trunks `TrunkNDR` on M8 to M9 shielded by VSS, leaves `LeafNDR` on M4 to M7 | keep |
| Core-only power mesh (`TECH(pg_mesh)`) | M9 vertical 0.45, then M10 and M11 1.8 wide, pitch 14.4 | ours, for `pc0_core` only. The lowest mesh layer has to cross the rails: a horizontal lowest layer blocked the rail via stacks |
| Chip power mesh | M10 2.7 wide, pitch 9.216; M11 7.2 wide, pitch 20; phase fixed to the PLL | keep (Lab widths and pitches) |
| Chip M9 | 0.45 wide, pitch 14.4, not over the PLL | ours |
| Rail vias | stacking limited to M1 to M2 (`TECH(pg_rail_via_range)`) | ours. Without the limit the rails stacked up to AP |
| PLL placement and supplies | R180, keep-out 10.08 × 10.368; `AVDD` and `DVDD` islands cut from the M10/M11 mesh with a via strip down to M3 | keep. The geometry is the Lab's, moved by (856.08, 214.272) |
| Pad cells by side | `_H` on the left and right, `_V` on the bottom and top; one `PVDD1CDGM` and one `PVDD2CDGM` paired | keep |
| Bumps | `PAD80APB_LF_BU`, pitch 214, the Lab lattice | keep the lattice; the count and roles are ours (`CFG(bump_assign)`) |
| Die, pad positions, macro positions, AP tie straps | `design_config.tcl` | ours, per design |
| CTS targets | skew 0.03 ns, max transition 0.08 ns | ours |
| Hold | cells `BUFFD1/2` and `DEL025/050/075`; target slack 0.010 ns in P&R so that signoff is not at zero | ours |
| Stream-out | GDS at 1000 units per micron (`TECH(gds_unit)`), the precision the Calibre decks expect | keep |
| FEOL fill at the pad-ring corners | `flow/pv/drv_fill_seam.tcl` moves the first fill row beside each corner cell to 0.672 µm from it | ours. The fill deck left a poly-free strip there (`PO.S.25`, `PO.A.4`). 0.672 is the spacing the deck itself produced at the one clean corner, not a rule value. Only a row one step (`TECH(fill_seam_step)`, 0.48 µm) further away is moved, by that step; a row at any other distance stays where the deck put it and is listed in `logs/fill_seam.log` |
| OCV derates | none set | change if the course asks for them |

Chip power build order (it matters, the PLL island step rewrites vias): rails, M10 and M11,
PLL islands, M9, then the AP stripes to the mesh bumps and the AP straps (`CFG(ap_ties)`) that
join the pad ring's `VDD` and `VSS` to the core mesh.

## 6. How it was checked before the server

Every script was first run under a stand-in for the tools against a fake PDK tree, with
failures injected into each gate. That proves the scripts' own logic and nothing about what the
real tools accept. The first real runs found, among others: a LEF `PROPERTYDEFINITIONS` block
the preflight could not parse, the `TVDD` pin, the mesh direction, the unusable QRC layer map,
scan flops used as ordinary logic, `ccopt_design` refused after `place_opt_design`, the well
pins in `check_connectivity`, the floorplan flip and boundary taps, and the corner fill strip.

## 7. Legacy to Stylus map

The right column is what the flow calls first. Several rows have a second spelling or a legacy
fallback in the script (`gf_try`), and report-only commands may fail with a warning; the run log
shows which form was taken. The flow as a whole has run clean in Genus, Innovus and Tempus 25.1.

| Legacy (TSMC Lab) | Stylus (this flow) |
|---|---|
| `setMultiCpuUsage -localCpu` | `set_multi_cpu_usage -local_cpu` |
| `setDesignMode -process 16` | `set_db design_process_node 16` |
| `init_design` with globals | `read_mmmc`, `read_physical -lef`, `read_netlist -top`, `set_db init_power_nets`, `init_design` |
| `create_library_set`, `create_rc_corner`, `create_delay_corner`, `create_analysis_view` | same, plus `create_timing_condition` between library set and delay corner |
| `setDontUse` | `set_dont_use [get_db lib_cells */<pattern>] true` |
| `floorPlan -site -d -flip s` | `create_floorplan -site -core_margins_by die -flip s -die_size {W H L B R T}` |
| `placeInstance` | `place_inst <inst> <x> <y> <orient>`, then `set_db <inst> .place_status fixed` |
| `addHaloToBlock` | `create_place_halo -insts <name> -halo_deltas {l b r t} -snap_to_site`; `-all_macros` for every macro. An instance object with `[ ]` in its name is not found (IMPFP-7695) |
| `setEndCapMode`, `addEndCap` | `set_db add_endcaps_<position>`, `set_db add_endcaps_boundary_tap true`, `add_endcaps -prefix` |
| `addWellTap -cell -cellInterval -checkerBoard` | `add_well_taps -cell -cell_interval -checker_board -prefix` |
| `globalNetConnect -type pgpin -pin -inst *` | `connect_global_net <net> -type pg_pin -pin_base_name <pin> -all` |
| `globalNetConnect -type tiehi` | `connect_global_net <net> -type tie_hi -all` |
| `sroute -connect corePin` | `route_special -connect core_pin -core_pin_target none -allow_jogging 0 -allow_layer_change 0`, at chip level with `-crossover_via_layer_range {M1 M2}` |
| `setAddStripeMode`, `addStripe` | `set_db add_stripes_stacked_via_{top,bottom}_layer`, `add_stripes -nets -layer -direction -width -set_to_set_distance -start_offset` (`-spacing` core only; `-area`, `-area_blockage` at chip level) |
| `setPlaceMode -place_global_place_io_pins` | `set_db place_global_place_io_pins true` |
| `placeDesign` | `place_design` (floorplan study) |
| `place_opt_design` | `place_opt_design` |
| `earlyGlobalRoute`, `reportCongestion -hotSpot -overflow` | `route_early_global`, `report_congestion -hotspot -overflow` |
| `setTieHiLoMode`, `addTieHiLo` | `set_db add_tieoffs_cells`, `add_tieoffs` |
| `set_ccopt_property buffer_cells / inverter_cells / clock_gating_cells / logic_cells` | `set_db cts_buffer_cells`, `cts_inverter_cells`, `cts_clock_gating_cells`, `cts_logic_cells` |
| `set_ccopt_property target_skew / target_max_trans` | `set_db cts_target_skew`, `cts_target_max_transition_time` |
| `create_route_type -non_default_rule` | `create_route_type -name -route_rule -bottom_preferred_layer -top_preferred_layer -shield_net` |
| `set_ccopt_property route_type -net_type leaf` | `set_db cts_route_type_leaf / _trunk / _top` |
| `create_ccopt_clock_tree_spec` | `create_clock_tree_spec` |
| `ccopt_design` | `clock_opt_design`. Innovus 25.1 refuses `ccopt_design` after `place_opt_design` (IMPCCOPT-2440) |
| `optDesign -postCTS -hold` | `opt_design -post_cts -hold` (setup is done by `clock_opt_design`) |
| `setOptMode -holdFixingCells` | `set_db opt_hold_cells` |
| `setNanoRouteMode -routeTopRoutingLayer` | `set_db design_top_routing_layer M9`, `design_bottom_routing_layer M2` |
| `setNanoRouteMode -routeWithTimingDriven / -routeWithSiDriven` | `set_db route_design_with_timing_driven`, `route_design_with_si_driven` |
| `routeDesign` | `route_design` |
| `setExtractRCMode -engine postRoute -effortLevel -coupled` | `set_db extract_rc_engine post_route`, `extract_rc_effort_level`, `extract_rc_coupled` |
| `setAnalysisMode -analysisType onChipVariation -cppr both` | `set_db timing_analysis_type ocv`, `timing_analysis_cppr both` |
| `setDelayCalMode -SIAware true` | `set_db delaycal_enable_si true` |
| `optDesign -postRoute -setup -hold` | `opt_design -post_route -setup -hold` |
| `addFiller -cell -prefix` | `add_fillers -base_cells -prefix` |
| `ecoRoute -fix_drc` | `route_eco -fix_drc` (only if markers remain after the fillers) |
| `verify_drc`, `verifyConnectivity`, `verifyProcessAntenna`, `checkPlace` | `check_drc -limit -out_file`, `check_connectivity -type all -out_file`, `check_process_antenna -out_file`, `check_place <file>` |
| `timeDesign -postRoute [-hold]` | `time_design -post_route [-hold] -report_dir -report_prefix` |
| `saveDesign`, `restoreDesign` | `write_db <dir>`, `read_db <dir>` |
| `saveNetlist [-phys -excludeCellInst]` | `write_netlist <file> [-top_module_first -top_module -phys -exclude_insts_of_cells]` |
| `defOut -routing` | `write_def -routing <file>` |
| `streamOut -mapFile -merge -units -mode ALL` | `write_stream -mode ALL -format stream -map_file -merge -unit <n> <file>` |
| `rcOut -spef -rc_corner` | `write_parasitics -spef_file -rc_corner` |
| Tempus `read_spef`, `write_sdf` | `read_spef -rc_corner <rc> <file>`, `write_sdf -view <view> <file>` |
| pads: `loadIoFile`, `addIoFiller` | `place_inst` per pad from `CFG(io_pads)`, `add_io_fillers` |
| bumps: `create_bump`, `assignBump`, `assignPGBumps` | `create_bump`, `assign_signal_to_bump`, `assign_pg_bumps` |
| RDL: `fcroute` | `eval_legacy "fcroute ..."` with the Lab's options, after `select_bump` |
| corner and supply cells not in the netlist: `addInst` | `create_inst -physical -base_cell -name` (falls back to `eval_legacy "addInst ..."`) |

The Lab's RDL, AP power stripe and PLL supply commands (`fcroute`, `setFlipChipMode`,
`createRouteBlk`, `add_shape`, `editPowerVia`) run through `eval_legacy` on purpose: the Lab's
option sets are the reference, and the Stylus equivalents (`route_flip_chip`) were not tried.
