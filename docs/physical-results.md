# GF180 one-tile results

Current architecture: **HUSB238A fixed-PDO / 15..28 V EPR AVS candidate**, source commit
[`314b229`](https://github.com/keaseacan/tt-caleb/commit/314b229879122332061af40aa84f28f73546b0c3).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 7 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+42.652539 ns**. Worst hold slack: **+0.274591 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +51.285008 | +0.698042 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +43.500394 | +1.699718 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +54.669593 | +0.280337 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +51.658391 | +0.706735 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +44.205462 | +1.715653 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +54.896356 | +0.285316 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +50.836062 | +0.687651 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +42.652539 | +1.679703 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +54.396539 | +0.274591 | 0 | 0 | 0 |

## Physical settings

Placement density target is 75%. The clock tree uses a clkbuf_2 root and
six-sink clustering. Weak logic variants and selected slow compound gates
are excluded; resizing uses max_ss_125C_3v00, with all nine corners checked
after extraction. Post-global-route slew repair margin is 15%. Clock period,
I/O timing, max fanout and library electrical limits have not been relaxed.

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 47,025.6 um2,
  including clock, repair, tap and endcap cells.
- Non-fill cell utilization: 90.49% of core area.
- Non-fill cells: 2016; sequential cells: 160.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

Violation counts are pin checks, not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

All four RTL benches pass. The final routed netlist also passes the public-pin
EPR AVS production bench with GF180 functional cells: exact 10 MHz defaults,
150 ms attach, a 16..28 V sweep, parallel voltage/status readout, saturation,
fault latching, reset while still in EPR, EPR exit and deselection. Test-log
paths and SHA-256 digests are recorded in physical-metrics.json. See validation.md.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-avs-aoi`.
Large generated files remain in ignored build/run folders.
