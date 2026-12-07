# GF180 one-tile results

Current architecture: **DIP-switch HUSB238A fixed-PDO / 15..28 V EPR AVS candidate**, source commit
[`6bb2c62`](https://github.com/keaseacan/tt-caleb/commit/6bb2c6270312326e6ac4d7ea6103b7cf10107196).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 7 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+37.830220 ns**. Worst hold slack: **+0.308805 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +48.822551 | +0.762500 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +38.772634 | +1.817702 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +53.190563 | +0.317894 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +49.238869 | +0.776253 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +39.558864 | +1.843793 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +53.443509 | +0.325613 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +48.322379 | +0.746605 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +37.830220 | +1.787311 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +52.886259 | +0.308805 | 0 | 0 | 0 |

## Physical settings

Placement density target is 75%. The clock tree uses a clkbuf_2 root and
six-sink clustering. Weak logic and selected slow compound gates are excluded;
resizing uses max_ss_125C_3v00, with all nine corners checked after extraction.
Post-global-route slew repair margin is 25%.
Clock period, I/O timing, max fanout and library electrical limits are unchanged.

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 46,836.8 um2,
  including clock, repair, tap and endcap cells.
- Non-fill cell utilization: 90.13% of core area.
- Non-fill cells: 2020; sequential cells: 155.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

All reported electrical violation counts are zero. Counts are pin checks,
not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

All four RTL benches pass. The fixed-mode integration bench additionally passes
held-APPLY, invalid-boot, interrupted-read reset recovery and both stuck-line
cases. The final routed netlist passes the public-pin AVS production bench:
exact 10 MHz defaults, 150 ms attach, boot directly to 24 V without an intermediate
load-enable pulse, 16..28 V sweep, DIP/APPLY/ACK/REJECT/OFF, parallel readout,
fault latching, reset from EPR to fixed 5 V and deselection. Test hashes and
log paths/digests are recorded in physical-metrics.json. See validation.md.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-dip-avs28-strong`.
Large generated files remain in ignored build/run folders.
