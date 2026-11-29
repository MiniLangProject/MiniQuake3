"""Productive client-frame commands: unchanged-C ABI, input/routing and real QVM gates."""
from __future__ import annotations
import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

from build import build_file_lock, build_native, native_build_lock, minilang_inputs, valid_minilang_cache
from inventory import sha
from toolchain import ROOT, msvc_env, run
from transition_oracle import extract


def write_app_input_module(out: Path) -> Path:
    """Compile exact app functions headlessly; no copied engine or alternate logic."""
    app = ROOT / "src/mq3/client/qvm_preview_app.ml"
    text = app.read_text(encoding="utf-8")
    imports = [line for line in text.splitlines() if line.startswith("import ") and
               line.rsplit(" as ", 1)[-1] in {"match", "frameInput", "cgameVm", "uiSession", "consoleInput", "window", "cgameClock"}]
    if len(imports) != 7:
        raise RuntimeError("productive app input dependencies changed")
    bridge_start = text.index("struct ClientInputBridge\n")
    bridge = text[bridge_start:text.index("end struct", bridge_start) + len("end struct")]
    functions = text[text.index("function queueExpandedInput("):text.index("function consoleColor(")]
    draw = text[text.index("function drawFrame("):text.index("function uploadLightmaps(")]
    failure = next(line for line in text.splitlines() if line.startswith("function fail("))
    module = out / "modules/mq3/tests/client_frame_routing.ml"
    module.parent.mkdir(parents=True, exist_ok=True)
    module.write_text("// Exact productive app input functions for headless regression.\n"
                      "package mq3.tests.client_frame_routing\n" + "\n".join(imports) + "\n" +
                      bridge + "\n" + functions + failure + "\n" + draw,
                      encoding="utf-8", newline="\n")
    loop = text.split("while not window.shouldClose() and not quitRequested and (maxFrames<0 or frames<maxFrames)", 1)[1]
    server_loop = re.search(r"while not paused and nextSimulationTime\+50<=serverTime and steps<4\b(.*?)\bend while\b", loop, re.S)
    if server_loop is None or "steps=steps+1" not in server_loop.group(1):
        raise RuntimeError("productive 20Hz server loop not found")
    server = server_loop.group(1)
    if "frameInput.finish(" in server or "submitUsercmd" in server:
        raise RuntimeError("local command generation regressed into the 20Hz server loop")
    if loop.index("frameInput.finish(") > loop.index("drawnFrame=drawFrame("):
        raise RuntimeError("CL_SendCmd must precede CL_SetCGameTime/drawFrame")
    if loop.index("drawnFrame=drawFrame(") > loop.index("localServerWorker.submit("):
        raise RuntimeError("local worker must start after Cgame has prepared its render packet")
    if ("cmdTime=serverTime" not in loop or
            "if source!=void then cmdTime=frameInput.commandTime(" not in loop):
        raise RuntimeError("local host-time or remote Cgame-time command policy changed")
    if 'state.context.soundCommands=[]' in draw:
        raise RuntimeError("Cgame draw discards early UI input sounds")
    if ("uiTime=simulationStart+frameTiming.elapsed(realStart,startedAt)" not in loop or
            "refreshUiFrame(ui,uiTime)" not in loop or "uiSession.frame(ui," in loop):
        raise RuntimeError("productive UI input is duplicated by polling")
    return module


def compile_test(source: str, name: str, out: Path, compiler: Path, library_root: Path) -> Path:
    executable = out / (name + ".exe")
    stamp = executable.with_suffix(".inputs.json")
    inputs = minilang_inputs(ROOT / source, compiler)
    inputs["toolchain_mode"] = os.environ.get("MQ3_BUILD_TOOLCHAIN", "frozen")
    inputs["flags"] = ["-I", str(out / "modules"), "-I", str(ROOT / "src"),
                       "-I", str(library_root), "--heap-reserve", "1g",
                       "--heap-commit", "32m", "--gc-limit", "256m"]
    inputs["generated_app_input"] = sha(out / "modules/mq3/tests/client_frame_routing.ml")
    with build_file_lock(executable.with_suffix(".build.lock")):
        if not valid_minilang_cache(executable, stamp, inputs):
            run([compiler, ROOT / source, executable,
                 "-I", out / "modules", "-I", ROOT / "src", "-I", library_root,
                 "--heap-reserve", "1g", "--heap-commit", "32m", "--gc-limit", "256m"],
                ROOT / "build", log=out / (name + "-build.log"), timeout=900)
            current = minilang_inputs(ROOT / source, compiler)
            current["toolchain_mode"] = inputs["toolchain_mode"]
            current["flags"] = inputs["flags"]
            current["generated_app_input"] = sha(out / "modules/mq3/tests/client_frame_routing.ml")
            if current != inputs:
                raise RuntimeError("Input gate sources changed during compilation; rerun against a frozen source")
            stamp.write_text(json.dumps({"inputs": inputs, "binary": sha(executable)}, indent=2) + "\n", encoding="utf-8")
    return executable


