## How it works

This is an MCU-free hardware voltage selector for an external HUSB238A USB-PD
sink controller. The HUSB238A handles USB-C signalling, PD negotiation, cable
discovery and EPR keep-alive. Five DIP switches encode the target integer volts;
APPLY captures it. Exact advertised fixed 5/9/12/15/20 V offers are preferred.
Other integer targets in 15..28 V use EPR AVS when the source supports EPR.
Code zero means downstream OFF; unsupported/invalid/busy requests leave it off.

The load is disconnected through startup and voltage changes. Two polls must
confirm the requested contract, >=1 A capacity, idle communication and measured
VBUS before LOAD_EN can assert. AVS requests 1 A and uses a +/-375 mV ADC window.
An external eFuse provides actual current limiting and independent protection.
The ASIC first qualifies an internal startup fixed rail, then automatically
captures the DIP setting without enabling an intermediate voltage at the load.
Reset/reattachment reapplies the DIP setting. Fixed-PDO transitions from EPR
establish an SPR contract before EPR exit and reconfirmation.

The clock is 10 MHz, I2C 100 kHz, APPLY debounce 20 ms, polling about 10 ms,
and negotiation timeout 1.2 s. PPS, SPR AVS and >28 V are outside this design.
This is a model-tested prototype; hardware interoperability remains untested.

## How to test

Run `python3 scripts/run_tests.py` with Python and Icarus Verilog.
For bring-up use a stable 3.3 V supply, select the project, supply 10 MHz and
hold reset low for at least ten clocks. Start without a load and with DIP=0.

| Pins | Connection |
|---|---|
| ui[0] | APPLY button to 3.3 V, 10 kOhm pull-down |
| ui[1] | Unused, tie low |
| ui[2] | HUSB238A FAULT, active high, defined level |
| ui[7:3] | Five DIP switches to 3.3 V, individual 10 kOhm pull-downs; ui[3] is bit 0 |
| uio[0:1] | SCL/SDA, open drain with 3.3 V pull-ups |
| uio[2] | Optional INT_N, polling used |
| uio[3] | External FAULT_N, active low with pull-up |
| uio[4] | LOAD_EN, external pull-down |
| uio[5] | READY: internal contract qualified, nonzero target can be accepted |
| uio[6] | REJECT: last target invalid, unavailable or busy |
| uio[7] | ACK: APPLY captured, high until debounced release |

Set DIP to 00101 for 5 V, 01001 for 9 V, 01100 for 12 V, 01111 for 15 V,
10100 for 20 V, 11000 for 24 V or 11100 for 28 V (bits ui[7]..ui[3]). Set data
>=1 ms before APPLY, hold through ACK, read REJECT, then release for >=25 ms.
DIP changes alone do nothing. OFF=00000 disconnects the load, not upstream VBUS.
An identical valid target is accepted without renegotiation. Invalid/busy input
rejection recovers with a valid APPLY; protocol faults need reset/detach and
I2C faults need reset. Reset automatically reapplies the DIP setting.

uo[4:0] reports confirmed integer volts, uo[5] AVS, uo[6] ERROR and uo[7]
WAITING. Voltage/AVS are zero while LOAD_EN is low. Examples: fixed 5 V=0x05,
AVS 28 V=0x3C, waiting=0x80, fault=0x40. READY can be high while OFF.
Check actual voltage using instruments before connecting a load. Test ordinary
fixed voltages first; AVS needs an EPR-capable source/cable and rated power path.

## External hardware

Use HUSB238A at 7-bit address 0x42, USB-C/CC protection, regulated 3.3 V,
datasheet decoupling, clock/reset/project selection, I2C pull-ups, five switches,
APPLY and an independently protected/current-limited load switch. VBUS and
HUSB238A GATE never connect to ASIC GPIOs. HUSB238A supplies its own Rd.
Its autonomous startup VBUS may differ from the requested target; rate and
protect the power board accordingly. This repository contains a connection
specification, not a reviewed PCB. See hardware.md and avs-candidate.md.
