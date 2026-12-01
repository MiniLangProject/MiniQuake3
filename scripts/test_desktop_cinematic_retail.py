"""Play the Retail tier video in the actual Windows renderer and follow nextmap."""
import argparse
import os
from pathlib import Path
import subprocess

from toolchain import ROOT


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-root", type=Path, required=True)
    parser.add_argument("--clip", default="tier1.RoQ", help="Retail RoQ name (default: tier1.RoQ)")
    parser.add_argument("--fullscreen", action="store_true", help="Test the exclusive-fullscreen OpenGL presentation path")
    args = parser.parse_args()
    archive = (args.data_root / "baseq3/pak0.pk3").resolve()
    binary = ROOT / "build/MiniQuake3.exe"
    env = os.environ.copy()
    env["MQ3_RENDERER"] = "hardware"
    result = subprocess.run(
        [binary, "--cinematic-smoke-fullscreen" if args.fullscreen else "--cinematic-smoke", archive, args.clip],
        cwd=ROOT, capture_output=True, text=True, timeout=60, env=env,
    )
    if result.returncode or "PASS: Retail cinematic rendered and returned to level selection" not in result.stdout:
        raise RuntimeError(f"Retail tier cinematic failed ({result.returncode}):\n{result.stdout[-1500:]}\n{result.stderr[-1500:]}")
    print(result.stdout.strip())


if __name__ == "__main__":
    main()
