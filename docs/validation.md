# Validation

## Functional scope

The current implementation targets **HUSB238A**, not FUSB302B. The manufacturer
datasheet and HUSB238A Register Information Rev. 0.1 were used for the command,
status and ADC fields. No real HUSB238A/charger testing has been performed.

## RTL tests

`python scripts/run_tests.py` compiles and runs four pin-level benches against
an independently written device model.

`tb_husb` checks the 0x42 I2C address and initialization writes, repeated START
reads, available voltage selection, missing/low-current offers, newly available
12 V, DIP-only changes, APPLY bounce, every reserved code, identical-target
requests, OFF, busy rejection, ACK/release, recovery without reset, measured-VBUS
qualification, autonomous startup at a higher voltage, AMS revalidation, request
rejection, ordinary detach/reattach, external and HUSB238A faults, status faults,
reset/deselection, ACK/NACK, valid clock stretching and a stuck bus.
It also checks thermal shutdown, an insufficient-current contract, fallback
from an insufficient-current 5 V offer and timeout with no usable offers.
Reset is exercised while the slave drives SDA low mid-read. The single-master
I2C engine clocks up to nine recovery bits before attempting a fresh START;
a persistently stuck line still fails closed. Held APPLY does not recapture
changed DIP data, and an invalid boot setting remains off and recoverable.

`tb_husb_production` uses the exact production RTL defaults: 10 MHz clock,
20 ms debounce, approximately 10 ms polling and 1.2 s negotiation timeout. The
independent model includes 150 ms attach delay, delayed contract completion and
later VBUS settling. It checks boot OFF/READY, DIP/APPLY/ACK/REJECT, exact
5/9/15/20 V, unavailable 12 V, fault latching and deselection through
public chip pins, including the fixed-voltage/status output byte.

The model checks register behavior. It does not simulate CC analog thresholds,
PD waveforms, real source policy, protection circuitry or ADC accuracy.

`tb_husb_avs` and `tb_husb_avs_production` exercise the EPR AVS candidate.
See [avs-candidate.md](avs-candidate.md) for the exact scope and failure cases.
The production bench checks the parallel voltage/status byte through public
pins, including automatic boot to 24 V without an intermediate enabled rail,
16..28 V, direct fixed 20 V preference, invalid/OFF/same-target captures, 28 V
AVS and a latched-fault indication.

## Gate and physical checks

See [physical-results.md](physical-results.md) for the exact tested source,
flow version, one-tile result, timing corners, electrical checks and gate-test
outcome. Gate-level functional simulation and static timing are distinct checks.
Icarus SDF timing-check support is incomplete; full setup/hold analysis is done
by OpenSTA with extracted parasitics.

The former FUSB302B results are historical and do not validate this HUSB238A
implementation. They are retained under `archive/fusb302/`.

## Remaining hardware validation

1. Confirm the register behavior with the exact HUSB238A suffix/revision bought.
2. Complete and review the external schematic and protection/power components.
3. Test startup and PD resets from a stable supply, both cable orientations,
   multiple chargers and unsupported voltage offers.
   For AVS, verify EPR entry/exit, source/cable checks and keep-alive behavior
   with a PD analyzer. Compare the real ADC to a calibrated meter at every
   target, including the 25.5 V request-encoding boundary.
4. Measure VBUS transitions, fault response and load steps with a PD analyzer,
   oscilloscope and electronic load.
5. Verify DIP pull-downs, bit ordering, startup capture, APPLY debounce/ACK/release,
   rejected settings, OFF and parallel output levels. Test DIP=0 before any load.
   Confirm no intermediate LOAD_EN pulse when booting at a higher target.
6. Verify any optional external display decoder.

Passing generated-layout checks establishes the reported macro checks; it does
not establish USB-IF compliance or guarantee that a real board will operate.
