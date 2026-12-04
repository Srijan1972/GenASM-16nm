# Physical design flow notes (M0)

Owner: Haseeb. Covers tasks H-2 to H-6 for the core-only pipe-cleaner `pc0_core`, plus
synthesis of `pc_top`. Chip-level P&R (H-8), Calibre (H-7), the floorplan study (H-9) and
Voltus (H-10) are not in this drop; section 8 lists what each one needs.

**Status: nothing in `flow/` has run on ecs04 yet.** The scripts were checked off-server
(section 6). Section 5 lists every value that is assumed and still has to be confirmed
against the PDK, and section 7 is the order to do that in.

## 1. What is here

| Path | What it does |
|---|---|
| `rtl/pc/pc0_core.sv`, `rtl/filelists/pc0.f`, `flow/syn/constraints/pc0_core.sdc` | H-2: LFSR writes all 128 rows of one TS1 macro, reads them back, XORs registered `Q` into an accumulator, outputs its parity. 4 ports, 1 GHz |
| `verif/unit/pc0_core/` | self-checking test for it (`make sim TEST=pc0_core`); not added to `unit.list` |
| `flow/common/tech.tcl` | every N16 cell name, layer, rule name and PG number the flow uses. The only file to edit when the PDK disagrees |
| `flow/common/design_config.tcl` | per design: top, filelist, modes and SDCs, views, floorplan, macro placement |
| `flow/common/mmmc.tcl` | 5 corners of D-004 times the design's constraint modes; shared by Genus, Innovus, Tempus |
| `flow/common/preflight.tcl` | plain `tclsh`, no license: checks `tech.tcl` and `design_config.tcl` against the real LEFs, libs and RTL before any tool starts |
| `flow/common/procs.tcl`, `setup.tcl`, `stage.sh`, `query.tcl` | shared helpers: gates, summaries, filelist reader, log checks |
| `flow/syn/` | H-4: Genus |
| `flow/pnr/` | H-5: Innovus Stylus, eight steps with a saved database after each |
| `flow/rc/` | H-6: SPEF per RC corner |
| `flow/sta/` | H-6: Tempus, all views, SDF |

## 2. Running it

```sh
source env/setup.sh
make check-env

MS=m0 DESIGN=pc0_core tclsh flow/common/preflight.tcl     # 5 seconds, run this first

make syn DESIGN=pc0_core
make pnr DESIGN=pc0_core
make rc  DESIGN=pc0_core
make sta DESIGN=pc0_core

make syn DESIGN=pc_top        # netlist + LEC dofile for Lixuan (L-8)
```

`syn` and `pnr` run the preflight themselves and stop if it fails.

Outputs go to `runs/m0/<stage>/<design>/` with `logs/`, `reports/`, `outputs/` and, for P&R,
`dbs/`. Every stage writes `reports/summary.rpt` with one PASS/FAIL/INFO line per check and
exits nonzero on any FAIL, on a Tcl error, or on a tool error line that is not listed in
`flow/<stage>/waivers.txt` (one regular expression per line).

P&R steps: `init floorplan power place cts route finish export`. Rerun part of it from the
saved databases:

```sh
make pnr DESIGN=pc0_core FROM=cts            # cts to export, starting from dbs/place.db
make pnr DESIGN=pc0_core FROM=power TO=power # one step
innovus -stylus    # then: read_db runs/m0/pnr/pc0_core/dbs/route.db   (FastX, to look at it)
```

Switches (environment or `make` variables):

| Variable | Default | Effect |
|---|---|---|
| `PNR_LAB_COMMON` | 1 | source TSMC's `aprCommonSetting_N16.tcl` through `eval_legacy` at the start of every Innovus session |
| `PNR_QRC_MAP` | 1 | set `extract_rc_lef_tech_file_map` to `PDK(qrc_layer_map)` |
| `PNR_STDCELL_FMT` | ccs | `lib` loads NLDM instead (faster, for debugging) |
| `PNR_RC_EFFORT` | medium | post-route extraction effort inside P&R |
| `RC_EFFORT` | signoff | extraction effort of `make rc` (`high` if standalone Quantus refuses to start) |
| `PREFLIGHT` | 1 | 0 skips the preflight |
| `THREADS` | 16 | |

## 3. Decisions made here that touch other people

Proposed as D-011 in `docs/decisions.md`.

- **Run directories are per design**: `runs/m0/syn/pc_top/outputs/`, not
  `runs/m0/syn/outputs/` as M0.md writes. `pc0_core` and `pc_top` share `MS=m0`, and a P&R that
  silently picks up the other design's netlist is worse than a longer path.
