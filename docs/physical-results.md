# GF180 one-tile results

Current architecture: **HUSB238A voltage selector**, source commit
[`c0c36fc`](https://github.com/keaseacan/tt-caleb/commit/c0c36fc47aa4a9919563ed821ddafd1902b43391).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 7 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+44.395166 ns**. Worst hold slack: **+0.344995 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +51.971421 | +0.815749 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +44.799529 | +1.922361 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +55.098686 | +0.349166 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +52.152019 | +0.809218 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +45.137687 | +1.909826 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +55.208650 | +0.344995 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +51.755600 | +0.823459 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +44.395166 | +1.937166 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +54.967520 | +0.354096 | 0 | 0 | 0 |

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 37,408.4 um2,
  including clock, repair, tap and endcap cells.
- Non-fill cells: 1597; sequential cells: 151.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

Electrical violations, if nonzero above, remain unresolved physical signoff
work. Counts are pin checks, not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

RTL integration and exact-production-clock tests pass. The routed netlist is
also exercised with the production public-pin bench and
GF180 functional cell models. See validation.md and the retained local test logs.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-drive`.
Large generated files remain in ignored build/run folders.
