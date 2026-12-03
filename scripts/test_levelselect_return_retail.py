#!/usr/bin/env python3
"""Exercise the postgame level-selection Back path in a packaged Retail game."""
from __future__ import annotations

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from test_desktop_video_retail import MAIN_MENU, find_window, fullscreen, press, user32, wait_for
from toolchain import ROOT


def link_asset(source: Path, target: Path) -> None:
    try:
        os.link(source, target)
    except OSError:
        shutil.copy2(source, target)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-root", type=Path, required=True)
    parser.add_argument("--mode", type=int, default=4)
    parser.add_argument("--fullscreen", action="store_true")
    args = parser.parse_args()
    build = ROOT / "build"
    source_base = args.data_root.resolve() / "baseq3"
    if not (source_base / "pak0.pk3").is_file():
        parser.error("Retail pak0.pk3 is missing")
    with tempfile.TemporaryDirectory(dir=build, prefix="levelselect-return-") as directory:
        package = Path(directory)
        base = package / "baseq3"
        qvms = package / "qvms"
        base.mkdir()
        qvms.mkdir()
        for asset in source_base.glob("pak*.pk3"):
            link_asset(asset, base / asset.name)
        link_asset(build / "MiniQuake3.exe", package / "MiniQuake3.exe")
        for dll in build.glob("*.dll"):
            link_asset(dll, package / dll.name)
        for qvm in (build / "qvms").glob("*.qvm"):
            link_asset(qvm, qvms / qvm.name)
        (base / "q3config.cfg").write_text(
            f'seta r_mode "{args.mode}"\nseta r_fullscreen "{int(args.fullscreen)}"\n', encoding="ascii"
        )
        (base / "autoexec.cfg").write_text(
            'bind F9 "disconnect; levelselect"\nbind F10 quit\nspmap q3dm0\n', encoding="ascii"
        )
        with (build / "levelselect-return-retail.log").open("w", encoding="utf-8") as log:
            process = subprocess.Popen([package / "MiniQuake3.exe"], cwd=package,
                                       stdout=log, stderr=subprocess.STDOUT)
            try:
                hwnd = wait_for(process, lambda: find_window(process.pid,
                    lambda title: title.endswith("Original QVM q3dm0")), "local match")
                match_hwnd = hwnd
                press(hwnd, 0x78)  # F9: the postgame menu's disconnect; levelselect command.
                hwnd = wait_for(process, lambda: find_window(process.pid,
                    lambda title: title == MAIN_MENU), "level selection")
                if args.fullscreen and (hwnd != match_hwnd or not fullscreen(hwnd)):
                    raise RuntimeError("return to the menu recreated or windowed the fullscreen match")
                press(hwnd, 0x1B)  # Back pops the only menu from the QVM stack.
                time.sleep(0.5)
                press(hwnd, 0x79)  # F10 may run its quit binding only if the UI catcher stayed off.
                time.sleep(0.5)
                if process.poll() is not None:
                    raise RuntimeError("Back left the disconnected UI inactive; F10 escaped to the quit binding")
                user32.PostMessageW(hwnd, 0x0010, 0, 0)
                if process.wait(timeout=15) != 0:
                    raise RuntimeError("game did not close cleanly")
            finally:
                if process.poll() is None:
                    process.terminate()
                    process.wait(timeout=10)
    print("PASS: Retail level selection Back restores the main menu and captures input")


if __name__ == "__main__":
    main()
