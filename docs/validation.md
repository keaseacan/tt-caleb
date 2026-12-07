# Local validation — 7 December 2026

## RTL scenarios

Both benches are compiled from the source files with Icarus Verilog 13.0 and
run with vvp. The runner fails on any nonzero compile or simulation result.
**Final result: PASS for both benches**, including the low-current and newly
advertised 12 V scenarios. Local output is saved in `build/test-results.txt`.

`tb_policy` checks:

- Request object position, 1 A fields and policy flags;
- UP/DOWN ordering, skipped voltages and saturation at the end;
- load disabled until Accept followed by PS_RDY;
- unsolicited PS_RDY ignored;
- rejection preserving the previous confirmed contract;
- Sink_Capabilities data reply versus Reject control reply;
- Soft Reset, received Hard Reset and bounded timeout recovery;
- simultaneous buttons and no usable voltage offers.

`tb_system` uses the real top-level GPIO signals and an independent behavioural
FUSB302B I2C slave / charger model. It checks:

- register writes, repeated START reads, ACK/NACK and open-drain operation;
- TX FIFO tokens, PD 2.0 header roles, MessageIDs and RDO fields;
- both CC orientations;
- out-of-order fixed PDOs and ignored APDOs;
- all five supported fixed voltages, including a newly advertised 12 V PDO;
- offers below the required 1 A excluded from selection;
- button bounce, missing voltage steps and end-of-range presses;
- Reject, Get_Sink_Cap, PR_Swap rejection and Soft Reset;
- GoodCRC packets not consuming source MessageIDs;
- duplicate source MessageIDs acknowledged by the model but not answered twice;
- external fault gating/latching, detach and reattach;
- failed packet transmission and Hard Reset recovery;
- clock stretching, missing-device NACK, stuck SCL and project deselection.

The integration bench uses a 1 MHz parameterized clock and accelerated attachment,
debounce and reset-wait constants. Millisecond ticks still represent actual
simulated milliseconds. Synthesis checks use the production 10 MHz defaults.

The model does **not** simulate BMC waveforms, analog thresholds, real cable
loading or USB-PD CRC calculation: those are functions of the external PHY.
It cannot establish electrical compliance or charger interoperability.

## Synthesis

Yosys hierarchy/process checks report zero structural problems. Generic synthesis
without ABC also completes with `check -assert`: 3,836 generic cells including
396 flip-flops. These are unmapped logic primitives, **not GF180 standard-cell
counts, area or a tile-fit result**.

A separate run with ABC did not reach the final synthesis/check report in the
local WebAssembly tool environment, so no ABC-mapped result is claimed here.

The GF180 physical flow has since completed for **1x2 tiles**, both locally and
on GitHub. Post-route setup/hold pass at 10 MHz across nine corners; routing DRC,
Magic DRC and LVS report zero errors, and Tiny Tapeout precheck passed. Slew and
clock-fanout warnings remain. Full results are in [physical-results.md](physical-results.md).
Gate-level functional simulation has not been run.

## Remaining verification

1. Check the GF26f submission configuration and available tile allocation.
2. Close/review the remaining slew and clock-fanout warnings; run gate-level tests.
3. Review the PD 2.0 state machine against the full specification, including
   unsupported messages, abnormal ordering, collision/error handling and timing.
4. Validate FUSB302B configuration and FIFO assumptions on real hardware.
5. Complete and review the external-board schematic and protection/power design.
6. Exercise real chargers, both orientations, disconnects, load steps and faults
   with a PD analyzer, oscilloscope and electronic load before using a final load.

The requested voltage selection is implemented, but fabrication and electrical
signoff are separate work. This draft should not be submitted as finished silicon.
