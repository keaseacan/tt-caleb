# EPR AVS candidate

This candidate is separate from the fixed-voltage submission at `a4284be9`.
It targets the same GF180 **1x1 tile**, **10 MHz** clock and external **HUSB238A**.
The button/I2C/fault/load pins are unchanged. This candidate replaces the
optional seven-segment output with a parallel voltage/status byte to save area.
No MCU firmware performs voltage selection.

## Button behavior

- At startup, explicitly select and confirm 5 V or the lowest usable fixed offer.
- On an ordinary source, retain the fixed 5/9/12/15/20 V sequence, skipping
  absent offers and capacity below 1 A.
- On an EPR-capable source, UP from fixed 15 V requests AVS 16 V; UP from
  fixed 20 V requests AVS 21 V. The HUSB238A must enter EPR and obtain EPR
  source capabilities before the AVS request is issued.
- In AVS, UP/DOWN change the target by 1 V within 15..28 V. The upper end
  saturates. DOWN from AVS 15 V first establishes fixed 12/9/5 V according to
  availability while still in EPR, then exits EPR and reconfirms the SPR
  contract before enabling the load. UP can subsequently enter AVS again.
- Presses during negotiation and simultaneous UP/DOWN presses are ignored.
- This is 1 V user control, not fractional-step AVS control.

EPR entry is prioritized above a confirmed fixed 15/20 V when the source
advertises EPR capability. There is no automatic fixed-PDO fallback after entry
fails. In particular, an EPR charger used with an SPR-only cable can stop at
fixed 15 V and fail the next UP request instead of offering fixed 20 V. Reset
returns to the startup voltage; it does not remove the cable limitation.
This candidate is intended for validation with an EPR-capable charger and cable.

## Parallel readout

| Pins | Meaning |
|---|---|
| uo[4:0] | Confirmed integer volts; zero while LOAD_EN is low |
| uo[5] | Confirmed AVS contract; zero while LOAD_EN is low |
| uo[6] | Latched protocol or external fault |
| uo[7] | Waiting for a contract, with no latched fault |
| uio[6:7] | Unused inputs, replacing former digit-driver outputs |

For example, 5 V fixed reads 0x05; 28 V AVS reads 0x3C; waiting reads 0x80;
a latched fault reads 0x40. The devkit can display these bits. Decoding an
output byte in test equipment is `volts = output_byte & 0x1f`; the next three
bits are AVS/error/waiting. A standalone numeric display needs external
decoding. The ASIC still controls the buttons and power path autonomously.

## Register and qualification choices

Interface facts were checked against HUSB238A Register Information Rev. 0.1,
Tables 14, 23, 24, 29, 30, 32, 33, 37, 38, 39, 54, 55 and 69, publicly linked
from the repository README. The reference PDF and third-party driver code are
not distributed in this repository.

Enable EPR AVS in USER_CFG3 while leaving PPS and SPR AVS disabled. Configure
SPR/EPR sink PDP as 20/28 W. The host commands EPR entry, waits for the EPR
status flag, commands EPR capability retrieval, and polls the result. The
HUSB238A owns PD packets, cable checks and EPR keep-alive; the model does not
verify those on-wire behaviors.

Only source AVS encodings for the standard 15..28, 15..36 and 15..48 V ranges
are accepted. Reject reserved minimums, unknown/rounded maximum encodings and
absent AVS capability. The advertised PDP must provide at least 1 A at the
source's full advertised maximum: 28, 36 or 48 W, respectively. A 36/48 V source
is usable within our 28 V limit; this candidate never requests above 28 V.

AVS request voltage uses the split 9-bit 100 mV encoding at 0x1E and 0x20.
The current field at 0x20 is 20 in 50 mA units, requesting 1 A. Select EPR AVS
with PDO_SELECT=30, then issue GO=1. Confirmation requires EPR mode,
PD_CONTRACT=13, at least 1 A reported in APDO current units, suitable
capabilities/PDP, attachment, idle AMS, no device/thermal fault and measured
VBUS within three ADC counts of the target. Two consecutive polls must pass.

VBUS_MEASUREMENT is documented as an 8-bit value at 125 mV/count. A +/-3-count
window is +/-375 mV, so adjacent 1 V targets cannot share an accepted code.
This deliberately narrow window needs validation against actual ADC/source
accuracy and may reject otherwise usable hardware. It cannot qualify 48 V;
there is no full-48-V candidate here.

## Failure and hardware limits

EPR entry denial, missing/invalid capability and an unconfirmed request time out
with the load disconnected. There is no automatic retry or SPR fallback after
an attempted EPR transition fails. Reset or detach recovers protocol faults.
An I2C error requires reset. EPR loss or capability/PDP withdrawal after an AVS
request latches an error and drops the load after poll detection. Raw HUSB/eFuse
fault inputs still gate the load immediately.

Reset while the external device remains in EPR first establishes and measures
the chosen fixed SPR PDO at 20 V or below, then commands EPR exit, waits for the
EPR flag to clear, and requests/confirms the fixed PDO again in SPR mode. A
fixed-PDO GO while still in EPR must use EPR_Request in the HUSB238A. The model
rejects exit with an AVS/EPR contract or unsettled/high VBUS; no automatic
step-down by GO Exit is assumed. The eFuse fault latch, reset and deselection guards
remain active. The 1 A request is not an electronic current limiter.

The external power path, connectors, cable, regulator, MOSFETs, capacitors and
protection must support the selected voltage and the HUSB238A's autonomous
startup behavior. Independent OVP/current limiting remains required. A 28 V
request limit is not a hardware overvoltage clamp. No real charger, cable,
HUSB238A or power-board test has been performed.

## Verification

`scripts/run_tests.py` runs the original fixed-mode benches and two AVS benches.
The independent I2C model checks command order, split voltage/current fields
and capability/range limits. The AVS integration bench covers the complete
15..28 V sweep, return to SPR and reentry, 25.5 V encoding boundary, adjacent
ADC mismatches, insufficient current/PDP, denied entry, reserved ranges, EPR
loss, source capability withdrawal, rejection, raw faults, detach, NACK, reset
and deselection. The production bench uses the exact synthesized defaults and
150 ms attach delay, sweeps 16..28 V, checks the parallel voltage/status byte,
saturation, fault latching and reset while still in EPR.

The exit ordering follows USB PD commanded-exit rules: establish an SPR PDO
contract before EPR_Mode Exit. See the [TI USB-C engineering guide, EPR
sequence](https://www.ti.com/lit/eb/slyy228/slyy228.pdf) and USB PD specification
section 6.4.10.3.1. Real HUSB238A handling of fixed-PDO GO commands while in EPR
still requires analyzer-backed validation.

See physical-results.md for measured area, all nine timing corners and the
routed-gate result. Register-model testing does not establish USB compliance
or real-device interoperability.
