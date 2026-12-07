# GF180 layout and timing results

Measured on 7 December 2026 for source commit
[`68fbf4c`](https://github.com/keaseacan/tt-caleb/commit/68fbf4c6fe09938abefd21f0aacf8b9487086a4c).

**The current design fits 1x2 tiles and meets setup/hold timing at 10 MHz.**
Slew and clock-fanout warnings remain, so this is not complete physical signoff.

## Tile comparison

| Trial | Block dimensions | Result |
|---|---|---|
| 1x1 / one tile | 346.64 x 160.72 um | Failed placement: 54,526.573 um2 of movable cells exceeded the 51,966.970 um2 core. Pin-density-adjusted utilization was 126.038%. |
| 1x2 / two tiles | 346.64 x 325.36 um | Completed synthesis, placement, CTS, routing, extraction, GDS, Magic DRC and LVS; Tiny Tapeout precheck passed. |

**Two tiles is the smallest successful trial for this implementation.** These
trials do not prove that a redesigned implementation could never fit one tile.
The first trial preceded width-cleanup changes that preserved tested behaviour;
the two-tile trial used the updated RTL.

- [One-tile failed run](https://github.com/keaseacan/tt-caleb/actions/runs/47769181987)
- [Two-tile successful run and precheck](https://github.com/keaseacan/tt-caleb/actions/runs/47769883608)
- [RTL scenarios](https://github.com/keaseacan/tt-caleb/actions/runs/47769883660)

## Post-route setup and hold

Clock period is **100 ns / 10 MHz**. Constraints include 20 ns input/output
delays, 0.25 ns clock uncertainty, extracted parasitics, propagated clocks and
early/late timing derating.

| RC / process corner | Setup slack (ns) | Hold slack (ns) | Setup / hold violations |
|---|---:|---:|---|
| max / fast, -40 C, 3.60 V | +49.875177 | +0.375484 | 0 / 0 |
| max / slow, 125 C, 3.00 V | **+24.635370** | +2.017629 | 0 / 0 |
| max / typical, 25 C, 3.30 V | +42.339399 | +0.866337 | 0 / 0 |
| min / fast, -40 C, 3.60 V | +50.273806 | **+0.369589** | 0 / 0 |
| min / slow, 125 C, 3.00 V | +25.886586 | +2.002073 | 0 / 0 |
| min / typical, 25 C, 3.30 V | +43.001142 | +0.857523 | 0 / 0 |
| nominal / fast, -40 C, 3.60 V | +50.093719 | +0.372763 | 0 / 0 |
| nominal / slow, 125 C, 3.00 V | +25.317498 | +2.008940 | 0 / 0 |
| nominal / typical, 25 C, 3.30 V | +42.701698 | +0.861534 | 0 / 0 |

An independent local run produced the **same worst setup and hold slack** as
GitHub. A separate OpenSTA query explicitly checked register-to-register paths:
369 clocked registers, +81.826492 ns setup slack and +0.861534 ns hold slack at
nominal/typical. Overall worst setup paths are input/control paths, rather than
this register-to-register subset.

No higher operating frequency is claimed. Protocol timebases assume the
configured 10 MHz clock; changing it requires matching RTL parameters/metadata.

## Area and physical checks

| Metric | Result |
|---|---:|
| Core area | 107,931 um2 |
| Non-fill standard-cell area, including clock/repair/tap/endcap cells | 72,514 um2 |
| Non-fill standard-cell instances | 3,450 |
| Sequential cells | 369 |
| Routing DRC errors | 0 |
| Magic DRC errors | 0 |
| LVS errors | 0 |
| Antenna-violating nets | 0 |
| Tiny Tapeout precheck | Pass |
| RTL simulation | Pass |

Filler cells occupy the remaining core; total area including fill is not a logic
utilization figure. KLayout DRC is disabled in the base flow. The zero DRC figure
above is Magic DRC, alongside the separate Tiny Tapeout precheck.

## Remaining warnings and limits

- **Maximum slew:** typical and slow corners retain violations, ranging from 22
  at nominal/typical to 630 at max-RC/slow. Fast corners report zero. These are
  electrical constraint checks that require repair/review.
- **Clock fanout:** leaf-clock buffers exceed the global limit of 10; some drive
  19 loads. Clock-tree constraints need review.
- Placement warns that the requested 60% target density is too low and adjusts
  placement internally. Routing nevertheless completed without DRC errors.
- Full-chip power integrity is not established: the macro flow warns about
  missing explicit voltage-source locations for IR-drop analysis.
- Gate-level functional simulation and real FUSB302B/charger tests remain
  outstanding. Current functional tests exercise RTL with a behavioural PHY.

Green GDS/precheck jobs establish successful generation and the stated checks,
**not fabrication readiness**. Before tapeout, close/review electrical warnings,
confirm the GF26f submission release and allocation, run gate-level tests, and
complete the external-board design and bring-up.

## Reproducibility and artifacts

- LibreLane **3.0.14**, matching the official `ttgf26c` workflow in this repo.
- PDK **gf180mcuD**, revision `54435919abffb937387ec956209f9cf5fd2dfbee`.
- GF180 7-track standard-cell library, nominal 3.3 V.
- Local Tiny Tapeout support tools commit `53ac72e47ea11d042505263ca35e0a7683d12a86`.
- Container digest `sha256:f91b21d75f79871f9ccf37451020b5d2f7b3236881a997ff709c561e8280a30f`.
- [Machine-readable metrics and artifact hashes](physical-metrics.json).

The workflow supplies `GDS_logs`, `tt_submission` and `gds_render`. Downloaded
copies were checked against GitHub's SHA-256 digests. Generated reports/layouts
are retained locally under ignored `runs/` and `build/` directories; large
generated binaries are not committed to the source repository.
