# External board and pin allocation

## Architecture

```mermaid
flowchart LR
    BTN[DIP switches + APPLY] --> ASIC[Tiny Tapeout: selection, checks, I2C]
    ASIC <-->|3.3 V I2C| HUSB[HUSB238A: USB-C and PD engine]
    USB[USB-C charger] <-->|CC1 / CC2| HUSB
    USB -->|VBUS| POWER[Protected, current-limited load switch]
    ASIC -->|LOAD_EN| POWER
    POWER --> LOAD[Load]
    POWER -->|FAULT_N| ASIC
    HUSB -->|FAULT| ASIC
    ASIC --> READOUT[Parallel voltage/status outputs]
```

The HUSB238A performs PD negotiation. The ASIC selects voltages and qualifies
the reported contract and VBUS measurement before enabling the external load.
The board is a connection specification, not a reviewed PCB or final BOM.
This branch adds a 15..28 V EPR AVS candidate. See [AVS scope](avs-candidate.md).
Components for a 20 V prototype need review before any 28 V test. The charger
and cable must support EPR. The DIP/APPLY interface uses the pinout below. The
display pins provide a parallel voltage/status byte.

## ASIC pins

| Pin | Signal | Connection |
|---|---|---|
| ui[0] | APPLY | Active-high button to 3.3 V, 10 kOhm pull-down |
| ui[1] | Unused | Tie low |
| ui[2] | HUSB_FAULT | HUSB238A FAULT/OUT2, active high at 3.3 V |
| ui[7:3] | TARGET_VOLTS[4:0] | DIP switches to 3.3 V, each with 10 kOhm pull-down; ui[3] is LSB |
| uo[4:0] | VOLTS | Confirmed voltage as a binary integer; zero while LOAD_EN is low |
| uo[5] | AVS | High for a qualified AVS contract with LOAD_EN high |
| uo[6] | ERROR | Latched protocol or external fault |
| uo[7] | WAITING | No confirmed contract, no latched error |
| uio[0] | SCL | Open drain; pull up to 3.3 V |
| uio[1] | SDA | Open drain; pull up to 3.3 V |
| uio[2] | INT_N | Optional interrupt connection; polling is used |
| uio[3] | FAULT_N | Active-low external eFuse fault; pull up to 3.3 V |
| uio[4] | LOAD_EN | Downstream switch enable, external pull-down |
| uio[5] | READY | Qualified internal contract; accepts nonzero target, can be high while OFF |
| uio[6] | REJECT | Last attempted target rejected |
| uio[7] | ACK | Debounced APPLY captured, clears after debounced release |
| clk | Clock | 10 MHz |
| rst_n | Reset | Active low; hold for at least ten clock cycles |

The optional seven-segment driver was removed to fit AVS with stronger cells.
A standalone numeric display needs external decoding; the devkit can read the
parallel bits directly. All ASIC signals are 3.3 V logic with
common ground. VBUS and high-voltage gate-drive nodes stay on the power board.

See [DIP timing, encodings and handshake](avs-candidate.md#dip-switches-and-apply).

## HUSB238A wiring

| HUSB238A pin | Connection |
|---|---|
| VDD (5) | Stable regulated 3.3 V, datasheet decoupling |
| GND / exposed pad (17) | Common ground |
| ADDR/ORIENT (8) | 900 kOhm to GND, selecting I2C address **0x42** |
| SDA (9), SCL (10) | uio[1], uio[0]; proposed 4.7 kOhm pull-ups to 3.3 V |
| INT_N (11) | uio[2], pull-up to 3.3 V; optional for this polling build |
| EN_N (12) | Low to enable the device's operation |
| FAULT/OUT2 (13) | ui[2]; ASIC configures fault indication, normal polarity |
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

## Power and fault behavior

- The HUSB238A may initially negotiate an autonomous contract before the ASIC
  requests 5 V. Rate all upstream parts for the device's actual startup behavior
  and include independent hardware overvoltage protection.
- LOAD_EN controls a separate downstream, current-limited power path. It is held
  low through reset, deselection, startup and unconfirmed voltage transitions.
- Fixed-PDO 1 A checks measure available/contracted capacity; the HUSB238A chooses
  that RDO current. EPR AVS explicitly requests 1 A. Neither limits load current.
  Set the external eFuse limit separately.
- The ASIC uses the HUSB238A's internal VBUS ADC, not an independent ASIC ADC.
  Fixed-PDO acceptance codes correspond to approximately +/-5% around each target.
  The AVS window is +/-375 mV to distinguish adjacent 1 V targets; real ADC
  accuracy and source settling remain to be validated. The measurement encoding
  is not used to qualify requests above 28 V.
- Raw HUSB_FAULT high or external FAULT_N low immediately gates LOAD_EN low.
  Fault latching uses synchronized samples. Detach/status changes are detected
  by polling, so their response is bounded by the poll/transaction interval.
- A failed PD negotiation leaves the load disconnected; reset or detach to recover.
  Invalid/unsupported/busy DIP captures set REJECT and leave the load off, but
  the next valid APPLY can recover. OFF does not remove upstream VBUS. Reset
  reapplies the DIP setting; use DIP=0 for an OFF restart.
  I2C communication failures latch until reset.

Bring up from the carrier's stable 3.3 V supply first. A self-powered board
needs a regulator that remains powered through PD resets and tolerates startup
VBUS, as well as clock/project-selection circuitry.

Complete the schematic, protection choice, component voltage/current ratings,
power sequencing and layout review before ordering a PCB. Validate with a PD
analyzer, oscilloscope and electronic load before connecting a final load.
