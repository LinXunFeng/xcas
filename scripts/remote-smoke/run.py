"""From the repo root: swift build && python3 scripts/remote-smoke/run.py"""

import os
import re
import subprocess
import tempfile
import time
from collections import Counter
from pathlib import Path


def build(root, sock, answer, env=None):
    work = root / "Hello"
    src = work / "Sources"
    (src / "Library/include").mkdir(parents=True)
    (src / "Hello").mkdir()
    (work / "Package.swift").write_text("""// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Hello", targets: [
    .target(name: "Library"), .executableTarget(name: "Hello", dependencies: ["Library"])
])
""")
    (src / "Library/include/Library.h").write_text("int answer(void);\n")
    (src / "Library/answer.c").write_text(f"int answer(void) {{ return {answer}; }}\n")
    (src / "Hello/main.swift").write_text("import Library\nprint(answer())\n")

    # Map both the checkout and DerivedData (including generated module maps).
    dd = root / "DerivedData"
    binary = Path(os.environ.get("XCAS_BIN", ".build/debug/xcas")).resolve()
    cmd = [
        binary, "exec", "--root", "..", "--diagnostics", "--", "xcodebuild",
        "-scheme", "Hello", "-destination", "platform=macOS", "-derivedDataPath", dd,
        "build",
    ]
    if sock:
        cmd.extend(["COMPILATION_CACHE_ENABLE_PLUGIN=YES",
                    f"COMPILATION_CACHE_REMOTE_SERVICE_PATH={sock}"])
    result = subprocess.run(
        cmd, cwd=work, env=dict(env or os.environ, XCAS_HOME=str(root / "store"), XCAS_LANG="en"),
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120,
    )
    summary = re.search(r"^xcas: .* cache (\d+)/(\d+)", result.stdout, re.MULTILINE)
    if result.returncode or not summary:
        print(result.stdout[-3500:])
        raise RuntimeError("Build failed or missing cache summary")
    output = subprocess.check_output([dd / "Build/Products/Debug/Hello"], text=True).strip()
    if output != str(answer):
        raise RuntimeError(f"Expected {answer}, got {output}")
    return tuple(map(int, summary.groups()))


def smoke(sock, events):
    for phase, answer in [("cold", 42), ("shared", 42), ("changed", 43)]:
        # Only the Swift proxy survives. Keep sources away from macOS /tmp path aliases.
        with tempfile.TemporaryDirectory(dir=".build") as tmp:
            hits, total = build(Path(tmp).resolve(), sock, answer)
        calls = Counter(events.read().splitlines())
        reads = calls["Get"] + calls["Load"]
        writes = calls["Put"] + calls["Save"]
        print(f"{phase}: Xcode {hits}/{total}, gRPC reads {calls['GetValue']} keys, "
              f"{reads} objects, writes {calls['PutValue']} keys, {writes} objects, "
              f"output {answer}", flush=True)
        if phase == "cold":
            if hits or not calls["PutValue"] or not writes:
                raise RuntimeError("Expected a cold build that populated the proxy")
        else:
            expected = total if phase == "shared" else total - 1
            if hits != expected or not calls["GetValue"] or not reads:
                raise RuntimeError(f"{phase}: expected {expected} hits backed by gRPC reads")


if __name__ == "__main__":
    os.environ.pop("XCAS_REMOTE_URL", None)
    package = Path(__file__).resolve().parent
    subprocess.run(["swift", "build", "--package-path", package], check=True)
    binary = package / ".build/debug/xcas-proxy"
    # A private, short socket path also works when the checkout path is long.
    with tempfile.TemporaryDirectory(dir="/tmp") as tmp:
        sock = Path(tmp) / "proxy.sock"
        log = Path(tmp) / "events"
        with log.open("w") as writer, log.open() as events, subprocess.Popen(
            [binary, sock], stdout=writer
        ) as proxy:
            try:
                deadline = time.monotonic() + 10
                while events.readline() != "ready\n":
                    if proxy.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError("Swift proxy failed to start")
                    time.sleep(0.05)
                smoke(sock, events)
            finally:
                proxy.terminate()
