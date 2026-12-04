"""Check QVM score writes across separate processes in an isolated user root."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

from toolchain import ROOT


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-build", action="store_true", help="use an already built contract executable")
    args = parser.parse_args()
    exe = ROOT / "build/local_qvm_file_persistence_contracts.exe"
    if not args.skip_build:
        subprocess.run([sys.executable, ROOT / "scripts/build_release.py", "--source",
                        "tests/local_qvm_file_persistence_contracts.ml", "--output", exe],
                       cwd=ROOT, check=True, timeout=1200)
    if not exe.is_file():
        parser.error(f"missing contract executable: {exe}")
    env = os.environ.copy()
    env["PATH"] = str(ROOT / "build") + os.pathsep + env.get("PATH", "")
    with tempfile.TemporaryDirectory(prefix="mq3-qvm-files-") as temporary:
        root = Path(temporary)
        for phase, expected in (
            ("interrupt", "PASS: staged score remains private"),
            ("reopen", "PASS: unclosed write preserved score across processes"),
            ("complete", "PASS: QVM file persistence contracts"),
        ):
            result = subprocess.run([exe, root, phase], cwd=ROOT, env=env,
                                    capture_output=True, text=True, timeout=60)
            if result.returncode or expected not in result.stdout:
                raise RuntimeError(f"{phase}: exit={result.returncode}\n"
                                   f"{result.stdout[-1500:]}\n{result.stderr[-1000:]}")
    print("PASS: QVM score files survive an interrupted writer and persist after close")


if __name__ == "__main__":
    main()
