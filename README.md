# Tiny Tapeout USB-PD sink

RTL prototype for **Tiny Tapeout GF 26f / GF180**: a hardware state machine
controls an external **FUSB302BMPX** over I2C. No MCU runs the PD negotiation.

## Behaviour

- UP/DOWN step through the advertised **fixed** 5, 9, 12, 15 and 20 V offers in
  ascending voltage order. Unavailable voltages are skipped; the ends do not wrap.
- Prefers 5 V on attach, or the lowest usable offer if 5 V cannot supply the
  configured current. Default requested current is **1 A**; offers below that
  current are not used. The current is a synthesis parameter, not a current
  limit implemented inside the ASIC.
- Uses PD 2.0 messages and sink/UFP roles. PPS, AVS, EPR, role swaps, cable
  discovery, USB data and charging control are outside this version's scope.
- Switches the external load off before requesting another voltage, and enables
  it only after the Request has been acknowledged and Accept + PS_RDY received.
- Reject/Wait during a button-initiated change restores the previous contract.
- Answers Get_Sink_Cap and rejects role-swap requests. Handles Soft Reset,
  received Hard Reset, duplicate MessageIDs and bounded Hard Reset recovery.
  Recovery prefers the last confirmed voltage if it remains available.
- FAULT_N immediately gates off LOAD_EN and is latched. Unplug or reset to clear.
- Optional two-digit display shows the confirmed voltage (`05`, `09`, `12`,
  `15`, `20`), `--` while there is no confirmed contract, and `Er` on error.

The external charger sets VBUS. The ASIC does not generate or regulate power.

## Status and limitations

This is a first local implementation, **not a fabrication-ready or USB-IF
certified design**. See [validation.md](docs/validation.md) for the checks that
actually ran. It has not been tested with a real FUSB302B, charger or load.

The **1x1 trial failed placement**. The **1x2 trial completed the physical flow
and Tiny Tapeout precheck**, with worst setup slack +24.635 ns and hold slack
+0.370 ns at 10 MHz across nine corners. An independent local run matched these
timing results. **Slew and clock-fanout warnings remain**; this is not complete
physical signoff. See [physical-results.md](docs/physical-results.md) for the
measured results, constraints and remaining work. The official workflow currently
uses `ttgf26c`; confirm final GF26f submission requirements before tapeout.

Default clock is 10 MHz and I2C is 100 kHz. Changing the supplied clock requires
matching the RTL parameter, metadata and timing constraint. The optional display
needs external digit drivers; the demo board's single digit is not a drop-in
two-digit display.

PS_RDY is treated as voltage confirmation. There is no independent VBUS-window
measurement in this version. FIFO CRC validation, GoodCRC timing and physical
signalling rely on the FUSB302B. Unsupported/malformed protocol traffic and fault
recovery need further interoperability review before attaching a valuable load.

The Tiny Tapeout carrier may use its RP2040 to select the project and provide
the clock. That RP2040 does not execute this negotiator. A standalone carrier
still needs power, clock and Tiny Tapeout project-selection circuitry.

## Files

| File | Role |
|---|---|
| `src/tt_um_caleb_pd_sink.v` | Tiny Tapeout wrapper, timebase, display and load guard |
| `src/button_debounce.v` | Synchronization and 20 ms button debounce |
| `src/pd_fixed_policy.v` | Fixed-voltage selection and negotiation state machine |
| `src/fusb302_host.v` | Attachment, register setup, FIFOs, packet parsing and MessageIDs |
| `src/i2c_register.v` | Register/FIFO transactions with repeated START reads |
| `src/i2c_byte.v` | Open-drain I2C, acknowledgement and clock-stretch timeout |
| `test/tb_policy.v` | Policy scenarios independent of the physical interface |
| `test/fusb302_model.v` | Behavioural FUSB302B I2C slave and charger model |
| `test/tb_system.v` | Integration tests through the actual I2C pins |

## Run simulations

Install Python 3 and Icarus Verilog (`iverilog` and `vvp`), then:

```sh
python scripts/run_tests.py
```

For tool binaries outside PATH:

```sh
python scripts/run_tests.py --iverilog /path/to/iverilog --vvp /path/to/vvp
```

The script requires successful compilation and successful simulation for each
bench. Generated simulation files go in `build/`, not in the source tree.

## Connections and references

See [hardware.md](docs/hardware.md) for the proposed pin allocation and external
board. The primary implementation references are:

- [onsemi FUSB302B datasheet, Rev. 5](https://www.onsemi.com/pdf/datasheet/fusb302b-d.pdf)
- [Official Tiny Tapeout GF180 template](https://github.com/TinyTapeout/ttgf-verilog-template)
- [Earlier project discussed in this chat](https://github.com/jianqianggu/Art_science_tapeout/commit/0b8807b94a2ab075a419fc798336a263278700cc)

The Verilog and tests here were written for this prototype; the earlier project's
source files were not copied. Pin names partly follow the discussed FUSB302B
daughterboard convention. The current GF template was inspected for metadata and
flow settings; final GF26f-specific requirements must be checked before submission.
