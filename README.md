# USB-PD voltage selector: EPR AVS candidate

A hardware DIP-switch controller for an external **HUSB238A**, targeting **one
Tiny Tapeout GF180 tile**. No MCU firmware executes the switch/voltage control.
The HUSB238A runs the USB-C and USB-PD protocols.

This branch adds a **15..28 V EPR AVS candidate**, with integer-voltage parallel input and an APPLY button.
The previously submitted fixed-voltage build is commit `a4284be9`; this branch
does not replace that submission. See [AVS scope](docs/avs-candidate.md).

This is experimental silicon: RTL and physical checks do not establish
interoperability with a real HUSB238A, charger, cable or power board. Read
[validation](docs/validation.md) and [physical results](docs/physical-results.md).

## What it does

- Five DIP switches on ui[7:3] encode the target voltage; APPLY on ui[0] captures it.
- Automatically captures the setting at startup/reattachment with the load off.
- Prefers exact advertised fixed **5, 9, 12, 15 and 20 V** offers with >=1 A capacity.
- Supports all integer **15..28 V** targets using EPR AVS at a requested **1 A**.
- Code 0 means OFF. Invalid, unsupported and busy requests are acknowledged,
  rejected and leave the load off; the next valid APPLY can recover.
- Disables the external load during a requested voltage change.
- Requires two consecutive checks of attachment, completed PD communication,
  idle AMS, matching contract, at least 1 A contract capacity, and measured
  VBUS within the programmed voltage window before enabling the load.
- Monitors HUSB238A status and VBUS, with an active-high HUSB238A fault input
  and an active-low external eFuse fault input that immediately gate LOAD_EN.
- Reports confirmed voltage on uo[4:0] as an integer, AVS on uo[5], error on
  uo[6] and waiting on uo[7]. Voltage/AVS fields are zero while LOAD_EN is low.

To make room for AVS and stronger cells, this candidate replaces the optional
seven-segment display driver with a parallel readout. It still operates from
DIP switches and APPLY without a computer or MCU doing negotiation. The devkit can
read the output bits; a standalone numeric display needs external decoding.

For fixed offers the **1 A threshold is a capacity check**; the HUSB238A chooses
the RDO current. AVS explicitly requests 1 A. Neither mode regulates current:
use an external current limiter. PPS, SPR AVS and voltages above 28 V are outside
this candidate's scope. A source advertising EPR but failing entry or AVS
qualification leaves the load off and requires reset/detach to recover.

Default clock is **10 MHz**, I2C is **100 kHz**, APPLY debounce is **20 ms**,
polling is approximately **10 ms**, and negotiation timeout is **1.2 s**.
A nonzero APPLY during negotiation is rejected and leaves the load off.
A PD negotiation failure or unconfirmed voltage eventually reports an error.
Protocol/status faults clear after a detected detach; an I2C bus error requires
reset. External fault latches clear on reset or a detected detach.

## DIP switches and APPLY

Five switches encode **integer volts** on **ui[7:3]**, with ui[3] the least
significant bit. A separate active-high **APPLY button on ui[0]** captures the
setting after 20 ms debounce. ui[1] is unused; tie it low. Changing switches
alone does not change the requested voltage. No MCU or serial command is needed.

| Target | ui[7:3], binary | Selection |
|---|---|---|
| OFF | 00000 | Disconnect downstream load; upstream VBUS may remain present |
| 5 V | 00101 | Exact advertised fixed PDO |
| 9 V | 01001 | Exact advertised fixed PDO |
| 12 V | 01100 | Exact advertised fixed PDO |
| 15 V | 01111 | Fixed PDO preferred, otherwise EPR AVS |
| 20 V | 10100 | Fixed PDO preferred, otherwise EPR AVS |
| 24 V | 11000 | EPR AVS |
| 28 V | 11100 | EPR AVS |

All integer targets **15..28 V** are selectable through AVS when the source
advertises EPR; the source and cable must then pass EPR negotiation. Fixed
5/9/12/15/20 V offers must advertise at least 1 A. Explicit targets do not
silently fall back to a different voltage. Codes 1..4, 6..8, 10, 11, 13, 14 and
29..31, unavailable offers, and nonzero APPLY while busy are rejected: no new
PD command is issued, the load is disconnected, and REJECT goes high. A later
valid APPLY recovers an input rejection without reset. A valid identical target
does not renegotiate. APPLY=0 V always leaves the load off, including across a
pending negotiation; it does not command the charger to zero volts.

At reset or a detected reattachment, the ASIC first qualifies 5 V (or the lowest
usable fixed offer) with the load disconnected, then automatically captures the
DIP setting once. A boot setting of 24 V therefore does not briefly enable the
load at 5 V. Boot OFF stays off. An invalid boot target sets REJECT and stays off.
Reset is a restart, not OFF: it reapplies the current DIP setting.

