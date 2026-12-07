# GF180 one-tile results

Current architecture: **combined eight-switch PPS + 24 V EPR AVS candidate**, source commit
[`1bdcca3`](https://github.com/keaseacan/tt-caleb/commit/1bdcca3c91d9c5c009135a67c2cd7fbd7875e311).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 8 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+41.084900 ns**. Worst hold slack: **+0.223966 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +50.448987 | +0.620619 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +41.747158 | +1.555239 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +54.219557 | +0.230512 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +50.745223 | +0.632579 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +42.306600 | +1.578973 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +54.399089 | +0.237407 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +50.094163 | +0.608516 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +41.084900 | +1.532443 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +54.004699 | +0.223966 | 0 | 0 | 0 |

## Physical settings

Synthesis strategy AREA 2; placement density target 75%.
Clock-tree root clkbuf_2 with six-sink clustering.
Resizing corners: max_ss_125C_3v00; pre-placement/post-global-route
slew-repair margins 10%/35%.
Output-port buffering is enabled.
Pre-placement/post-route maximum wire-length repair targets are
0/0 um
(0 disables wire-length buffering). Post-route capacitance margin is
10%. src/synth_excluded.cells preserves the PDK's
scan-cell exclusions and starts selected logic families with stronger drivers;
PnR retains its default resizing choices, subject to src/config.json exclusions.
Detailed-placement Y displacement is 200 um.
The synthesis/repair fanout target is 8 (the PPS-only candidate used 6;
the flow default is 10). Clock/I/O constraints and library transition/capacitance
limits are unchanged. Final extracted checks cover all nine original corners.
EPR phase storage keeps literal binary encoding. A registered load-qualification
stage requires an enabled request and qualified rail to overlap for one clock;
raw fault/reset/deselection inhibition remains combinational.

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 44,474.8 um2,
  including clock, repair, tap and endcap cells.
- Non-fill cell utilization: 85.58% of core area.
- Non-fill cells: 2188; sequential cells: 160.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

All reported electrical violation counts are zero. Counts are pin checks,
not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

All six RTL benches pass, including all 178 PPS settings and the complete
15..24 V AVS sweep. The final routed netlist passes both public-pin production
benches (PPS and combined) with exact 10 MHz defaults and 150 ms attachment:
PPS register boundaries/limits, boot24 without an intermediate enabled rail,
PPS/AVS/fixed transitions, OFF/status, raw faults/latching, reset from EPR,
ordered SPR/EPR exit and deselection. Test hashes and log paths/digests are
recorded in physical-metrics.json. See validation.md.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-combined24-area2`.
Large generated files remain in ignored build/run folders.
