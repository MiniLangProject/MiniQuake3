"""Compile and render a packed-MD3 GPU interpolation proof against the CPU path."""
import shutil
import subprocess
import sys

from toolchain import ROOT, msvc_env


def main() -> None:
    if sys.platform != "win32":
        print("SKIP: packed MD3 GPU proof requires Windows WGL")
        return
    out = ROOT / "build/reference/gpu_md3"
    out.mkdir(parents=True, exist_ok=True)
    env = {key.upper(): value for key, value in msvc_env("x64").items()}
    compiler = shutil.which("cl.exe", path=env["PATH"])
    exe = out / "gpu_md3.exe"
    subprocess.run([compiler, "/nologo", "/O2", "/fp:strict", "/W4", "/WX",
                    str(ROOT / "tests/playable_gpu_md3_native.c"),
                    "/Fe:" + str(exe), "/Fo:" + str(out / "gpu_md3.obj"),
                    "/link", "user32.lib", "gdi32.lib", "winmm.lib"],
                   cwd=out, env=env, check=True)
    subprocess.run([str(exe)], cwd=out, env=env, check=True, timeout=30)


if __name__ == "__main__":
    main()
