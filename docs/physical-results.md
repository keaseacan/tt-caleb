# GF180 one-tile results

Current architecture: **eight-switch HUSB238A PPS / fixed-PDO candidate**, source commit
[`f96dd19`](https://github.com/keaseacan/tt-caleb/commit/f96dd19fd83d1116d48b68c4584fd79e1fd11a47).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 7 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+42.158282 ns**. Worst hold slack: **+0.262666 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +50.953465 | +0.680772 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +42.637951 | +1.671101 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +54.538455 | +0.264837 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +51.165004 | +0.683759 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +43.039127 | +1.676659 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +54.666374 | +0.266497 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +50.699219 | +0.676876 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +42.158282 | +1.664559 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +54.384275 | +0.262666 | 0 | 0 | 0 |

## Physical settings

Placement density target is 75%. clkbuf_2 root, six-sink clock clustering,
max-SS sizing, 25% post-global-route slew margin.
Compact basic gates are allowed; delay cells, weak flip-flops/clock/inverter/
compound gates and nor3_1 are excluded. Detailed-placement Y displacement is
200 um so cells can move across the full tile height.
Clock, I/O timing, fanout and library electrical signoff limits are unchanged.

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 41,368.5 um2,
  including clock, repair, tap and endcap cells.
- Non-fill cell utilization: 79.61% of core area.
- Non-fill cells: 2216; sequential cells: 153.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

All reported electrical violation counts are zero. Counts are pin checks,
not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

All four fixed/PPS RTL benches pass. The PPS integration bench additionally
passes the upper-fixed-code, mode-without-APPLY and minimum-bin cases. It sweeps
all 178 PPS targets from 3.3 to 21 V, exercises three APDOs and tests rejected
neighboring targets with stale completion flags/overlapping ADC envelopes.
The final routed netlist passes the public-pin PPS production bench: exact
10 MHz defaults, 150 ms attach, 3.3/8.1/8.2/11/11.1/20.9/21 V, register encoding,
DIP/ACK/rejection/OFF, PPS/fixed transitions, reset from EPR, raw fault/latch,
reset and deselection. Test hashes and log paths/digests are in physical-metrics.json.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-pps8-release`.
Large generated files remain in ignored build/run folders.
