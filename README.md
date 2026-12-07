# Eight-switch PPS and AVS in 0.1 V steps

An MCU-free hardware controller for **HUSB238A**, targeting **one Tiny Tapeout
GF180 tile**. Eight DIP switches request PPS 3.3..21 V or EPR AVS 15..24 V,
both in **0.1 V steps at a requested 1 A**. APPLY captures changes; HUSB238A
performs USB-C signalling, negotiation and protocol maintenance.

This separate candidate adds fine AVS settings to the verified 1 V AVS version
merged in [PR #5](https://github.com/keaseacan/tt-caleb/pull/5). It changes the
AVS switch encoding. This branch does not itself submit a Tiny Tapeout revision.
The earlier [PPS-only #4](https://github.com/keaseacan/tt-caleb/pull/4) and
[five-switch 28 V AVS #3](https://github.com/keaseacan/tt-caleb/pull/3) remain
separate alternatives. Read [validation](docs/validation.md) and
[physical results](docs/physical-results.md). Hardware interoperability,
voltage accuracy and the power board remain unverified.

## Mode and switch encoding

MODE=uio[6] high selects PPS; codes **33..210** mean 3.3..21.0 V.
MODE low selects fixed or AVS: integer codes **5/9/12/15/20** explicitly select
those fixed PDOs; codes **150..240** select **15.0..24.0 V AVS**. Code 0 means
load OFF in either mode. Other codes are rejected without a PD request.

| Mode | Target | Decimal code | ui[7]..ui[0] |
|---|---|---:|---|
| PPS, high | 12.0 V | 120 | 01111000 |
| PPS, high | 21.0 V | 210 | 11010010 |
| Fixed/AVS, low | 20 V fixed | 20 | 00010100 |
| Fixed/AVS, low | 15.0 V AVS | 150 | 10010110 |
| Fixed/AVS, low | 20.1 V AVS | 201 | 11001001 |
| Fixed/AVS, low | 24.0 V AVS | 240 | 11110000 |
| Either | Load OFF | 0 | 00000000 |

The distinction is deliberate: code 20 stays SPR fixed 20 V, while code 200
requests EPR AVS 20.0 V even if fixed 20 V is offered. Missing fixed offers are
rejected; there is no automatic fixed-to-AVS fallback. Old AVS codes 16..24
from PR #5 are no longer valid AVS requests. PPS code 240 is invalid.
AVS needs an EPR-capable source and cable. Maximum requested voltage stays 24 V.

Change data/mode, then APPLY; changing switches alone does not renegotiate.
Startup captures them after qualifying an internal fixed rail with the load
OFF. EPR entry first measures a usable fixed SPR contract; exit first returns
to a measured fixed SPR contract while in EPR, commands exit, and reconfirms
SPR before enabling a PPS/fixed load. Reset uses the same ordering.

Both programmable modes store the target in 100 mV units. AVS writes that byte
directly to 0x1E; 24 V=240 keeps voltage MSB zero in current register 0x20.
The shared ADC check uses a coarse +/-375 mV envelope at 125 mV/count. Neighboring
0.1 V targets overlap; **fresh PD completion** is required for each changed target.
Request resolution does not establish 0.1 V measured accuracy. See
[AVS candidate details](docs/avs-100mv-candidate.md).

## Eight-switch PPS encoding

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

In **fixed/AVS mode** (uio[6]=0), fixed codes 5/9/12/15/20 are integer volts;
AVS codes 150..240 are in 100 mV units. The exact fixed offer must advertise >=1 A.
There is no silent substitution of a different voltage. The charger
must support PPS to use PPS mode; a fixed-only source can use fixed mode.
The requested PPS operating current is 1 A. This does not limit load current.

Connect each DIP switch to 3.3 V with its own 10 kOhm pull-down. Set switches
and MODE >=1 ms before pressing APPLY and hold them through ACK. Press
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

All eight ui inputs are DIP data. APPLY uses uio[0], HUSB_FAULT to uio[5],
MODE to uio[6] and ACK uses uio[7]. The output byte is **status**, including AVS on uo[5]. The I2C pair moves to the recommended uio[2] SCL / uio[3] SDA positions;
APPLY moves to uio[0] and FAULT_N to uio[1]. AVS data encoding changes
from integer volts to 100 mV units. It differs from the older five-switch design. See [complete pin table](docs/hardware.md).

Use HUSB238A (A variant) at **7-bit I2C address 0x42**, stable 3.3 V, clock/reset/
project selection, I2C pull-ups and an independently protected/current-limited
downstream power path. VBUS and HUSB238A GATE never connect to GPIOs.
The carrier MCU can provide project selection and clock; it sends no voltage
commands. There is no completed/reviewed PCB in this repository.

## Verification and files

```sh
python scripts/run_tests.py
```

Python 3 and Icarus Verilog are required. Six benches cover fixed PDOs, PPS and AVS:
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

See [100 mV AVS mode choices](docs/avs-100mv-candidate.md) and [PPS protocol choices](docs/pps-candidate.md), [hardware](docs/hardware.md)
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

The optimized host stores only the ADC window result after a fresh VBUS read,
removing the eight-bit sampled-voltage register. It invalidates that result on
changed targets, new GO commands, detach/reset and staging-goal changes. The
request/contract/completion checks and two fresh poll qualifications remain.
