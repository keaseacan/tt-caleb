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
    parser.add_argument('--bench',choices=['husb_production','husb_pps_production','husb_combined_production'],default='husb_production')
    args=parser.parse_args()
    root=Path(__file__).resolve().parents[1]
    build=root/'build'
    build.mkdir(exist_ok=True)
    image=build/f'gate-{args.bench}.vvp'
    timescale=build/'gate-timescale.v'
    timescale.write_text('`timescale 1ns/1ps\n')
    sources=[timescale,args.cells.resolve(),args.primitives.resolve(),args.netlist.resolve(),
        root/'test/husb238a_model.v',root/'test'/f'tb_{args.bench}.v']
    subprocess.run([args.iverilog,'-g2012','-DFUNCTIONAL','-s',f'tb_{args.bench}',
        '-o',str(image),*map(str,sources)],check=True,cwd=root)
    subprocess.run([args.vvp,'-i',str(image)],check=True,cwd=root)
    print('Gate-level production scenarios passed (functional cells; no SDF).')


if __name__=='__main__':
    main()
