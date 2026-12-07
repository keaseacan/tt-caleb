## How it works

This hardware controller selects voltages through an external HUSB238A without
MCU voltage-selection firmware. Eight DIP switches encode PPS voltage in
100 mV units: 33=3.3 V, 50=5 V, 120=12 V, 210=21 V. A mode input chooses
fixed codes 5/9/12/15/20 or AVS codes 150..240 for 15.0..24.0 V in 0.1 V steps.
Missing fixed offers reject; AVS needs an EPR-capable source/cable. Code 0 is downstream OFF in either mode.
APPLY captures data and mode. Startup automatically captures the switches after
qualifying an internal fixed rail with the load disconnected.

Changed requests disconnect the load. Two polls must confirm the matching
contract, fresh programmable-request completion, >=1 A capacity, idle communication and measured
VBUS. PPS requests 1 A; the external eFuse provides actual current limiting.
The ADC has 125 mV resolution with a +/-375 mV programmable-mode window: 100 mV is requested
resolution, not an independently verified output accuracy. Actual source ranges
can be narrower than rounded HUSB summaries; rejected/unconfirmed PD requests
leave the load off and report ERROR. AVS establishes a measured fixed SPR contract before EPR entry; returning
to PPS/fixed establishes SPR before EPR exit. No request exceeds 24 V.

## How to test

Run `python3 scripts/run_tests.py` with Python and Icarus Verilog. Tests exercise
real I2C pins against an independent device/source model.

Use stable 3.3 V. Assert reset before selecting or reselecting the project;
supply 10 MHz and keep reset low for >=10 clocks after selection. Start without a load and with all DIP switches OFF. Connect each data
switch to 3.3 V with its own 10 kOhm pull-down. For PPS strap uio[6] high.
Set the byte/mode >=1 ms before pressing APPLY, hold through ACK, and allow
>=25 ms high and >=25 ms release. DIP or mode changes alone do nothing.

| Pin | Signal | Connection |
|---|---|---|
| ui[7:0] | TARGET[7:0] | Eight DIP switches to 3.3 V, individual 10 kOhm pull-downs; ui[0] is LSB |
| uio[2] | SCL | Open drain, proposed 4.7 kOhm pull-up to 3.3 V |
| uio[3] | SDA | Open drain, proposed 4.7 kOhm pull-up to 3.3 V |
| uio[0] | APPLY | Active-high button to 3.3 V, 10 kOhm pull-down |
| uio[1] | FAULT_N | Active-low external eFuse fault, pull-up to 3.3 V |
| uio[4] | LOAD_EN | Downstream power-switch enable, external pull-down |
| uio[5] | HUSB_FAULT | HUSB238A FAULT/OUT2, active high, defined logic level |
| uio[6] | MODE | High: PPS; low: fixed/AVS. Strap or switch, hold stable through capture |
| uio[7] | ACK | APPLY captured; high until debounced release |
| uo[0] | READY | Internal contract qualified; can accept a nonzero target |
| uo[1] | REJECT | Last capture failed local validation or was busy |
| uo[2] | ERROR | Latched protocol, bus or external fault |
| uo[3] | WAITING | No qualified internal contract, no error |
| uo[4] | PPS_ACTIVE | Qualified PPS with downstream load enabled |
| uo[5] | AVS_ACTIVE | Qualified AVS with downstream load enabled |
| uo[6] | LOAD_ON | Mirror of LOAD_EN |
| uo[7] | ATTACHED | Last polled attachment state |
| clk | Clock | 10 MHz |
| rst_n | Reset | Active low; hold at least ten clocks |

Example PPS switch bytes (ui[7] first): 3.3 V=00100001, 5 V=00110010,
12 V=01111000, 20 V=11001000, 21 V=11010010. In fixed mode, 5 V=00000101
and 20 V=00010100; AVS 24 V=11110000 (decimal 240); AVS 20.1 V=11001001 (201). The input encoding and pinout differ from the AVS alternative.

ACK confirms capture, not negotiation completion. READY can be high while OFF.
Local invalid/busy captures set REJECT and stay off; a valid APPLY recovers.
Protocol faults require reset/detach; I2C faults require reset. Reset reapplies
the switches. OFF disconnects downstream power while upstream VBUS can remain.
Raw HUSB_FAULT high or external FAULT_N low immediately inhibits the load.

Verify voltages with instruments before attaching a load. Test fixed 5 V first,
then PPS with a compatible charger. This is model-tested hardware with actual
HUSB238A/charger/cable, sustained PPS operation and power-board testing pending.

## External hardware

Use HUSB238A at 7-bit address 0x42, suitable USB-C/CC protection and decoupling,
regulated 3.3 V, I2C pull-ups, clock/reset/project selection, the switches and
an independently protected/current-limited power path. INT_N is not connected
to the ASIC; polling is used and uio[0] is APPLY. VBUS and GATE never connect
to ASIC GPIO. Rate upstream parts for autonomous startup and earlier contracts;
the requested 24 V limit is not an OVP clamp. See hardware.md/avs-100mv-candidate.md/pps-candidate.md.

The I2C pair follows Tiny Tapeout's recommended upper-row mapping:
uio[2]=SCL, uio[3]=SDA. This differs from PR #5. uio[0:1] are custom APPLY
and FAULT_N controls, not the optional Pmod INT/RESET interface. See the
pinout audit in avs-100mv-candidate.md before wiring a board.
