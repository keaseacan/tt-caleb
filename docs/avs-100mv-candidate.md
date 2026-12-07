# 100 mV PPS and AVS candidate

Builds on the verified one-tile 1 V AVS controller in PR #5. This branch keeps
its EPR sequencing, 1 A requests, 24 V cap, debounce, handshake, startup,
OFF and raw fault behavior. It changes AVS switch encoding and qualification.

## Encoding

With MODE high, codes 33..210 select PPS in 100 mV units. With MODE low,
150..240 select all **91 AVS targets** from 15.0 to 24.0 V in 100 mV units.
The separate fixed codes 5/9/12/15/20 select those exact advertised >=1 A PDOs.
Code 0 is load OFF. All other codes reject locally; 16..24 are not old-style
AVS aliases. Missing fixed 15/20 V does not automatically request AVS; use
150/200 for that. Code 200 explicitly uses AVS even when fixed 20 V is offered.
Data and MODE must be stable >=1 ms before APPLY and through ACK.

## Implementation

The existing 8-bit goal register stores 100 mV units for both PPS and AVS.
AVS writes the byte directly to 0x1E; <=240 keeps voltage MSB zero in 0x20,
which holds current=20 (1 A). The integer-to-decivolt AVS scaler and separate
integer ADC window are removed. PPS keeps its 20 mV offset encoding internally.

Both modes qualify measured VBUS with the existing +/-375 mV coarse envelope
and two stable polls. The 125 mV ADC cannot distinguish every 100 mV neighbor.
Fresh W1C-cleared request completion is therefore mandatory; rejected or
unconfirmed changes keep the load OFF despite an overlapping old-rail ADC value.
No claim of 100 mV analog accuracy or hardware interoperability is made.

EPR entry/exit, conservative standard 28/36/48 V range/PDP checks, fixed-SPR
staging, current/status checks and HUSB-owned protocol maintenance are unchanged.
A 24 V requested cap is not overvoltage protection. Use the protected power
path and ratings described in hardware.md; real device/cable/charger tests,
sustained operation and PD-analyzer verification remain outstanding.

## Verification

The AVS unit bench sweeps all 91 targets and register encodings, rejects every
reserved fixed/AVS-mode code, checks upper/lower limits, explicit fixed versus
AVS 15/20 V, stale completion and rejected neighboring requests in both directions,
EPR ordering, ADC/current/PDP/range faults, raw fault latching and NACK/reset.
The production bench uses exact 10 MHz defaults and public pins, including
15.0/15.1/16.1/19.9/20.0/20.1/23.9/24.0 V, PPS/fixed transitions and reset from EPR.
See validation.md and physical-results.md for measured results and limitations.

## Tiny Tapeout pinout audit

The standard top-level directions and widths match the official GF180 template:
8 ui inputs, 8 uo outputs, 8 uio input/output/OE signals, clk, active-low rst_n,
and project enable ena. No internal tristates are inferred; OE controls the pads.
SCL=uio[2] and SDA=uio[3] follow Tiny Tapeout's recommended top-row I2C pair.
Their output data is always zero and OE=1 only pulls low; external pull-ups
supply high. OE is zero for APPLY[0], FAULT_N[1], HUSB_FAULT[5] and MODE[6].
LOAD_EN[4] and ACK[7] are outputs. Reset/deselection disables every OE and load.
All 8 ui bits are switch data; clock and reset use the dedicated standard ports.

This changes the previous prototype's SCL/SDA/APPLY/FAULT_N wiring. The optional
Pmod INT/RESET pins are not implemented as a generic peripheral interface;
uio[0:1] are custom controls and must not be connected to a peripheral RESET/INT
without reviewing its wiring. The interface uses 3.3 V and common ground;
never connect VBUS or a high-voltage gate directly to a digital pin.

References: [GPIO interface](https://tinytapeout.com/specs/gpio/),
[recommended I2C pinout](https://tinytapeout.com/specs/pinouts/#i2c-optional-interrupt-and-reset),
[GF180 top-level template](https://github.com/TinyTapeout/ttgf-verilog-template/blob/main/src/project.v).
The general GPIO page's SKY130 electrical figures are not GF180 signoff data;
use the GF180 flow and board supply requirements for electrical checks.

The optimized host stores only the ADC window result after a fresh VBUS read,
removing the eight-bit sampled-voltage register. It invalidates that result on
changed targets, new GO commands, detach/reset and staging-goal changes. The
request/contract/completion checks and two fresh poll qualifications remain.
