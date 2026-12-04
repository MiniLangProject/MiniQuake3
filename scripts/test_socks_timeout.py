"""Exercise the native SOCKS5 handshake against a local responsive/stalled peer."""
from __future__ import annotations

import ctypes
from pathlib import Path
import shutil
import socket
import subprocess
import tempfile
import threading
import time

from toolchain import ROOT, msvc_env


def build_native(directory: Path) -> Path:
    dll = directory / "miniquake3_udp.dll"
    env = msvc_env("x64")
    compiler = shutil.which("cl", path=env.get("PATH"))
    if compiler is None:
        raise RuntimeError("MSVC cl.exe not found")
    result = subprocess.run(
        [compiler, "/nologo", "/LD", "/O2", "/W4", "/WX", "/MT",
         str(ROOT / "native/udp_win64.c"), f"/Fo:{directory / 'udp.obj'}",
         "/link", "ws2_32.lib", f"/out:{dll}"],
        cwd=directory, env=env, capture_output=True, text=True,
        timeout=120,
    )
    if result.returncode:
        raise RuntimeError(result.stdout + result.stderr)
    return dll


def exercise(dll: ctypes.WinDLL, respond: bool) -> tuple[float, int, int]:
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.settimeout(10)
    listener.bind(("127.0.0.1", 0))
    listener.listen(1)
    accepted = threading.Event()
    failures: list[BaseException] = []

    def peer() -> None:
        try:
            connection, _ = listener.accept()
            with connection:
                connection.settimeout(10)
                accepted.set()
                if respond:
                    assert connection.recv(3) == b"\x05\x01\x00"
                    connection.sendall(b"\x05\x00")
                    assert connection.recv(10) == b"\x05\x03\x00\x01\x00\x00\x00\x00\x6d\x30"
                    connection.sendall(b"\x05\x00\x00\x01\x7f\x00\x00\x01\x6d\x30")
                else:
                    time.sleep(6)
        except BaseException as exc:
            failures.append(exc)
        finally:
            listener.close()

    thread = threading.Thread(target=peer, daemon=True)
    thread.start()
    relay = (ctypes.c_uint32 * 2)()
    started = time.monotonic()
    handle = dll.mq3_udp_socks5_open("127.0.0.1", listener.getsockname()[1],
                                       "", "", 27952, relay)
    elapsed = time.monotonic() - started
    error = dll.mq3_udp_last_error()
    if handle != ctypes.c_size_t(-1).value:
        assert dll.mq3_udp_close(handle) == 0
    thread.join(timeout=8)
    assert accepted.is_set() and not thread.is_alive() and not failures, failures
    return elapsed, handle, error


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="mq3-socks-timeout-") as temporary:
        dll = ctypes.WinDLL(str(build_native(Path(temporary))))
        dll.mq3_udp_startup.restype = ctypes.c_int
        dll.mq3_udp_cleanup.restype = ctypes.c_int
        dll.mq3_udp_last_error.restype = ctypes.c_int
        dll.mq3_udp_socks5_open.argtypes = [ctypes.c_wchar_p, ctypes.c_uint32,
                                             ctypes.c_wchar_p, ctypes.c_wchar_p,
                                             ctypes.c_uint32, ctypes.POINTER(ctypes.c_uint32)]
        dll.mq3_udp_socks5_open.restype = ctypes.c_size_t
        dll.mq3_udp_close.argtypes = [ctypes.c_size_t]
        dll.mq3_udp_close.restype = ctypes.c_int
        assert dll.mq3_udp_startup() == 0
        try:
            elapsed, handle, error = exercise(dll, True)
            assert handle != ctypes.c_size_t(-1).value and elapsed < 5, (elapsed, error)
            elapsed, handle, error = exercise(dll, False)
            assert handle == ctypes.c_size_t(-1).value and error == 10060 and 4 <= elapsed < 6, (elapsed, error)
            print(f"PASS: SOCKS5 replies promptly; stalled handshake timed out in {elapsed:.2f}s")
        finally:
            assert dll.mq3_udp_cleanup() == 0
            kernel = ctypes.WinDLL("kernel32.dll")
            kernel.FreeLibrary.argtypes = [ctypes.c_void_p]
            kernel.FreeLibrary.restype = ctypes.c_int
            assert kernel.FreeLibrary(dll._handle)


if __name__ == "__main__":
    main()
