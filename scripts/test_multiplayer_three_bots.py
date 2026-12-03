#!/usr/bin/env python3
"""Verify three retail multiplayer bots, player models and scoreboard on two maps."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from toolchain import ROOT


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-root", type=Path, required=True)
    parser.add_argument("--reuse-build", action="store_true")
    args = parser.parse_args()
    baseq3 = (args.data_root.resolve() / "baseq3")
    if not (baseq3 / "pak0.pk3").is_file():
        parser.error(f"missing retail game data in {baseq3}")
    binary = ROOT / "build/multiplayer_three_bots_probe.exe"
    if not args.reuse_build:
        subprocess.run(
            [sys.executable, ROOT / "scripts/build_release.py", "--source",
             "tests/multiplayer_three_bots_probe.ml", "--output", binary.name],
            cwd=ROOT, check=True,
        )
    for map_name in ("q3dm1", "q3dm7"):
        with tempfile.TemporaryDirectory(prefix="mq3-multiplayer-bots-") as config:
            result = subprocess.run(
                [binary, baseq3, ROOT / "build/qvms", config, map_name],
                cwd=ROOT / "build", capture_output=True, text=True, timeout=90,
            )
        print(result.stdout, end="")
        expected = f"PASS: three multiplayer bots, player models and four-player scoreboard on {map_name}"
        if result.returncode or expected not in result.stdout:
            print(result.stderr, end="", file=sys.stderr)
            raise RuntimeError(f"multiplayer bots failed on {map_name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