- **View names are `<mode>_<corner view>`**: `func_setup_ssm40`, `bypass_hold_ff125`, and so on.
  `pc_top` has two constraint modes, so D-004's five views become ten.
- **Setup is checked in the ss views and hold in the ff views**, as D-004 assigns them. `typ_tt25`
  is loaded for power only.
- **Hand-off files** (Lixuan):
  - `runs/m0/syn/<design>/outputs/<top>.v`, `rtl2syn.do`, `<top>.<mode>.sdc`
  - `runs/m0/pnr/<design>/outputs/<top>.v` (no physical cells), `<top>.lvs.v`, `<top>.def.gz`, `<top>.gds.gz`
  - `runs/m0/sta/<design>/outputs/<top>.<mode>_setup_ssm40.sdf.gz` (max) and `<top>.<mode>_hold_ff125.sdf.gz` (min)
- **Hierarchy is kept** (`auto_ungroup none` in Genus). The SDC's `u_clk_rst_gen/u_pll/FOUT`, the
  GLS `-defparam ...u_clk_rst_gen.u_pll.PseudoMode` and the `*_sync_q1` flop names all depend on it.
- **`u_clk_rst_gen/u_clk_mux` is preserved** in synthesis (`design_config.tcl`,
  `CFG(preserve_insts)`), and so is every other `CK*` cell instantiated in RTL (the future
  `icg` cells). Synthesis fails if the mux is missing afterwards.
- **`make rc` runs Quantus from inside Innovus** on the routed database (signoff effort, coupled),
  not standalone `qrc` with a command file. Same engine, no hand-written layer mapping. Switch to
  the Lab's `02_extractRC` command file later if the team wants the standalone run.

## 4. What each stage checks

| Stage | FAIL if |
|---|---|
| preflight | a file, cell, site, layer, NDR or PG pin used by the flow does not exist in the PDK; a macro does not fit, is off grid or rotated; an instance path is not in the RTL; the Lab settings file reads a variable it does not define |
| syn | elaboration finds a latch or unresolved reference; the dont_use list matches nothing; the preserved mux is gone; worst setup slack is negative; no netlist or LEC dofile |
| pnr | no endcaps or taps; unplaced instances; Innovus DRC, connectivity or antenna violations (or a report whose count cannot be read); negative setup or hold slack in any P&R view; missing netlist, DEF or GDS |
| rc | a SPEF is missing |
| sta | negative slack in any view; unconstrained endpoints reported by `check_timing`; a missing SDF |

Commands that only produce reports are allowed to fail: they add a `WARN` line to the summary
instead of killing a long run. A warning that says "optional command failed" names the command to fix.

## 5. Assumptions to confirm

