# Validation

## Scope

The active candidate is HUSB238A fixed-PDO + eight-switch PPS (3.3..21 V,
100 mV user increments) plus EPR AVS (15..24 V, 100 mV user increments), requested
1 A. The 28 V AVS and PPS-only builds remain separate PR #3/#4 alternatives. The register model does not simulate CC analog behavior, PD
packets, cable/source policy, ADC accuracy or real PPS maintenance timing.
No real-device or power-board test has been performed.

## RTL and routed gates

`scripts/run_tests.py` runs six pin-level benches:

- tb_husb: fixed offers, unavailable/low-current offers, GPIO/OFF/busy,
  debounce/held APPLY, invalid boot, ADC/current, AMS, faults, detach, NACK,
  stretch, interrupted-read reset recovery and stuck SCL/SDA.
- tb_husb_production: exact 10 MHz defaults, 150 ms attach, fixed 5/9/15/20 V,
  status/handshake, unavailable 12 V, fault latch and deselection.
- tb_husb_pps: all 178 targets 3.3..21 V; all reserved PPS codes; three APDOs;
  8.1/8.2 V register boundary; 21 V encoding; identical targets, OFF, bounce,
  held APPLY and busy rejection; rejected adjacent targets with overlapping
  ADC envelopes and stale completion; rounded-range rejection; minimum/current
  failures, capability withdrawal, PPS/fixed mode changes, faults and NACK.
- tb_husb_pps_production: exact defaults/public DUT pins; 3.3/8.1/8.2/11/11.1/
  20.9/21 V; APDO/encoding, capture/OFF/rejection, PPS/fixed transitions,
  reset while the external controller remains in EPR, fault latch/reset/deselect.

- tb_husb_avs24: automatic 24 V startup, all 91 AVS targets, reserved-code sweep, upper/lower cap, explicit fixed20
  versus AVS20.0, denied entry, PPS/AVS/fixed transitions, staging through 9 V when
  5 V is below 1 A, ADC/current/PDP/range checks, rejected neighbors with stale completion and
  suppressed failure IRQ, EPR loss, faults and NACK/reset.
- tb_husb_combined_production: exact 10 MHz/public pins/150 ms attach, boot24,
  cap, PPS20.9, AVS15.0/15.1/16.1/19.9/20.0/20.1/23.9/24.0, fixed20, status/OFF, faults, reset/EPR exit/deselect.

The PPS and combined production benches are also used against the final routed netlist with
GF180 functional cells. No SDF timing-simulation pass is claimed; extracted
OpenSTA checks setup/hold at all nine corners. Physical metrics, source/test
hashes and test-log evidence are in physical-results.md/physical-metrics.json.

## Remaining hardware work

1. Confirm exact purchased HUSB238A suffix/revision, PPS encoding and W1C
   completion/failure behavior, including rejected neighboring requests.
2. Review the schematic, independent OVP/current limiting and component ratings.
3. Test DIP bit order/mode, startup OFF, APPLY/ACK/release, invalid/busy behavior,
   reset and no intermediate load-enable pulse. Start without a load at fixed 5 V.
4. Measure all PPS target steps with a calibrated meter; 125 mV ADC sampling
   and the coarse window cannot establish 100 mV accuracy.
5. Test multiple chargers, cable orientations, APDO ranges/current/PDP limits,
   actual rejection versus rounded summaries, detach, PD resets and load steps.
6. Observe sustained PPS periodic requests and timeout recovery with a PD
   analyzer; the HUSB238A owns protocol maintenance, which the model cannot prove.
7. Test EPR entry from a measured fixed SPR contract, exit back to SPR before
   PPS/fixed load enable, reset from EPR, EPR cable checks and sustained keep-alive.

Passing layout/precheck establishes reported macro checks, not USB compliance
or a functional production power board. Historical FUSB and AVS results do
not validate this PPS implementation.

## Pinout verification

The active I2C pair is uio[2]=SCL, uio[3]=SDA, following the recommended
Tiny Tapeout two-wire mapping. APPLY=uio[0], FAULT_N=uio[1], LOAD_EN=uio[4],
HUSB_FAULT=uio[5], MODE=uio[6], ACK=uio[7]. All six benches use these public
pins. Production benches assert input pins never drive and I2C data is always
zero/released, including reset/deselection. The standard top-level ports and
all 24 metadata labels are checked against the GF180 template and synthesis
port JSON; the official GDS action also validates the top-level interface.
See avs-100mv-candidate.md for the primary guideline links and optional-pin caveat.
