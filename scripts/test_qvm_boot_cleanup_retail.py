#!/usr/bin/env python3
"""Check real QVM teardown and retained Win32 window after failed loading."""

import argparse
from pathlib import Path
import subprocess
import sys
import tempfile

from toolchain import ROOT


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-root", required=True, type=Path)
    parser.add_argument("--reuse-build", action="store_true")
    args = parser.parse_args()
    data = args.data_root.resolve()
    if (data / "baseq3").is_dir():
        data /= "baseq3"
    archive = data / "pak0.pk3"
    if not archive.is_file():
        parser.error(f"missing retail data: {archive}")
    binary = ROOT / "build/qvm_boot_cleanup_retail_probe.exe"
    if not args.reuse_build:
        subprocess.run(
            [sys.executable, ROOT / "scripts/build_release.py", "--source",
             "tests/qvm_boot_cleanup_retail_probe.ml", "--output", binary.name],
            cwd=ROOT, check=True,
        )
    with tempfile.TemporaryDirectory(prefix="mq3-cleanup-probe-") as temp_dir:
        result = subprocess.run(
            [binary, archive, ROOT / "build/qvms", Path(temp_dir) / "baseq3"],
            cwd=ROOT / "build", capture_output=True, text=True, timeout=90,
        )
    print(result.stdout, end="")
    if result.returncode or "PASS: bootstrap and loading errors" not in result.stdout:
        print(result.stderr, end="", file=sys.stderr)
        raise RuntimeError(f"QVM cleanup probe failed ({result.returncode})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