Source column: **doc** = stated in M0.md or the execution plan (from the team's PDK survey),
**assumed** = my best knowledge of TSMC N16 naming, not seen in this PDK.
The preflight checks the "preflight" rows mechanically. The rest show up in the first run.

| `tech.tcl` key | Value | Source | Confirmed by |
|---|---|---|---|
| `site` | `core` | assumed | preflight |
| `route_bottom`, `route_top` | M2, M9 | doc | preflight (layer numbers) |
| `pg_pin_map` | VDD: `VDD VDDM VPP`; VSS: `VSS VBB` | VDD/VDDM/VSS doc; VPP/VBB assumed | preflight lists every PG pin of the standard cells and macros and fails on an unmapped one |
| `endcap` left/right edge, FILL3 edges | `BOUNDARY_RIGHT…`, `BOUNDARY_LEFT…`, `FILL3BWP20P90LVT` | doc | preflight (names) |
| `endcap` corners and top/bottom rows | `PCORNER` top, `NCORNER` bottom, `PROW1-4` top, `NROW1-4` bottom, suffix `BWP20P90LVT` | assumed | names: preflight. **Which goes where: compare with `~/ASOC/Lab4/Lab4_commands.md`** |
| `tap_cell`, `tap_interval` | `TAPCELLBWP20P90LVT`, 50.76 with `-checker_board` | doc. Interval 50.76 in a checkerboard is denser than the rule needs; that is the safe side | preflight (name), DRC |
| `tie_cells` | `TIEHBWP16P90*`, `TIELBWP16P90*` | assumed | preflight |
| `pg_mesh` | M10 and M11, width 1.8, spacing 1.8, pitch 14.4, with stacked vias down to the M1 rails | **assumed, generic**. Not TSMC's recipe | widths against the tech LEF: preflight. DRC cleanliness: **replace with the numbers in the Lab's `PG_runset.tcl`** |
| `cts_inverters` | `CKND{2,4,8,12,16}BWP16P90LVT` | doc | preflight |
| `cts_trunk_rule`, `cts_leaf_rule` | `TrunkNDR` M8-M9 shielded by VSS, `LeafNDR` M4-M7 | doc | preflight (rule names) |
| `cts_target_skew`, `cts_max_trans` | 0.03, 0.08 ns | assumed | CTS report; take the Lab's values if it sets them |
| `hold_cells` | `BUFFD1/2`, `DEL025/050/075` in `BWP20P90` and `BWP20P90LVT` | doc (exact DEL names by pattern) | preflight |
| `filler_cells` | `DCAP*` and `FILL*` in all four classes | doc | preflight |
| `filler_site` | `gacore` rows are added only if a filler cell uses a site other than `core` | doc mentions `createRow -site gacore` | preflight prints the sites the fillers use |
| `antenna_cells` | `ANTENNABWP16P90*` | assumed, optional | preflight (info) |
| `lab_common_file` | `$ADFP_LAB/Work/top/02_netlist_to_gds/scr/aprCommonSetting_N16.tcl` | doc | preflight lists the commands it uses and fails if it needs outside variables |
| GDS unit | `DATABASE MICRONS` of the tech LEF | derived | preflight prints it |

`design_config.tcl`, `pc0_core`: die 72.0 x 187.2, margins 6.03/5.76 (67 sites, 10 rows), core
59.94 x 175.68 (305 rows), macro centred at (23.13, 21.888) with about 16 to 17 um of logic on
every side so the result does not depend on which edge the SRAM pins are on. The preflight
recomputes this with the macro's real LEF size.

No OCV derates are set. If the Lab's MMMC or SDC sets `set_timing_derate`, copy the values into
`flow/common/mmmc.tcl`.

## 6. What was checked off-server, and what was not

Checked:
- `pc0_core`: simulated with Icarus against the wrapper's behavioral SRAM, 2726 cycle checks
  with enable gaps and a mid-run reset; the testbench catches four of four injected RTL bugs that
  change the output. Elaborates cleanly in slang; the only unresolved module is the TSMC macro.
- Every Tcl script was executed under a stand-in for Genus, Innovus and Tempus that records
  commands, against a fake PDK tree built from the names in M0.md. This proves the scripts'
  own logic: variable use, step ranges, database hand-over, fallbacks, every gate firing on an
  injected failure (DRC count, negative slack, tool error line, bad attribute, missing cell).
  It proves nothing about what the real tools accept.
- The preflight was run against the fake PDK with 15 seeded errors (wrong names, off-grid
  or rotated macro, unmapped PG pin, illegal mesh width, missing file); it caught all of them.
- Stylus command and option spellings were compared with UC Berkeley's Hammer flow (open source,
  runs Innovus/Genus/Tempus in Stylus mode). Section 9 marks which ones matched.
- Instance and pin names in `design_config.tcl` and the SDCs were checked against the RTL.

Not checked, because it needs the server: every interaction with the real tools and the real
PDK. Expect the first runs to stop on a handful of option spellings and PDK names. Each stop is
one line in one file.

## 7. First-run order

1. `preflight` for `pc0_core`. Fix `tech.tcl` until it passes. Read the info lines: PG pins,
   macro pin sides and layers, the routing-layer table, the Lab file's command list.
2. Open the Lab's `aprCommonSetting_N16.tcl`. If it is not plain N16 mode settings, set
   `PNR_LAB_COMMON=0` and port what is needed into `pnr_settings` (`flow/pnr/pnr_procs.tcl`).
3. Compare `TECH(endcap)` and the tap command with `~/ASOC/Lab4/Lab4_commands.md`, and
   `TECH(pg_mesh)` with the Lab's `PG_runset.tcl`.
4. `make syn DESIGN=pc0_core`. Then `make syn DESIGN=pc_top` and send Lixuan the netlist and dofile.
5. `make pnr DESIGN=pc0_core TO=power`, then open `dbs/power.db` in the GUI: endcaps on every
   edge, taps in a checkerboard, rails on every row, mesh vias landing on the rails and on the
   SRAM's VDD/VDDM/VSS pins. `reports/power/pg_drc.rpt` shows early whether the via stacks are legal.
