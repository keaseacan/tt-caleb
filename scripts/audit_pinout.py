"""Check synthesized Tiny Tapeout ports and this controller's metadata labels.

Behavioral OE/open-drain/reset checks are in the public-pin production benches.
Requires PyYAML, already provided by the Tiny Tapeout tool environment.
"""
from pathlib import Path
import argparse
import json
import re
import yaml


class UniqueLoader(yaml.SafeLoader):
    pass


def unique_mapping(loader, node, deep=False):
    result = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in result:
            raise ValueError(f"Duplicate YAML key: {key}")
        result[key] = loader.construct_object(value_node, deep=deep)
    return result


UniqueLoader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, unique_mapping)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--netlist-json', type=Path, required=True)
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    info = yaml.load((root / 'info.yaml').read_text(), Loader=UniqueLoader)
    top = info['project']['top_module']
    ports = json.loads(args.netlist_json.read_text())['modules'][top]['ports']
    required = {'clk': ('input', 1), 'rst_n': ('input', 1), 'ena': ('input', 1),
                'ui_in': ('input', 8), 'uio_in': ('input', 8),
                'uo_out': ('output', 8), 'uio_out': ('output', 8),
                'uio_oe': ('output', 8)}
    assert set(ports) == set(required), 'Unexpected/missing top-level ports'
    for name, (direction, width) in required.items():
        assert (ports[name]['direction'], len(ports[name]['bits'])) == (direction, width), name
        assert not ports[name].get('upto', 0) and ports[name].get('offset', 0) == 0, name
    labels = {f'ui[{i}]': f'TARGET[{i}]' for i in range(8)}
    for group, names in [('uo', ['READY', 'REJECT', 'ERROR', 'WAITING', 'PPS_ACTIVE',
                                'AVS_ACTIVE', 'LOAD_ON', 'ATTACHED']),
                         ('uio', ['APPLY', 'FAULT_N', 'SCL', 'SDA', 'LOAD_EN',
                                  'HUSB_FAULT', 'MODE', 'ACK'])]:
        labels.update({f'{group}[{i}]': name for i, name in enumerate(names)})
    assert set(info['pinout']) == set(labels), 'Metadata must name exactly 24 user pins'
    for pin, label in labels.items():
        assert info['pinout'][pin].split()[0] == label, (pin, info['pinout'][pin], label)
    for filename in ['docs/info.md', 'docs/hardware.md', 'docs/pps-candidate.md']:
        rows = re.findall(r'^\|\s*((?:uio|uo)\[\d\])\s*\|\s*([A-Z_]+)',
                          (root / filename).read_text(), re.MULTILINE)
        assert len(rows) == 16 and len(dict(rows)) == 16, filename
        for pin, label in rows:
            assert label == labels[pin], (filename, pin, label, labels[pin])
    assert info['project']['tiles'] == '1x1'
    assert info['project']['clock_hz'] == 10000000
    print(json.dumps({'result': 'pass', 'top': top, 'ports': required, 'pinout': labels,
                      'documentation_tables_checked': ['docs/info.md', 'docs/hardware.md', 'docs/pps-candidate.md'],
                      'open_drain_bits_checked_by_production_tests': [2, 3],
                      'references': ['https://tinytapeout.com/specs/gpio/',
                                     'https://tinytapeout.com/specs/pinouts/#i2c-optional-interrupt-and-reset',
                                     'https://github.com/TinyTapeout/ttgf-verilog-template/blob/main/src/project.v']}, indent=2))


if __name__ == '__main__':
    main()
