"""Benchmark material refresh across sparse, dense and single-pass scenes."""
import subprocess
import sys

from toolchain import ROOT, run


def main():
    subprocess.run(
        [sys.executable, ROOT / "scripts/build_release.py", "--source", "tests/qvm_scene_bucket_benchmark.ml", "--output", "qvm_scene_bucket_benchmark.exe"],
        cwd=ROOT,
        check=True,
    )
    for mode in ("single", "dense", "sparse"):
        value = run([ROOT / "build/qvm_scene_bucket_benchmark.exe", mode], ROOT / "build", timeout=240).strip()
        if not value.startswith(f"QVM bucket benchmark mode={mode} "):
            raise RuntimeError(value)
        print(value)


if __name__ == "__main__":
    main()