6. `make pnr DESIGN=pc0_core FROM=place`, one step at a time at first (`FROM=place TO=place`).
7. `make rc`, `make sta`.
8. Put every harmless tool error line into `flow/<stage>/waivers.txt` (one regular expression
   per line) and its reason into M0.md section 9.

## 8. Not done yet

- **H-8 chip level (`pc_top` P&R).** `make pnr DESIGN=pc_top` stops with a message. Needs, from
  the Lab's `ioPlace.tcl`, `c4Place.tcl`, `apSig.tcl`, `apPg.tcl`, `pllPg.tcl`: pad and corner
  orientations per side, pad pitch, bump array origin, RDL widths, the PLL supply hookup. Also the
  pad PG pins the preflight already reports (`VDDPST`, any `POC`) and the PLL's `AHVDD/AHVSS/DVDD/DVSS`.
  Pad sides (the `H_*` localparams in `pc_top.sv`) get decided with the die size; proposal to
  start from: left `ref_clk rst_n pll_bypass pll_pd` next to the PLL, bottom the four SPI pads,
  right `pll_lock heartbeat`, power pads spread over all four sides. Left and right pads are `_V`.
- **H-7 Calibre.** `outputs/<top>.lvs.v` is written with `-phys` and without `FILL*`; check that
  against the Lab's `saveNetlist` line before the first LVS.
- **H-9 floorplan study, H-10 Voltus.**
- **SDC review note for Srijan (S-8).** `set_clock_groups -allow_paths` keeps hold checks alive
  on the crossings, and the `set_max_delay` lines bound only the late side. If the first `pc_top`
  STA shows hold violations into `*_sync_q1_reg*`, `cap_*_reg*` or `spi_miso`, or P&R pads those
  paths with delay cells, add `set_false_path -hold` with the same `-from/-to` as each
  `set_max_delay`.

## 9. Legacy to Stylus map

"Hammer" = the same spelling is used by the Hammer flow. "memory" = from the command reference
as I remember it; confirm with `help <command>` in Innovus before relying on it. The flow tries
both spellings where a second one is plausible, and stops with both error messages if neither works.

