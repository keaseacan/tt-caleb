"""Collect measured LibreLane macro results; preserve source-file provenance."""
from __future__ import annotations
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
from pathlib import Path
import subprocess


def main() -> None:
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--run-dir',type=Path,required=True)
    parser.add_argument('--source-commit')
    parser.add_argument('--workflow-url')
    args=parser.parse_args()
    measured=datetime.now(timezone(timedelta(hours=8)))
    measured_label=f'{measured.day} {measured:%B %Y}'
    root=Path(__file__).resolve().parents[1]
    state_path=next(args.run_dir.glob('*-misc-reportmanufacturability/state_out.json'))
    metrics=json.loads(state_path.read_text())['metrics']
    config=json.loads((args.run_dir/'06-yosys-synthesis/config.json').read_text())
    corners=config['STA_CORNERS']
    rows=[]
    for corner in corners:
        def metric(name: str) -> float:
            return metrics[name+'__corner:'+corner]
        rows.append(dict(corner=corner,
            setup_slack_ns=metric('timing__setup__ws'),
            hold_slack_ns=metric('timing__hold__ws'),
            slew_violations=metric('design__max_slew_violation__count'),
            fanout_violations=metric('design__max_fanout_violation__count'),
            capacitance_violations=metric('design__max_cap_violation__count')))
    paths=[root/'info.yaml',*sorted((root/'src').glob('*.v')),root/'src/config.json']
    paths.extend(sorted((root/'src').glob('*.cells')))
    hashes={p.relative_to(root).as_posix():hashlib.sha256(p.read_bytes().replace(b'\r\n',b'\n')).hexdigest() for p in paths}
    commit=args.source_commit or subprocess.check_output(['git','rev-parse','HEAD'],cwd=root,text=True).strip()
    data=dict(measured_date=measured.date().isoformat(),source_commit=commit,source_sha256=hashes,source_hash_format='UTF-8, LF line endings',workflow_url=args.workflow_url,
        local_run=args.run_dir.name,librelane='3.0.14',pdk='gf180mcuD',
        pdk_revision='54435919abffb937387ec956209f9cf5fd2dfbee',tiles='1x1',
        clock_period_ns=float(config['CLOCK_PERIOD']),
        core_area_um2=metrics['design__core__area'],
        standard_cell_area_um2=metrics['design__instance__area__stdcell'],
        standard_cells=metrics['design__instance__count__stdcell'],
        flip_flops=metrics['design__instance__count__class:sequential_cell'],
        route_drc_errors=metrics['route__drc_errors'],
        magic_drc_errors=metrics['magic__drc_error__count'],
        lvs_errors=metrics['design__lvs_error__count'],
        antenna_violating_nets=metrics['antenna__violating__nets'],timing=rows)
    (root/'docs/physical-metrics.json').write_text(json.dumps(data,indent=2,allow_nan=False)+'\n')
    setup=min(r['setup_slack_ns'] for r in rows)
    hold=min(r['hold_slack_ns'] for r in rows)
    maxima={k:max(r[k] for r in rows) for k in ('slew_violations','fanout_violations','capacitance_violations')}
    report=f'''# GF180 one-tile results

Current architecture: **HUSB238A voltage selector**, source commit
[`{commit[:7]}`](https://github.com/keaseacan/tt-caleb/commit/{commit}).
Measured with LibreLane 3.0.14, gf180mcuD PDK revision
`54435919abffb937387ec956209f9cf5fd2dfbee`, on {measured_label}.

The local **1x1 tile** flow completed placement, clock-tree synthesis, routing,
extraction, GDS generation, Magic DRC and LVS. Clock constraint: **100 ns / 10 MHz**.
Worst setup slack: **+{setup:.6f} ns**. Worst hold slack: **+{hold:.6f} ns**.
Constraints include 20 ns input/output delays, 0.25 ns clock uncertainty,
5% early/late timing derating, propagated clocks and extracted parasitics.

## Nine-corner extracted timing

| Corner | Setup ns | Hold ns | Slew violations | Fanout violations | Cap violations |
|---|---:|---:|---:|---:|---:|
'''
    for r in rows:
        report+=f"| {r['corner']} | {r['setup_slack_ns']:+.6f} | {r['hold_slack_ns']:+.6f} | {r['slew_violations']} | {r['fanout_violations']} | {r['capacitance_violations']} |\n"
    report+=f'''
## Area and physical checks

- Core area: {data['core_area_um2']:,.0f} um2.
- Non-fill cell area: {data['standard_cell_area_um2']:,.1f} um2,
  including clock, repair, tap and endcap cells.
- Non-fill cells: {data['standard_cells']}; sequential cells: {data['flip_flops']}.
- Routing DRC: {data['route_drc_errors']}; Magic DRC: {data['magic_drc_errors']};
  LVS errors: {data['lvs_errors']}; antenna-violating nets: {data['antenna_violating_nets']}.
- Maximum electrical violation counts across corners: slew {maxima['slew_violations']},
  fanout {maxima['fanout_violations']}, capacitance {maxima['capacitance_violations']}.

Electrical violations, if nonzero above, remain unresolved physical signoff
work. Counts are pin checks, not unique nets. Filler area is excluded from the
reported non-fill area. KLayout DRC is disabled in the official base flow;
the DRC result above is Magic DRC. Full-chip IR-drop signoff is outside this macro run.

## Functional verification and limits

Functional test outcomes must be checked separately from this physical report.
See validation.md and the retained RTL and routed-gate logs for test evidence.
These gate tests use no SDF. A timing-annotated Icarus trial encountered unsupported
TIMINGCHECK entries and unmatched library timing paths; no timed-simulation pass
is claimed. Setup/hold results above come from extracted OpenSTA analysis.

No real HUSB238A, charger or power-board test has been performed. The internal
HUSB238A ADC, autonomous startup behavior and protection circuit need hardware
validation. A successful flow does not establish USB-PD compliance.

## Provenance

Source-file hashes and all nine timing rows are recorded in
[physical-metrics.json](physical-metrics.json). The local run is `{args.run_dir.name}`.
Large generated files remain in ignored build/run folders.
'''
    if args.workflow_url:
        report+=f'\n[GitHub layout run and artifacts]({args.workflow_url}).\n'
    (root/'docs/physical-results.md').write_text(report,encoding='utf-8')
    print(json.dumps(dict(setup_ns=setup,hold_ns=hold,area_um2=data['standard_cell_area_um2'],**maxima)))


if __name__=='__main__':
    main()
