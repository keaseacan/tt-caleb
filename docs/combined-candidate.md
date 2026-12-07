> Historical 1 V AVS candidate, merged in [PR #5](https://github.com/keaseacan/tt-caleb/pull/5).
> The active fine-step candidate is documented in [avs-100mv-candidate.md](avs-100mv-candidate.md).
> Its AVS switch encoding is different.

# Combined PPS and AVS24 candidate

This combined candidate builds on the verified eight-switch PPS version in
[PR #4](https://github.com/keaseacan/tt-caleb/pull/4), checkpoint `3df5ef9`.
The five-switch 28 V AVS alternative remains in
[PR #3](https://github.com/keaseacan/tt-caleb/pull/3), checkpoint `24ffe9e`.
The accepted fixed-PDO submission at `a4284be9` remains unchanged. This branch
does not submit a new Tiny Tapeout revision.

## Fixed/AVS mode, capped at 24 V

The eight-switch pinout and PPS encoding are unchanged. With **MODE=uio[6]
high**, codes 33..210 request PPS 3.3..21 V in 0.1 V steps. With **MODE low**,
codes are integer volts: prefer an exact advertised fixed **5/9/12/15/20 V**
offer with >=1 A capacity; otherwise use EPR AVS for **15..24 V**, in 1 V steps.
An EPR-capable source and cable are required for AVS. Fixed 20 V does not
attempt EPR when that fixed offer is usable, including with an SPR-only cable.

| Mode | Target | Decimal code | ui[7]..ui[0] |
|---|---|---:|---|
| PPS, high | 12.0 V | 120 | 01111000 |
| PPS, high | 21.0 V | 210 | 11010010 |
| Fixed/AVS, low | 20 V fixed preferred | 20 | 00010100 |
| Fixed/AVS, low | 22 V AVS | 22 | 00010110 |
| Fixed/AVS, low | 24 V AVS | 24 | 00011000 |
| Either | Load OFF | 0 | 00000000 |

MODE low rejects all nonzero codes outside exact usable fixed offers or
15..24 V AVS. Codes 25..255 never request AVS, even though the DIP bank has
eight bits. Codes 15/20 can use AVS when their fixed offers are unavailable.
PPS mode does not automatically switch to AVS: code 240 remains invalid there.
Change switches/mode, then APPLY; changing mode alone does not renegotiate.
Startup automatically captures both after an internal fixed rail is qualified
with the load disconnected. All existing OFF/ACK/REJECT/READY and raw fault
behavior remains; **uo[5] now reports qualified AVS with LOAD_EN high**.

The ASIC first establishes and measures a usable fixed SPR contract before
EPR entry, using the lowest >=1 A offer if 5 V is insufficient. It commands
EPR entry, waits for the EPR flag, obtains EPR source capabilities and then
requests AVS. Returning to PPS or a fixed PDO establishes a fixed SPR contract
while still in EPR, commands exit, and reconfirms SPR before enabling the load.
The independent model rejects EPR entry from PPS/unsettled VBUS and rejects
exit before a settled fixed contract <=20 V. Reset follows the same ordering.

Enable PPS and EPR AVS with USER_CFG3=0x4F; SPR/EPR sink PDP is 21/24 W.
Accept only standard EPR AVS 15..28/36/48 V source-range encodings and enough
advertised PDP for >=1 A at the source's full advertised maximum (28/36/48 W).
A higher-voltage source can be used, but this ASIC never requests above 24 V.
At <=24 V the 100 mV AVS request code fits in 8 bits (24 V=240); register 0x20
therefore contains current=20 (1 A), with voltage MSB zero. This removes the
AVS upper-voltage encoding logic needed by the 28 V alternative.

AVS qualification requires fresh request completion, matching APDO/current,
EPR status, valid range/PDP, idle communication and two measured-VBUS polls
within +/-375 mV. Adjacent 1 V AVS targets have non-overlapping ADC windows.
PPS uses the same coarse voltage envelope; 0.1 V request resolution still does
not establish 0.1 V physical accuracy. Denied entry, missing/invalid capabilities,
unconfirmed transitions and EPR capability loss leave the load off and report
ERROR. There is no automatic voltage fallback after an AVS attempt fails.

The EPR phase register keeps its literal two-bit encoding to reduce logic and
clock load. A registered load-qualification stage requires request-enable and
the qualified rail to overlap for a clock before LOAD_EN can assert. Raw fault,
reset and deselection inhibition remains combinational.

## Validation and limits

Existing fixed/PPS benches remain active, including all 178 PPS targets and
rejected neighboring targets with overlapping ADC envelopes. New AVS tests
cover automatic startup at 24 V, 15..24 V AVS including missing fixed offers,
the upper cap, identical targets/OFF, fixed20 preference with denied EPR entry,
PPS/AVS/fixed transitions and low-current 5 V staging via 9 V, strict EPR
entry/exit order, ADC/current/PDP/ranges, EPR loss, faults, NACK and reset.
The combined production bench uses exact 10 MHz defaults, public DUT pins and
150 ms attach delay, and is reused against the final routed netlist.

See validation.md and physical-results.md for measured checks and provenance.
No real HUSB238A/charger/cable/power-board validation has been performed.
The external power path needs independent OVP and current limiting and ratings
for autonomous startup/previous contracts. A 24 V requested limit is not OVP.
The HUSB238A owns PPS/EPR protocol maintenance, which the register model cannot
verify. Check actual completion events, ADC accuracy, sustained PPS/EPR
operation and on-wire EPR ordering with a PD analyzer on the purchased device.
