# USB-PD voltage selector: EPR AVS candidate

A hardware UP/DOWN controller for an external **HUSB238A**, targeting **one
Tiny Tapeout GF180 tile**. No MCU firmware executes the button/voltage control.
The HUSB238A runs the USB-C and USB-PD protocols.

This branch adds a **15..28 V EPR AVS candidate**, with 1 V button steps.
The previously submitted fixed-voltage build is commit `a4284be9`; this branch
does not replace that submission. See [AVS scope](docs/avs-candidate.md).

This is experimental silicon: RTL and physical checks do not establish
interoperability with a real HUSB238A, charger, cable or power board. Read
[validation](docs/validation.md) and [physical results](docs/physical-results.md).

## What it does

- Starts by requesting 5 V, or the lowest usable advertised voltage.
- UP/DOWN step through available fixed **5, 9, 12, 15 and 20 V** offers.
  Missing offers and offers below 1 A are skipped; the ends do not wrap.
- With an EPR-capable source, UP above a confirmed fixed 15/20 V contract
  enters EPR and requests the next integer AVS voltage. AVS steps cover
  **15..28 V**, request **1 A**, and saturate at 28 V. DOWN below AVS 15 V
  first establishes a lower fixed contract, then exits EPR and reconfirms SPR.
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
UP/DOWN buttons without a computer or MCU doing negotiation. The devkit can
read the output bits; a standalone numeric display needs external decoding.

For fixed offers the **1 A threshold is a capacity check**; the HUSB238A chooses
the RDO current. AVS explicitly requests 1 A. Neither mode regulates current:
use an external current limiter. PPS, SPR AVS and voltages above 28 V are outside
this candidate's scope. A source advertising EPR but failing entry or AVS
qualification leaves the load off and requires reset/detach to recover.

Default clock is **10 MHz**, I2C is **100 kHz**, button debounce is **20 ms**,
polling is approximately **10 ms**, and negotiation timeout is **1.2 s**.
Buttons pressed during negotiation are ignored. Request rejection or an
unconfirmed voltage leaves the load off and eventually reports an error.
Protocol/status faults clear after a detected detach; an I2C bus error requires
reset. External fault latches clear on reset or a detected detach.

## Understanding the files

Verilog describes circuits that operate together on each clock edge. A state
machine is a register holding the current step, plus logic deciding the next
step. This design follows: initialize HUSB238A -> poll -> select voltage ->
request -> verify -> enable load.

| File | Purpose |
|---|---|
| `src/tt_um_caleb_pd_sink.v` | Pins, millisecond timer, buttons, parallel readout and final load guard |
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
