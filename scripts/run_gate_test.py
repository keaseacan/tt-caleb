"""Run the public-pin production bench against a GF180 mapped/routed netlist."""
from __future__ import annotations
import argparse
from pathlib import Path
import subprocess


def main() -> None:
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--netlist',type=Path,required=True)
    parser.add_argument('--cells',type=Path,required=True)
    parser.add_argument('--primitives',type=Path,required=True)
    parser.add_argument('--iverilog',default='iverilog')
    parser.add_argument('--vvp',default='vvp')
    args=parser.parse_args()
    root=Path(__file__).resolve().parents[1]
    build=root/'build'
    build.mkdir(exist_ok=True)
    image=build/'gate-production.vvp'
    timescale=build/'gate-timescale.v'
    timescale.write_text('`timescale 1ns/1ps\n')
    sources=[timescale,args.cells.resolve(),args.primitives.resolve(),args.netlist.resolve(),
        root/'test/husb238a_model.v',root/'test/tb_husb_production.v']
    subprocess.run([args.iverilog,'-g2012','-DFUNCTIONAL','-s','tb_husb_production',
        '-o',str(image),*map(str,sources)],check=True,cwd=root)
    subprocess.run([args.vvp,'-i',str(image)],check=True,cwd=root)
    print('Gate-level production scenarios passed (functional cells; no SDF).')


if __name__=='__main__':
    main()
