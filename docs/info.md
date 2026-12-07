## How it works

This chip is a hardware voltage selector for an external HUSB238A USB-PD sink
controller. It has UP/DOWN buttons and does not require MCU firmware. The
HUSB238A performs the USB-C electrical signalling and USB-PD negotiation.

The ASIC selects advertised fixed 5, 9, 12, 15 and 20 V offers with at least
1 A capacity. Missing voltages are skipped; the ends do not wrap. An external
load is disconnected during voltage changes. Two consecutive polls must show
the requested contract, sufficient current, idle communication and acceptable
measured VBUS before LOAD_EN becomes high. The HUSB238A chooses the RDO current;
an external eFuse sets the load's current limit.

The design uses a 10 MHz clock and 100 kHz I2C. An optional two-digit display
shows the confirmed voltage, `--` while unconfirmed and `Er` on error. PPS,
AVS and EPR are outside this version's scope. This implementation is a model-
tested prototype; real-device and power-board validation are still required.

## How to test

Run `python3 scripts/run_tests.py` with Python and Icarus Verilog installed.
The tests exercise the actual I2C pins against an independent device model.

For hardware bring-up, use a stable 3.3 V supply, select the Tiny Tapeout
project, supply 10 MHz, and hold reset low for at least ten clock cycles.
Start without a load. UP/DOWN are ui[0:1], HUSB238A FAULT is ui[2] (active high),
SCL/SDA are uio[0:1], INT_N is uio[2] (polling is used), and external FAULT_N
is uio[3]. LOAD_EN and READY are uio[4:5]. Both fault inputs need defined levels.

The display uses uo[0:6] for a-g and uio[6:7] for tens/ones drivers. Decimal
point uo[7] is low. Buttons need external pull-downs and the optional display
needs current-limiting resistors and digit drivers.

Verify the voltage with instruments before attaching a load. The HUSB238A may
autonomously establish a different startup contract before this ASIC requests
5 V. Use independently protected power-path components rated for that behavior.

## External hardware

- HUSB238A, with 7-bit I2C address 0x42 selected via its ADDR/ORIENT strap.
- USB-C connector, appropriate CC protection and datasheet decoupling.
- Regulated 3.3 V logic supply and common ground.
- SCL/SDA pull-ups to 3.3 V; an INT_N pull-up if connected.
- A protected, independently current-limited load switch/eFuse controlled by LOAD_EN.
- Two buttons; optional two-digit common-cathode display and drivers.

VBUS and the HUSB238A GATE power-control node do not connect to Tiny Tapeout
GPIOs. The HUSB238A supplies its own CC sink terminations. See the repository's
hardware document for the connection specification and remaining board work.