| Legacy (TSMC Lab) | Stylus (this flow) | Checked |
|---|---|---|
| `setMultiCpuUsage -localCpu` | `set_multi_cpu_usage -local_cpu` | Hammer |
| `setDesignMode -process 16` | `set_db design_process_node 16` | Hammer |
| `init_design` with globals | `read_mmmc`, `read_physical -lef`, `read_netlist -top`, `set_db init_power_nets`, `init_design` | Hammer |
| `create_library_set`, `create_rc_corner`, `create_delay_corner`, `create_analysis_view` | same, plus `create_timing_condition` between library set and delay corner | Hammer |
| `setDontUse` | `set_dont_use [get_db lib_cells */<pattern>] true/false` | Hammer |
| `floorPlan -site -d` | `create_floorplan -site -core_margins_by die -die_size {W H L B R T}` | Hammer |
| `placeInstance` | `place_inst <inst> <x> <y> <orient>`, then `.place_status fixed` | Hammer |
| `addHaloToBlock` | `create_place_halo -insts -halo_deltas {l b r t} -snap_to_site` | Hammer |
| `setEndCapMode`, `addEndCap` | `set_db add_endcaps_<position>`, `add_endcaps -prefix` | Hammer (left/right edge); other positions memory |
| `addWellTap -cell -cellInterval -checkerBoard` | `add_well_taps -cell -cell_interval -checker_board -prefix` | Hammer (`-cell_interval`); rest memory |
| `globalNetConnect -type pgpin -pin -inst *` | `connect_global_net <net> -type pg_pin -pin_base_name <pin> -all` | Hammer |
| `globalNetConnect -type tiehi` | `connect_global_net <net> -type tie_hi -all` | memory (falls back to `tiehi`) |
| `sroute -connect corePin` | `route_special -connect core_pin -core_pin_target none -allow_jogging 0 -allow_layer_change 0` | memory |
| `setAddStripeMode`, `addStripe` | `set_db add_stripes_stacked_via_{top,bottom}_layer`, `add_stripes -nets -layer -direction -width -spacing -set_to_set_distance -start_offset -extend_to -create_pins` | Hammer (except `-start_offset`, `-extend_to`: memory) |
| `setPlaceMode -place_global_place_io_pins` | `set_db place_global_place_io_pins true` | memory |
| `place_opt_design` | `place_opt_design` | Hammer |
| `setTieHiLoMode`, `addTieHiLo` | `set_db add_tieoffs_cells`, `add_tieoffs` | memory |
| `set_ccopt_property buffer_cells / inverter_cells / clock_gating_cells / logic_cells` | `set_db cts_buffer_cells`, `cts_inverter_cells`, `cts_clock_gating_cells`, `cts_logic_cells` | Hammer |
| `set_ccopt_property target_skew / target_max_trans` | `set_db cts_target_skew`, `cts_target_max_transition_time` | Hammer |
| `create_route_type -non_default_rule` | `create_route_type -name -route_rule -bottom_preferred_layer -top_preferred_layer -shield_net` | memory (falls back to `-non_default_rule`) |
| `set_ccopt_property route_type -net_type leaf` | `set_db cts_route_type_leaf / _trunk / _top` | memory |
| `create_ccopt_clock_tree_spec` | `create_clock_tree_spec` | Hammer |
| `ccopt_design` | `ccopt_design -report_dir -report_prefix` | Hammer |
| `optDesign -postCTS [-hold]` | `opt_design -post_cts [-hold]` | Hammer uses the `-post_route` form; `-post_cts` memory |
| `setOptMode -holdFixingCells` | `set_db opt_hold_cells` | memory (two fallbacks, then a warning) |
| `setNanoRouteMode -routeTopRoutingLayer` | `set_db design_top_routing_layer M9`, `design_bottom_routing_layer M2` | Hammer |
| `setNanoRouteMode -routeWithTimingDriven / -routeWithSiDriven` | `set_db route_design_with_timing_driven`, `route_design_with_si_driven` | memory |
| `setNanoRouteMode -routeInsertAntennaDiode / -routeAntennaCellName` | `set_db route_design_antenna_diode_insertion`, `route_design_antenna_cell_name` | memory (optional) |
| `routeDesign` | `route_design` | Hammer |
| `setExtractRCMode -engine postRoute -effortLevel -coupled -lefTechFileMap` | `set_db extract_rc_engine post_route`, `extract_rc_effort_level`, `extract_rc_coupled`, `extract_rc_lef_tech_file_map` | Hammer (`coupled`); rest memory |
| `setAnalysisMode -analysisType onChipVariation -cppr both` | `set_db timing_analysis_type ocv`, `timing_analysis_cppr both` | Hammer |
| `setDelayCalMode -SIAware true` | `set_db delaycal_enable_si true` | Hammer |
| `optDesign -postRoute -setup -hold` | `opt_design -post_route -setup -hold` | Hammer |
| `createRow -site gacore` | `create_row -site gacore -area {core box}` | memory (optional) |
| `addFiller -cell -prefix` | `add_fillers -base_cells -prefix` | memory |
| `ecoRoute -fix_drc` | `route_eco -fix_drc` | memory (optional) |
| `verify_drc`, `verifyConnectivity`, `verifyProcessAntenna`, `checkPlace` | `check_drc -limit -out_file`, `check_connectivity -type all -out_file`, `check_process_antenna -out_file`, `check_place <file>` | memory |
| `clearDrc` | `delete_drc_markers` | memory (optional) |
| `timeDesign -postRoute [-hold]` | `time_design -post_route [-hold] -report_dir -report_prefix` | Hammer (report options memory; optional) |
| `saveDesign`, `restoreDesign` | `write_db <dir>`, `read_db <dir>` | Hammer |
| `saveNetlist [-phys -excludeCellInst]` | `write_netlist <file> [-top_module_first -top_module -phys -exclude_insts_of_cells]` | Hammer |
| `defOut -routing` | `write_def -routing <file>` | memory (falls back to `write_def <file>`) |
| `streamOut -mapFile -merge -units -mode ALL` | `write_stream -mode ALL -format stream -map_file -merge -unit <n> <file>` | Hammer |
| `rcOut -spef -rc_corner` | `write_parasitics -spef_file -rc_corner` | Hammer |
| Tempus `read_spef`, `write_sdf` | `read_spef -rc_corner <rc> <file>`, `write_sdf -view <view> <file>` | Hammer (`read_spef`, which it issues before `init_design`; this flow issues it after. If Tempus rejects that, move the loop in `flow/sta/sta.tcl` above `init_design`); `-view` memory |
| chip level: `loadIoFile`, `addIoFiller`, `create_bump`, `assignBump`, `fcroute` | `read_io_file`, `add_io_fillers`, `create_bump`, `assign_signal_to_bump` / `assign_pg_bumps`, `route_flip_chip` | memory; to confirm in H-8 |

Hammer: https://github.com/ucb-bar/hammer (`hammer/par/innovus`, `hammer/synthesis/genus`, `hammer/timing/tempus`).
