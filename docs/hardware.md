# PPS and AVS24 board connections

The HUSB238A handles USB-C/PD. The ASIC captures DIP settings, controls I2C,
checks contract/voltage status and gates an external load switch. This is a
connection specification, not a reviewed schematic, PCB or final BOM.
All GPIOs use 3.3 V logic and a common ground. This candidate's pins differ
from the accepted fixed-PDO build and the five-switch AVS alternative.

## Pinout revision

**This 100 mV candidate changes PR #5's wiring:** SCL moves 0->2, SDA 1->3,
APPLY 2->0, FAULT_N 3->1 (all numbers are uio bit indices). Other bits stay.
The I2C pair matches [Tiny Tapeout's recommendation](https://tinytapeout.com/specs/pinouts/#i2c-optional-interrupt-and-reset).
Do not wire optional Pmod INT/RESET to the custom APPLY/FAULT_N controls.
The [pinout audit](avs-100mv-candidate.md#tiny-tapeout-pinout-audit) describes
port widths, OE directions, reset/deselection and test coverage.

## ASIC connections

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

## HUSB238A wiring

| HUSB238A pin | Connection |
|---|---|
| VDD (5) | Stable regulated 3.3 V, datasheet decoupling |
| GND / exposed pad (17) | Common ground |
| ADDR/ORIENT (8) | 900 kOhm to GND, selecting I2C address **0x42** |
| SDA (9), SCL (10) | uio[3], uio[2]; proposed 4.7 kOhm pull-ups to 3.3 V |
| INT_N (11) | Not connected to ASIC; optional board test point with pull-up |
| EN_N (12) | Low to enable the device's operation |
| FAULT/OUT2 (13) | uio[5]; ASIC configures fault indication, normal polarity |
| FLGIN (14) | Defined low if unused; follow the selected protection circuit |
| CC1 (3), CC2 (4) | Corresponding USB-C CC pins with suitable protection |
| VBUS (16) | Connector VBUS per the manufacturer reference circuit |
| GATE (15) | Only to the manufacturer-approved external power-switch circuit, if used |
| EN_HVDCP/OUT1 (7) | Datasheet strap to GND; this build disables HVDCP |
| DEBUG_N (6) | Datasheet 900 kOhm strap to GND |
| D+/D- (1/2) | Follow the manufacturer circuit; USB data is outside this project |

Check the exact purchased suffix/package against its current datasheet before
PCB fabrication. HUSB238 (without A), FUSB302B and HUSB238A are not interchangeable.
The HUSB238A provides Rd internally; do not add duplicate CC pull-downs.

## Power, measurement and faults

- Independently protect and current-limit the power path. PPS and AVS request 1 A;
  fixed-mode >=1 A checks qualify capacity while HUSB238A chooses RDO current.
- HUSB238A may autonomously negotiate a higher startup VBUS before the ASIC
  selects 5 V. The controller can also survive reset in an earlier EPR contract.
  Rate all upstream components and protect for these cases; 24 V requested
  maximum is not a physical overvoltage clamp.
- LOAD_EN stays low during reset, deselection, unqualified startup/transitions,
  invalid/OFF inputs and faults. Raw HUSB_FAULT high/FAULT_N low inhibits it
  immediately; the synchronized latch clears on reset or detected detach.
- The 125 mV/count ADC provides a coarse +/-375 mV PPS check. Fresh completion
  and matched contract qualify fine requests; actual 100 mV accuracy is untested.
- Attachment/status changes have polling latency. Failed PD negotiation needs
  reset/detach; bus errors need reset. A locally rejected input can recover with
  valid APPLY. Reset reapplies current switches; DIP=0 boots OFF.

Use the carrier's stable supply for first tests. A self-powered board needs
a regulator surviving PD resets/startup VBUS, clock and project selection.
Complete schematic/protection/rating/layout review before PCB ordering.
Use a PD analyzer, calibrated meter, scope and electronic load for validation.

See [combined mode encoding and transition rules](combined-candidate.md).

## Selection and reset

Assert the dedicated rst_n low before selecting/reselecting this project.
Keep it low for at least ten 10 MHz clock cycles after selection, then release.
LOAD_EN is disabled during reset/deselection and needs an external pull-down.
Do not rely on register retention across selection or chip power changes.
