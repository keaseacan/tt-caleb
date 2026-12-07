# External board and pin allocation

## Architecture

```mermaid
flowchart LR
    BTN[UP / DOWN] --> ASIC[Tiny Tapeout GF180\npolicy + packet handling + I2C]
    ASIC <-->|3.3 V open-drain I2C| PHY[FUSB302BMPX]
    PHY <-->|protected CC1 / CC2| USB[USB-C charger]
    USB -->|VBUS| POWER[Protection + current-limited load switch]
    ASIC -->|LOAD_EN| POWER
    POWER --> LOAD[Load terminals]
    POWER -->|FAULT_N| ASIC
    ASIC --> DISP[Optional two-digit display]
```

The FUSB302B supplies the sink Rd terminations and CC analog interface. Do not
add a second pair of 5.1 kOhm pull-downs in parallel with its enabled Rd.

## Tiny Tapeout pins

| Pin | Signal | Direction / electrical behaviour |
|---|---|---|
| `ui_in[0]` | UP | Active-high button; external pull-down |
| `ui_in[1]` | DOWN | Active-high button; external pull-down |
| `ui_in[7:2]` | Unused | Tie to a defined logic level |
| `uo_out[6:0]` | SEG_A through SEG_G | Active-high segment outputs; current-limiting resistors |
| `uo_out[7]` | Decimal point | Driven low in this version |
| `uio[0]` | SCL | Open drain: drive low or release; read back for stretching |
| `uio[1]` | SDA | Open drain: drive low or release |
| `uio[2]` | INT_N | Input; connected, but this implementation polls registers |
| `uio[3]` | FAULT_N | Active-low external fault input; pull up to 3.3 V |
| `uio[4]` | LOAD_EN | Output to load-switch/eFuse enable; external pull-down |
| `uio[5]` | READY | Output; high when a confirmed, fault-free contract enables the load |
| `uio[6]` | DIGIT_TENS | Active-high digit-driver control |
| `uio[7]` | DIGIT_ONES | Active-high digit-driver control |
| `clk` | Clock | 10 MHz for default build |
| `rst_n` | Reset | Active low |

All signals crossing to Tiny Tapeout are 3.3 V logic with common ground. VBUS is
not connected to a Tiny Tapeout GPIO. Supplies are additional to this signal list.
Display wiring assumes a common-cathode display with external low-side digit
transistors. Leave display outputs unloaded if not using a display.

## FUSB302B connection requirements

| Connection | Proposed arrangement |
|---|---|
| Device | FUSB302BMPX, 7-bit address **0x22**; suffixes may change the address |
| VDD | Regulated 3.3 V; connect every VDD pin and decouple per the datasheet |
| GND | Ground pins and exposed thermal pad to common ground |
| SCL/SDA | `uio[0:1]`, each with a 4.7 kOhm pull-up to 3.3 V |
| INT_N | `uio[2]`, open-drain output with pull-up to 3.3 V |
| CC1/CC2 | Corresponding connector CC pins through suitable CC protection |
| CC receiver capacitance | Account for PCB and protection-device capacitance; datasheet recommends 200-600 pF total per CC |
| VBUS sense | Protected connector VBUS, ahead of the load switch |
| VCONN | Both internal VCONN switches disabled in RTL; finalize unused supply-pin treatment against the manufacturer reference circuit |

The FUSB302B CC pins are not high-voltage power pins. A CC protection device is
appropriate for connector short-to-VBUS and ESD events. Its capacitance and
powered/unpowered behaviour must be checked with the complete schematic.

## Power path

For this first version, size the board for fixed PDOs through 20 V and operation
up to the configured 1 A request. Include source tolerances and transients when
choosing voltage ratings. Use an external eFuse/load switch that provides:

- suitable operating and absolute-maximum voltage ratings;
- current limiting appropriate to the configured request, including tolerance;
- 3.3 V-compatible enable and open-drain fault output;
- controlled inrush and an external LOAD_EN pull-down;
- appropriate reverse-current handling for the intended load.

Current limiting is independent of the PD Request. Changing REQUEST_CURRENT in
the ASIC also requires reviewing the load-switch limit and PCB ratings. During a
voltage change the load is disconnected; this board is not a seamless bench-supply
regulator.

The easiest bring-up arrangement powers Tiny Tapeout and FUSB302B from the demo
board's regulated 3.3 V. A self-powered carrier instead needs a regulator that
survives every requested VBUS voltage, plus clock and project-selection circuitry.

## Before PCB fabrication

This is a connection specification, not a checked schematic or BOM. Finalize the
protection/eFuse selection, VCONN treatment, exact package pin numbers, transient
ratings, input capacitance, current-limit tolerance and power sequencing before
ordering a board. Use the FUSB302B reference schematic and the chosen protection
and power-switch datasheets as the owning electrical sources.
