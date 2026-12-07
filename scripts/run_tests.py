"""Compile and simulate the HUSB238A pin-level and production benches."""
from __future__ import annotations

import argparse
from pathlib import Path
import subprocess


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--iverilog", default="iverilog")
    parser.add_argument("--vvp", default="vvp")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    build = root / "build"
    build.mkdir(exist_ok=True)
    sources = sorted((root / "src").glob("*.v"))
    for bench in ("husb", "husb_production", "husb_pps", "husb_pps_production", "husb_avs24", "husb_combined_production"):
        image = build / f"{bench}.vvp"
        tests = [root / "test" / f"tb_{bench}.v"]
        tests.append(root / "test" / "husb238a_model.v")
        subprocess.run(
            [args.iverilog, "-g2012", "-s", f"tb_{bench}", "-o", str(image),
             *map(str, sources), *map(str, tests)], check=True, cwd=root,
        )
        subprocess.run([args.vvp, str(image)], check=True, cwd=root)
    print("All HUSB238A RTL scenarios passed.")


if __name__ == "__main__":
    main()
