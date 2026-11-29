#!/usr/bin/env python3
"""Exercise original Phobos postgame navigation and in-game server chat."""
from __future__ import annotations

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from toolchain import ROOT


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, default=ROOT / "build/PAK0.PK3")
    parser.add_argument("--qvms", type=Path, default=ROOT / "build/reference/qvms")
    parser.add_argument("--reuse-build", action="store_true")
    args = parser.parse_args()
    binary = ROOT / "build/retail_postgame_flow_probe.exe"
    if not args.reuse_build:
        subprocess.run(
            [sys.executable, ROOT / "scripts/build_release.py", "--source",
             "tests/retail_postgame_flow_probe.ml", "--output", binary.name],
            cwd=ROOT, check=True,
        )
    with tempfile.TemporaryDirectory(prefix="mq3-postgame-") as storage:
        result = subprocess.run(
            [binary, args.archive.resolve(), args.qvms.resolve(), Path(storage) / "baseq3"],
            cwd=ROOT, capture_output=True, text=True, errors="replace", timeout=90,
        )
    print(result.stdout, end="")
    if result.returncode or "PASS: Retail Phobos postgame" not in result.stdout:
        print(result.stderr, end="", file=sys.stderr)
        raise RuntimeError("Retail Phobos postgame flow failed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