**READY (uio[5])** means an internal contract is qualified and a nonzero request
can be accepted; it can be high while the load is OFF. **ACK (uio[7])** goes high
when debounced APPLY is captured, including a rejected attempt, and clears after
debounced release. **REJECT (uio[6])** records the last attempt; a valid/OFF
attempt or reset clears it. An automatic startup capture also updates REJECT.
Read REJECT when ACK is high. ACK confirms capture, not completion of negotiation.

For switch wiring, connect each data switch to 3.3 V and add a 10 kOhm pull-down
on each input. Use the same arrangement for APPLY. Set the switches at least
1 ms before pressing APPLY and hold them through ACK. Release APPLY for at
least 25 ms before another press. At boot, set switches before releasing reset
and hold them until READY/LOAD_EN settles. The parallel data bus is a static
bundled input qualified by the debounced strobe; it is not an asynchronous
high-speed streaming interface. OFF uses the same debounce and is not an
emergency-stop input. The separate raw fault inputs gate LOAD_EN immediately.

## Understanding the files

Verilog describes circuits that operate together on each clock edge. A state
machine is a register holding the current step, plus logic deciding the next
step. This design follows: initialize HUSB238A -> poll -> select voltage ->
request -> verify -> enable load.

| File | Purpose |
|---|---|
| `src/tt_um_caleb_pd_sink.v` | Pins, millisecond timer, DIP/APPLY handshake, parallel readout and final load guard |
| `src/husb238a_control.v` | HUSB238A configuration, voltage selection, polling and confirmation |
| `src/button_debounce.v` | Converts a bouncing physical button into one press pulse |
| `src/i2c_register.v` | I2C register writes and reads with a repeated START |
| `src/i2c_byte.v` | Drives SCL/SDA low or releases them; handles ACK and clock stretching |
| `test/husb238a_model.v` | Independent simulated device and charger |
| `test/tb_husb.v` | Integration and failure scenarios |
| `test/tb_husb_production.v` | Public-pin test using the exact production settings |
| `test/tb_husb_avs.v` | EPR entry/exit, AVS sweep and failure scenarios |
| `test/tb_husb_avs_production.v` | Exact-clock AVS sweep and routed-gate bench |
| `info.yaml` | Project metadata, source list, pins and 1x1 allocation |
| `src/config.json` | Clock constraint and physical-flow settings |

## Edit and test

Install Python 3 and Icarus Verilog (`iverilog`, `vvp`), then:

```sh
python scripts/run_tests.py
```

Change a small piece of RTL, add a scenario that checks the intended behavior,
run the tests, then commit and push. GitHub Actions runs RTL tests, documentation
and the GF180 layout flow. Inspect the reports as well as the workflow result.
Generated files belong in ignored `build/` and `runs/` directories.

Gate testing uses the same production bench with GF180's cell models:

```sh
python scripts/run_gate_test.py --netlist /path/to/design.nl.v \
  --cells /path/to/gf180mcu_fd_sc_mcu7t5v0.v \
  --primitives /path/to/primitives.v
```

Add `--bench husb_avs_production` for the EPR AVS production sweep.

This is a functional gate test, without SDF. An attempted timing-annotated run
encountered unsupported timing checks and unmatched library paths in Icarus;
it is not a valid timed-simulation result. OpenSTA checks setup/hold using the
extracted parasitics. Scripts also accept `--iverilog` and `--vvp` paths.

## Hardware and submission

Use **HUSB238A at 7-bit address 0x42**, with ADDR/ORIENT strapped to ground
through the datasheet resistor. HUSB238 (without A) and FUSB302B are different
devices and cannot use this register protocol. See [hardware](docs/hardware.md).

The carrier can use its onboard RP2 microcontroller to select the project and supply the clock.
It does not perform this controller's voltage selection. The ASIC requires
power, reset, clock and project selection.

The workflow uses the official `ttgf26c` GF180 action baseline used by the
GF26f wizard. The submission portal must receive a successful revision of the
actual design; creating a GitHub pull request alone does not update a submission.

The earlier FUSB302B design is preserved in Git history, including commit
`7a80668`, and the original two-tile [draft PR #1](https://github.com/keaseacan/tt-caleb/pull/1).
Its measured results are archived under `docs/archive/fusb302/`.

## References

- [Hynetek HUSB238A product page](https://en.hynetek.com/2643.html)
- [HUSB238A datasheet Rev. 0.2](https://www.hynetek.com/uploadfiles/site/219/news/ebc04ecb-03e3-4e21-bf36-24dd12fb4448.pdf)
- [HUSB238A Register Information Rev. 0.1, publicly linked copy](https://github.com/user-attachments/files/19175526/HUSB238A.Register.Information.Rev0.1.pdf)
- [Official GF180 template](https://github.com/TinyTapeout/ttgf-verilog-template)

The RTL and device model were written for this project. Register-interface
facts were checked against the HUSB238A documents; no third-party driver source
was copied.
