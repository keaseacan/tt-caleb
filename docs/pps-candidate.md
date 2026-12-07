# PPS details for the combined candidate

This combined candidate builds on the verified eight-switch PPS version in
[PR #4](https://github.com/keaseacan/tt-caleb/pull/4), checkpoint `3df5ef9`.
The five-switch 28 V AVS alternative remains in
[PR #3](https://github.com/keaseacan/tt-caleb/pull/3), checkpoint `24ffe9e`.
The accepted fixed-PDO submission at `a4284be9` remains unchanged. This branch
does not submit a new Tiny Tapeout revision.

See [combined modes and AVS protocol](combined-candidate.md).

## Eight-switch encoding

In **PPS mode** (uio[6]=1), the unsigned DIP byte is the requested voltage in
**100 mV units**: voltage = code / 10 V. Codes **33..210** select **3.3..21 V**.
Code **0** means downstream OFF. Codes 1..32 and 211..255 are rejected.

| Voltage | Decimal code | Switches ui[7]..ui[0] |
|---|---:|---|
| OFF | 0 | 00000000 |
| 3.3 V | 33 | 00100001 |
| 5.0 V | 50 | 00110010 |
| 8.1 V | 81 | 01010001 |
| 8.2 V | 82 | 01010010 |
| 9.0 V | 90 | 01011010 |
| 12.0 V | 120 | 01111000 |
| 20.0 V | 200 | 11001000 |
| 21.0 V | 210 | 11010010 |

In **fixed/AVS mode** (uio[6]=0), integer codes select fixed PDOs or 15..24 V
AVS as detailed in combined-candidate.md. The exact fixed offer must advertise >=1 A.
There is no silent fallback for an explicit unavailable target. The charger
must support PPS to use PPS mode; a fixed-only source can use fixed mode.
The requested PPS operating current is 1 A. This does not limit load current.

Connect each DIP switch to 3.3 V with its own 10 kOhm pull-down. Set switches
and MODE >=1 ms before pressing APPLY and hold them through ACK. Press
APPLY for >=25 ms, then release for >=25 ms. Data and mode changes alone do
nothing. The static parallel bus is qualified by the synchronized/debounced
strobe; it is not an asynchronous streaming interface.

At reset or a detected reattachment, qualify 5 V (or the lowest usable fixed
offer) with the downstream load disconnected, then automatically capture the
DIP byte and mode. A boot target of 3.3 V never enables an intermediate 5 V
rail at the load. OFF or invalid boot settings stay off. Reset restarts this
sequence and reapplies the current switches; it is not an OFF command.

ACK confirms capture, not PD completion. REJECT records local rejection:
reserved codes, no detected >=1 A PPS offer, unavailable fixed PDO, or a
nonzero APPLY while busy. Such captures disconnect the load without issuing
a new PD command; the next valid APPLY can recover. Accepted/OFF captures
clear REJECT. The automatic startup capture also updates it.

READY can be high while OFF. OFF disconnects the downstream load without
renegotiating upstream VBUS, including after a pending operation completes.
An identical valid target/mode is accepted without renegotiation. Held APPLY
does not recapture changed data. OFF uses normal debounce; the raw fault
inputs provide the immediate load-inhibit path.

## Pin allocation

| Pin | Signal | Connection |
|---|---|---|
| ui[7:0] | TARGET[7:0] | Eight DIP switches to 3.3 V, individual 10 kOhm pull-downs; ui[0] is LSB |
| uio[0] | SCL | Open drain, proposed 4.7 kOhm pull-up to 3.3 V |
| uio[1] | SDA | Open drain, proposed 4.7 kOhm pull-up to 3.3 V |
| uio[2] | APPLY | Active-high button to 3.3 V, 10 kOhm pull-down |
| uio[3] | FAULT_N | Active-low external eFuse fault, pull-up to 3.3 V |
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

## PPS request and qualification

This is **100 mV request resolution**, not guaranteed 100 mV output accuracy.
HUSB238A encodes PPS requests in 20 mV units with a 3 V offset: for DIP code N,
request_code = (N-30)*5. Write the low byte to 0x1A, current=20 (1 A in 50 mA
units) to 0x1B, and the upper two voltage bits plus PPS PDO selection to 0x19.
Clear stale W1C request events at 0x09, then issue GO=1 at 0x18.

The host polls all three PPS APDO summaries (0x72..0x74) and the shared range
summary (0x75). It picks the first >=1 A offer whose summarized range covers
the target. Maximum bins are treated as 5.9/11/16/21 V; minimum bins as
3.3/3.3/5 V, with the reserved minimum rejected. These fields are rounded
summaries, not raw APDO endpoints. An initially accepted request can therefore
fail actual source negotiation. That produces ERROR and keeps the load off;
it does not fall back to another voltage or retry another APDO.

Every changed request clears the old contract-match and completion state. PPS
selection waits for a range-summary read belonging to the new target.
Two polls must confirm attachment, PD communication, idle AMS, matching APDO,
>=1 A contract capacity, a fresh I_PD_HV indication for PPS and
acceptable measured VBUS. I_Go_Fail fails closed. The independent model tests
rejection of a neighboring 100 mV request on the same APDO while the old ADC
value lies inside both envelopes: stale completion must not enable that rail.

VBUS measurement is 125 mV/count. The PPS acceptance envelope is +/-375 mV;
it cannot independently resolve adjacent 100 mV settings. Fine selection is
confirmed through the PD request/completion path, with the ADC providing a
coarse physical-voltage check. This is not a precision regulator or independent
OVP circuit. Source voltage/current accuracy and real completion-event behavior
must be measured on hardware. Fixed-mode ADC windows remain approximately +/-5%.

PPS and EPR AVS are enabled with USER_CFG3=0x4F, minimum PPS sink voltage
3.3 V, SPR sink PDP=21 W and EPR sink PDP=24 W. AVS mode performs EPR entry
as described in combined-candidate.md.
If a live HUSB238A was left in EPR before ASIC reset, first establish and
measure a fixed SPR PDO <=20 V, command EPR exit, and reconfirm SPR before
applying the DIP target. The model rejects premature EPR exit.

The HUSB238A owns USB-PD packets and PPS protocol maintenance. The register
model does not verify actual PPS periodic requests/timeout behavior; validate
sustained operation with a PD analyzer on the exact device revision.

## Limits and verification

Clock 10 MHz, I2C 100 kHz, APPLY debounce 20 ms, poll interval about 10 ms
plus serial transactions, negotiation timeout 1.2 s. Protocol/status faults
clear after a detected detach; bus errors need reset. External fault latches
clear on reset/detected detach. Raw HUSB_FAULT high or FAULT_N low gates the
load immediately; attachment/status changes have polling latency.

No real HUSB238A/charger/cable/board test has been performed. The power path
requires independent OVP/current limiting and ratings for autonomous startup
VBUS and previously established contracts. See hardware.md, validation.md
and physical-results.md. The register reference is linked in README; no
third-party driver or reference PDF is distributed in this repository.
