# GF180 one-tile results

Current architecture: **100 mV PPS and 15..24 V EPR AVS controller**, source commit
[`b83cce6`](https://github.com/keaseacan/tt-caleb/commit/b83cce693f5faf799eff54367bbbc97f1943021d).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on 8 December 2026.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+43.331917 ns**. Worst hold slack: **+0.249789 ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
| nom_tt_025C_3v30 | +51.509049 | +0.656043 | 0 | 0 | 0 |
| nom_ss_125C_3v00 | +43.827169 | +1.616499 | 0 | 0 | 0 |
| nom_ff_n40C_3v60 | +54.835015 | +0.254228 | 0 | 0 | 0 |
| min_tt_025C_3v30 | +51.730280 | +0.663921 | 0 | 0 | 0 |
| min_ss_125C_3v00 | +44.244343 | +1.630507 | 0 | 0 | 0 |
| min_ff_n40C_3v60 | +54.968277 | +0.258607 | 0 | 0 | 0 |
| max_tt_025C_3v30 | +51.247115 | +0.648575 | 0 | 0 | 0 |
| max_ss_125C_3v00 | +43.331917 | +1.601859 | 0 | 0 | 0 |
| max_ff_n40C_3v60 | +54.676471 | +0.249789 | 0 | 0 | 0 |

## Physical settings

Strategy AREA 0; placement-density input 75%.
Resizing corner: max_ss_125C_3v00. Pre-placement/post-route slew-repair
margins: 10%/35%.
The repair fanout target is 8; output-port buffers are enabled.
Cell exclusions are explicit in src/config.json and src/synth_excluded.cells;
the synthesis-only list preserves the PDK scan-cell exclusions. Clock/IO constraints
and the library transition/capacitance limits are unchanged. All nine original
corners remain in extracted signoff. Binary EPR phase and registered load qualification
are retained. PPS and AVS now share a 100 mV goal and coarse ADC arithmetic,
removing the integer AVS scaler and separate ADC window. The ADC sampler stores
only a fresh qualification result instead of an eight-bit voltage byte; changed
goals/new GO/reset/detach invalidate it, saving seven flip-flops.

## Area and physical checks

- Core area: 51,967 um2.
- Non-fill cell area: 43,636.2 um2,
  including clock, repair, tap and endcap cells.
- Non-fill utilization: 83.97% (remaining 16.03%).
- Non-fill cells: 2167; sequential cells: 153.
- Routing DRC: 0; Magic DRC: 0;
  LVS errors: 0; antenna-violating nets: 0.
- Maximum electrical violation counts across corners: slew 0,
  fanout 0, capacitance 0.

All reported electrical violation counts are zero. Counts are pin checks,
not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

All six RTL benches pass, including all 178 PPS and all 91 AVS targets,
every reserved fixed/AVS code, fixed versus AVS selection, strict EPR ordering,
GPIO/reset/fault cases, stale completion and rejected neighbors in both directions.
One neighbor is rejected without a failure IRQ: an overlapping old ADC rail
must not validate it. Both routed production benches pass with exact 10 MHz
defaults and public pins. They check fine-voltage boundaries, transitions,
startup without an intermediate enabled rail, fault latching, reset and deselection.
They also assert input pins never drive and I2C data is always zero/released.
Source/test/auditor/netlist hashes and log paths/digests are in physical-metrics.json.

The pinout audit passes synthesized port direction/width/bit-order, all 24 metadata
labels and the three active wiring tables. SCL=uio[2], SDA=uio[3] match
[Tiny Tapeout's recommended I2C pair](https://tinytapeout.com/specs/pinouts/#i2c-optional-interrupt-and-reset).
APPLY=uio[0] and FAULT_N=uio[1] are custom controls; optional Pmod INT/RESET is
not implemented. This changes PR #5's first four bidirectional-pin assignments.
See avs-100mv-candidate.md, hardware.md and validation.md.
Gate tests use functional GF180 cells without SDF. Setup/hold results above
come from extracted OpenSTA analysis; no timing-annotated simulation pass is claimed.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `husb-avs100-retime0`.
Large generated files remain in ignored build/run folders.
