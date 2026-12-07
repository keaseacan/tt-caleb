# Eight-switch USB-PD PPS voltage selector

An MCU-free hardware controller for **HUSB238A**, targeting **one Tiny Tapeout
GF180 tile**. Eight DIP switches request **3.3..21 V PPS in 0.1 V steps**.
APPLY captures a change; a mode strap selects fixed 5/9/12/15/20 V instead.
The external HUSB238A performs USB-C signalling and USB-PD negotiation.

This is a candidate branch, separate from the accepted fixed-PDO submission
at `a4284be9`. The verified five-switch 28 V AVS alternative remains in
[PR #3](https://github.com/keaseacan/tt-caleb/pull/3), checkpoint `24ffe9e`.
The combined PPS + AVS trial exceeded one tile; this candidate prioritizes
eight-switch PPS plus fixed PDOs. No new Tiny Tapeout revision is submitted
by creating or updating this branch.

This is experimental silicon. RTL/layout results do not establish real-device
interoperability, ADC accuracy, USB compliance or a reviewed power board.
Read [validation](docs/validation.md) and [physical results](docs/physical-results.md).

## Eight-switch encoding

In **PPS mode** (uio[6]=1), the unsigned DIP byte is the requested voltage in
**100 mV units**: voltage = code / 10 V. Codes **33..210** select **3.3..21 V**.
Code **0** means downstream OFF. Codes 1..32 and 211..255 are rejected.

| Voltage | Decimal code | Switches ui[7]..ui[0] |
|---|---:|---|
| OFF | 0 | 00000000 |
| 3.3 V | 33 | 00100001 |
| 5.0 V | 50 | 00110010 |
| 8.1 V | 81 | 01010001 |
| 8.2 V | 82 | 01010010 |
| 9.0 V | 90 | 01011010 |
| 12.0 V | 120 | 01111000 |
| 20.0 V | 200 | 11001000 |
| 21.0 V | 210 | 11010010 |

In **fixed mode** (uio[6]=0), the code is integer volts: only **5, 9, 12, 15,
20** and OFF=0 are accepted. The exact fixed offer must advertise >=1 A.
There is no silent fallback for an explicit unavailable target. The charger
must support PPS to use PPS mode; a fixed-only source can use fixed mode.
The requested PPS operating current is 1 A. This does not limit load current.

Connect each DIP switch to 3.3 V with its own 10 kOhm pull-down. Set switches
and PPS_MODE >=1 ms before pressing APPLY and hold them through ACK. Press
APPLY for >=25 ms, then release for >=25 ms. Data and mode changes alone do
nothing. The static parallel bus is qualified by the synchronized/debounced
strobe; it is not an asynchronous streaming interface.

At reset or a detected reattachment, qualify 5 V (or the lowest usable fixed
offer) with the downstream load disconnected, then automatically capture the
DIP byte and mode. A boot target of 3.3 V never enables an intermediate 5 V
rail at the load. OFF or invalid boot settings stay off. Reset restarts this
sequence and reapplies the current switches; it is not an OFF command.

ACK confirms capture, not PD completion. REJECT records local rejection:
reserved codes, no detected >=1 A PPS offer, unavailable fixed PDO, or a
nonzero APPLY while busy. Such captures disconnect the load without issuing
a new PD command; the next valid APPLY can recover. Accepted/OFF captures
clear REJECT. The automatic startup capture also updates it.

READY can be high while OFF. OFF disconnects the downstream load without
renegotiating upstream VBUS, including after a pending operation completes.
An identical valid target/mode is accepted without renegotiation. Held APPLY
does not recapture changed data. OFF uses normal debounce; the raw fault
inputs provide the immediate load-inhibit path.

## Pins and hardware

All eight ui inputs are DIP data. APPLY moves to uio[2], HUSB_FAULT to uio[5],
PPS_MODE to uio[6] and ACK uses uio[7]. The output byte is **status**, replacing
the former voltage/display byte. This pinout differs from PR #3 and the
accepted fixed-PDO prototype. See [complete pin table](docs/hardware.md).

Use HUSB238A (A variant) at **7-bit I2C address 0x42**, stable 3.3 V, clock/reset/
project selection, I2C pull-ups and an independently protected/current-limited
downstream power path. VBUS and HUSB238A GATE never connect to GPIOs.
The carrier MCU can provide project selection and clock; it sends no voltage
commands. There is no completed/reviewed PCB in this repository.

## Verification and files

```sh
python scripts/run_tests.py
```

Python 3 and Icarus Verilog are required. Four benches cover fixed PDOs and PPS:
integration/fault tests plus exact 10 MHz production settings. The PPS unit bench
sweeps all 178 targets and tests APDO selection, encoding, stale-event rejection,
GPIO/OFF/busy behavior, ADC/current checks, source limits and faults.

```sh
python scripts/run_gate_test.py --bench husb_pps_production \
  --netlist /path/to/design.nl.v --cells /path/to/gf180mcu_fd_sc_mcu7t5v0.v \
  --primitives /path/to/primitives.v
```

Gate simulation uses functional cells without SDF; extracted OpenSTA reports
provide setup/hold timing. GitHub runs RTL, documentation, GF180 layout and
Tiny Tapeout precheck. Generated files remain in ignored build/run directories.

| File | Purpose |
|---|---|
| src/tt_um_caleb_pd_sink.v | Pins, DIP/APPLY capture, startup and load guard |
| src/husb238a_control.v | HUSB238A fixed/PPS control and qualification |
| src/button_debounce.v | APPLY synchronization/debounce |
| src/i2c_register.v, src/i2c_byte.v | Open-drain I2C with bounded startup recovery |
| test/husb238a_model.v | Independent register/source model |
| test/tb_husb*.v | Fixed/PPS integration and production benches |
| info.yaml, src/config.json | Metadata, pins, 1x1 allocation and flow settings |

See [PPS protocol choices](docs/pps-candidate.md), [hardware](docs/hardware.md)
and [validation](docs/validation.md). Verilog describes concurrent circuits;
the host state machine initializes, polls, requests, verifies and enables.

## References

- [HUSB238A product page](https://en.hynetek.com/2643.html)
- [HUSB238A datasheet](https://www.hynetek.com/uploadfiles/site/219/news/ebc04ecb-03e3-4e21-bf36-24dd12fb4448.pdf)
- [Register Information Rev. 0.1, public link](https://github.com/user-attachments/files/19175526/HUSB238A.Register.Information.Rev0.1.pdf)
- [Official GF180 template](https://github.com/TinyTapeout/ttgf-verilog-template)

RTL/model were written for this project from register-interface facts; no
third-party driver source was copied. Historical FUSB302B results are under
docs/archive/fusb302 and its source remains in Git history.
