#!/usr/bin/env python3
"""Observe a Retail fullscreen map load without touching the user's config."""
from __future__ import annotations

import argparse
import ctypes
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from test_desktop_video_retail import find_window, fullscreen, user32
from toolchain import ROOT


def link_asset(source: Path, target: Path) -> None:
    try:
        os.link(source, target)
    except OSError:
        shutil.copy2(source, target)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-root", type=Path, required=True)
    parser.add_argument("--mode", type=int, default=4,
                        help="Retail r_mode to exercise during fullscreen handoff")
    args = parser.parse_args()
    build = ROOT / "build"
    pak = args.data_root.resolve() / "baseq3/pak0.pk3"
    if not pak.is_file():
        parser.error("Retail pak0.pk3 is missing")
    with tempfile.TemporaryDirectory(dir=build, prefix="fullscreen-handoff-") as directory:
        package = Path(directory)
        base = package / "baseq3"
        qvms = package / "qvms"
        base.mkdir()
        qvms.mkdir()
        link_asset(pak, base / "pak0.pk3")
        link_asset(build / "MiniQuake3.exe", package / "MiniQuake3.exe")
        for dll in build.glob("*.dll"):
            link_asset(dll, package / dll.name)
        for qvm in (build / "qvms").glob("*.qvm"):
            link_asset(qvm, qvms / qvm.name)
        (base / "q3config.cfg").write_text(f'seta r_mode "{args.mode}"\nseta r_fullscreen "1"\n', encoding="ascii")
        (base / "autoexec.cfg").write_text("spmap q3dm0\n", encoding="ascii")
        with (build / "fullscreen-handoff-retail.log").open("w", encoding="utf-8") as log:
            process = subprocess.Popen([package / "MiniQuake3.exe"], cwd=package,
                                       stdout=log, stderr=subprocess.STDOUT)
            first_hwnd = 0
            saw_loading = saw_match = False
            try:
                deadline = time.monotonic() + 45
                while process.poll() is None and time.monotonic() < deadline:
                    hwnd = find_window(process.pid, lambda title: title.startswith("MiniQuake3 |"))
                    if hwnd:
                        if first_hwnd == 0:
                            first_hwnd = hwnd
                        if hwnd != first_hwnd or not fullscreen(hwnd):
                            raise RuntimeError("fullscreen handoff recreated or windowed the active HWND")
                        title = ctypes.create_unicode_buffer(256)
                        user32.GetWindowTextW(hwnd, title, len(title))
                        saw_loading |= "Loading q3dm0" in title.value
                        saw_match |= "Original QVM q3dm0" in title.value
                        if saw_loading and saw_match:
                            break
                    time.sleep(0.01)
                if not saw_loading or not saw_match:
                    raise RuntimeError(f"missing loading/match window: loading={saw_loading}, match={saw_match}, exit={process.poll()}")
            finally:
                if process.poll() is None:
                    process.terminate()
                process.wait(timeout=10)
    print(f"PASS: one fullscreen HWND from Retail loading screen into q3dm0 (r_mode {args.mode})")


if __name__ == "__main__":
    main()
