## How it works

This chip is a hardware voltage selector for an external HUSB238A USB-PD sink
controller. It has UP/DOWN buttons and does not require MCU firmware. The
HUSB238A performs the USB-C electrical signalling and USB-PD negotiation.

The ASIC selects advertised fixed 5, 9, 12, 15 and 20 V offers with at least
1 A capacity. Missing voltages are skipped; the ends do not wrap. An external
load is disconnected during voltage changes. Two consecutive polls must show
the requested contract, sufficient current, idle communication and acceptable
measured VBUS before LOAD_EN becomes high. For fixed PDOs the HUSB238A chooses the RDO current;
an external eFuse sets the load's current limit.

This candidate adds EPR AVS in 1 V steps over 15..28 V. With an EPR-capable
source, UP above fixed 15/20 V enters EPR and selects AVS 16/21 V. In AVS,
UP/DOWN step by 1 V; DOWN below 15 V establishes a lower fixed offer before
EPR exit, then reconfirms SPR before enabling the load.
The upper end saturates at 28 V. AVS explicitly requests 1 A and qualifies the
advertised range/PDP, EPR status, contract current and measured voltage. Its
ADC window is +/-375 mV; independent hardware protection remains required.

The design uses a 10 MHz clock and 100 kHz I2C. The output byte reports integer
volts on uo[4:0], AVS on uo[5], error on uo[6] and waiting on uo[7]. Voltage
and AVS fields are zero while LOAD_EN is low. PPS,
SPR AVS and requests above 28 V are outside this version's scope. It is a model-
tested prototype; real-device and power-board validation are still required.

## How to test

Run `python3 scripts/run_tests.py` with Python and Icarus Verilog installed.
The tests exercise the actual I2C pins against an independent device model.

For hardware bring-up, use a stable 3.3 V supply, select the Tiny Tapeout
project, supply 10 MHz, and hold reset low for at least ten clock cycles.
Start without a load. UP/DOWN are ui[0:1], HUSB238A FAULT is ui[2] (active high),
SCL/SDA are uio[0:1], INT_N is uio[2] (polling is used), and external FAULT_N
is uio[3]. LOAD_EN and READY are uio[4:5]. Both fault inputs need defined levels.

Buttons need external pull-downs. uio[6:7] are unused inputs. Read uo[4:0] as
an integer voltage; for example 0x05 means fixed 5 V and 0x3C means AVS 28 V.
Waiting is 0x80; a latched fault is 0x40. A numeric display needs external decoding.

Verify the voltage with instruments before attaching a load. The HUSB238A may
autonomously establish a different startup contract before this ASIC requests
5 V. Use independently protected power-path components rated for that behavior.

## External hardware

- HUSB238A, with 7-bit I2C address 0x42 selected via its ADDR/ORIENT strap.
- USB-C connector, appropriate CC protection and datasheet decoupling.
- Regulated 3.3 V logic supply and common ground.
- SCL/SDA pull-ups to 3.3 V; an INT_N pull-up if connected.
- A protected, independently current-limited load switch/eFuse controlled by LOAD_EN.
- Two buttons; optional external voltage/status display and decoder.

VBUS and the HUSB238A GATE power-control node do not connect to Tiny Tapeout
GPIOs. The HUSB238A supplies its own CC sink terminations. See the repository's
hardware document for the connection specification and remaining board work.