def retail_archive(data_root: Path) -> Path:
    for candidate in (data_root / "baseq3/pak0.pk3", data_root / "pak0.pk3", data_root / "Quake3/baseq3/pak0.pk3"):
        if candidate.is_file():
            return candidate.resolve()
    raise RuntimeError("Retail pak0.pk3 missing under: " + str(data_root))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--data-root", type=Path)
    args = parser.parse_args()
    out = ROOT / "build/reference/client_frame_input"
    out.mkdir(parents=True, exist_ok=True)
    generated = write_app_input_module(out)
    mode = os.environ.get("MQ3_BUILD_TOOLCHAIN", "frozen")
    if mode == "release":
        from build_release import prepare_compiler
        compiler, library_root = prepare_compiler()
    elif mode == "frozen":
        compiler = ROOT / "artifacts/toolchain/build/mlc_win64.exe"
        library_root = ROOT / "artifacts/toolchain"
    else:
        raise RuntimeError("Unknown MQ3_BUILD_TOOLCHAIN: " + mode)
    with native_build_lock(ROOT / "build"):
        build_native(ROOT / "build", msvc_env("x64"))
    core_exe = compile_test("tests/client_frame_input_contracts.ml", "contracts", out, compiler, library_root)
    core = run([core_exe], ROOT / "build", log=out / "contracts.log").strip()
    if core != "PASS: 95 client-frame input contracts":
        raise RuntimeError(core)
    route_exe = compile_test("tests/client_frame_input_routing_contracts.ml", "routing", out, compiler, library_root)
    routing = run([route_exe], ROOT / "build", log=out / "routing.log").strip()
    if routing != "PASS: 29 exact productive app routing contracts":
        raise RuntimeError(routing)
    original = ROOT / "Quake-III-Arena-original-source/code/client/cl_input.c"
    (out / "cl_input_complete_under_test.inc").write_text(extract(original,
        ["IN_KeyDown", "IN_KeyUp", "CL_KeyState", "CL_MouseEvent", "CL_JoystickEvent", "CL_CmdButtons", "CL_FinishMove"]),
        encoding="utf-8", newline="\n")
    oracle = out / "oracle.exe"
    run(["cl", "/nologo", "/Od", "/MT", f"/I{out}", ROOT / "tests/reference/cl_input_complete_oracle.c",
         f"/Fe:{oracle}", "/link", "/Brepro"], out, msvc_env("x86"), out / "oracle-build.log")
    native = run([oracle], out, log=out / "oracle.log")
    oracle_exe = compile_test("tests/client_frame_input_oracle.ml", "oracle_mini", out, compiler, library_root)
    mini = run([oracle_exe], ROOT / "build", log=out / "oracle-mini.log")
    if native != mini or "finish|5|123456|16384|57344|0\n" not in mini or "oddHalf|2\n" not in mini:
        raise RuntimeError("original unmasked usercmd_t.intAngles/key-up mismatch\nC:\n" + native + "MiniLang:\n" + mini)
    retail = None
    if args.data_root:
        qvms = ROOT / "build/reference/qvms"
        if not all((qvms / name).is_file() for name in ("qagame.qvm", "cgame.qvm", "ui.qvm")):
            subprocess.run([sys.executable, ROOT / "scripts/build_qvms.py"], cwd=ROOT, check=True)
        retail_exe = compile_test("tests/client_frame_input_retail_probe.ml", "retail", out, compiler, library_root)
        retail = run([retail_exe, retail_archive(args.data_root.resolve()), qvms], ROOT / "build",
                     log=out / "retail.log", timeout=300).strip()
        if not retail.startswith("PASS: ") or "Retail client-frame contracts" not in retail:
            raise RuntimeError(retail)
    sources = [ROOT / "src/mq3/client/qvm_frame_input.ml", ROOT / "src/mq3/client/input_command.ml",
               ROOT / "src/mq3/client/qvm_preview_app.ml", ROOT / "src/mq3/engine/local_qvm_match.ml",
               original, ROOT / "tests/reference/cl_input_complete_oracle.c", generated,
               *(ROOT / ("tests/client_frame_input_" + suffix + ".ml") for suffix in
                 ("contracts", "routing_contracts", "oracle", "retail_probe"))]
    report = {"passed": True, "contracts": 95, "routing_contracts": 29,
              "original_c_records": len(native.splitlines()), "retail": retail,
              "scope": "One command/ClientThink per client frame;20Hz authoritative snapshots; current host time for local commands and previous CG time for remote commands; irregular 8/24ms local camera cadence; real4ms Cgame view angles; subtick input; teleport deltas; local/bot ring separation; ordered UI/console/cgame routing; early UI sounds; delegated zoom forced release;12 live Controls cvars;unsigned16 values in32-bit VM usercmd angles.",
              "remaining": "Full native pause lifecycle, non-default joystick devices and complete online protocol/gameplay acceptance remain separate integration gates.",
              "sources": {str(path.relative_to(ROOT)).replace("\\", "/"): sha(path) for path in sources}}
    (out / "result.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(core)
    print(routing)
    print("PASS: " + str(len(native.splitlines())) + " exact unchanged-C int-angle/key timing records")
    if retail:
        print(retail)


if __name__ == "__main__":
    main()
