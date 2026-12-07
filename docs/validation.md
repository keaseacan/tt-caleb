# Validation

## Scope

The active candidate is HUSB238A fixed-PDO + eight-switch PPS (3.3..21 V,
100 mV user increments, requested 1 A). EPR AVS remains a separate PR #3
alternative. The register model does not simulate CC analog behavior, PD
packets, cable/source policy, ADC accuracy or real PPS maintenance timing.
No real-device or power-board test has been performed.

## RTL and routed gates

`scripts/run_tests.py` runs four pin-level benches:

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

The PPS production bench is also used against the final routed netlist with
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
7. Test reset from an earlier EPR contract: fixed SPR <=20 V before EPR exit.

Passing layout/precheck establishes reported macro checks, not USB compliance
or a functional production power board. Historical FUSB and AVS results do
not validate this PPS implementation.
