"""Run from the repo root after building the CLI and optional helpers."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from smoke_server import reader, server, writer

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts/remote-smoke"))
from run import build

binary = Path(os.environ.get("XCAS_BIN", ".build/debug/xcas")).resolve()


def check(url, phase, value, misses, push=False, project_config=False, disable_push=False):
    env = dict(os.environ, XCAS_PROJECT="test", XCAS_REMOTE_URL=url,
               XCAS_TOKEN=writer if push else reader, XCAS_PUSH="1" if push else "0")
    with tempfile.TemporaryDirectory(dir=".build") as tmp:
        if project_config:
            for key in ("XCAS_REMOTE_URL", "XCAS_PROJECT", "XCAS_TOKEN", "XCAS_PUSH"):
                env.pop(key, None)
            (Path(tmp) / ".xcas.yaml").write_text(f"remote: {url}\n")
            tmp = Path(tmp) / "apps/client"
            (tmp / ".git").mkdir(parents=True)
            if not push:
                (tmp / ".xcas.yaml").write_text("remote:\n  push: false\n")
        if disable_push:
            env["XCAS_PUSH"] = "false"
        hits, total = build(Path(tmp).resolve(), None, value, env)
    print(f"{phase}: {hits}/{total}, output {value}", flush=True)
    if total < 2 or hits != (total - misses if misses is not None else 0):
        raise RuntimeError(f"Unexpected hits in {phase}")


def check_cli(root):
    flutter = root / "flutter"
    flutter.write_text("""#!/bin/sh
if [ "$1" = run ] && [ "$3" = android ]; then test -n "$XCAS_TOKEN"; exit $?; fi
test -z "$XCAS_TOKEN$XCAS_READ_TOKEN$XCAS_WRITE_TOKEN$XCAS_REMOTE_URL" || exit 2
if [ "$XCAS_DISABLED_TEST" = yes ]; then exit 0; fi
if [ "$1" = run ] || [ "$XCAS_BENCH_TEST" = yes ]; then exit 0; fi
if [ "$1" = pub ]; then touch preflight-ok; exit 0; fi
test "$FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_PLUGIN" = YES || exit 3
socket=$FLUTTER_XCODE_COMPILATION_CACHE_REMOTE_SERVICE_PATH
test -S "$socket" || exit 4
echo "$socket"
exit 17
""")
    flutter.chmod(0o700)
    env = dict(os.environ, XCAS_REMOTE_URL="http://127.0.0.1:1", XCAS_TOKEN=reader,
               XCAS_PROJECT="test", XCAS_HOME=str(root / "local"))
    policy = root / ".xcas.yaml"
    policy.write_text("enabled: false\n")
    native = root / "xcodebuild"
    native.symlink_to(flutter)
    for args in ([native, "build"], [flutter, "build", "ios"]):
        subprocess.run([binary, "exec", "--", *args], cwd=root, check=True, timeout=10,
                       env=dict(env, XCAS_DISABLED_TEST="yes", XCAS_READ_TOKEN=reader, XCAS_WRITE_TOKEN=writer))
    policy.unlink()
    preview = subprocess.check_output(
        [binary, "exec", "--dry-run", "--", flutter, "run", "-d", "ios"],
        env=env, cwd=root, text=True, timeout=30)
    if "COMPILATION_CACHE_REMOTE_SERVICE_PATH" in preview or "ENABLE_PLUGIN" in preview:
        raise RuntimeError("Interactive Flutter preview unexpectedly injected a proxy")
    for target in ("ios", "android"):
        subprocess.run([binary, "exec", "--", flutter, "run", "-d", target],
                       env=env, cwd=root, check=True, timeout=30)
    subprocess.run([binary, "benchmark", "--", flutter, "build", "ios"],
                   env={**env, "XCAS_BENCH_TEST": "yes"}, cwd=root, check=True,
                   capture_output=True, timeout=30)
    # Trigger the locked offline Pub check and verify it cannot read cache credentials.
    tool = root / ".dart_tool"
    tool.mkdir()
    (tool / "package_config.json").write_text(json.dumps({
        "generator": "pub", "configVersion": 2, "packages": [{"name": "app", "rootUri": "../"}]}))
    (tool / "package_graph.json").write_text('{"roots":["app"]}')
    (root / "pubspec.lock").write_text("locked")
    os.utime(root / "pubspec.lock", (100000, 100000))
    (root / "pubspec.yaml").write_text("name: app")
    command = [binary, "exec", "--", flutter, "build", "ios"]
    result = subprocess.run(command, env=env, cwd=root, capture_output=True, text=True, timeout=30)
    if result.returncode != 17 or reader in result.stdout + result.stderr:
        raise RuntimeError("Credential filtering or exit code propagation failed")
    if not (root / "preflight-ok").exists():
        raise RuntimeError("Missing or unsafe Pub preflight")
    if Path(result.stdout.strip()).parent.exists():
        raise RuntimeError("Proxy scratch directory survived the build")
    for name, value in (("XCAS_REMOTE_URL", "http://example.invalid"), ("XCAS_PROJECT", "../bad"),
                        ("XCAS_TOKEN", "too-short")):
        result = subprocess.run(command, env={**env, name: value}, cwd=root,
                                capture_output=True, text=True, timeout=30)
        if result.returncode != 1 or reader in result.stdout + result.stderr:
            raise RuntimeError(f"Expected a safe configuration error for {name}")
    print("CLI credential filtering, cleanup, exit status and invalid settings passed", flush=True)


def smoke(tmp):
    check_cli(Path(tmp))
    with server(tmp, binary) as url:
        check(url, "cold", 42, None, push=True)
    store = Path(tmp) / "xcas-test"
    before = set(store.iterdir())
    if not all(list(store.glob(prefix + "-*")) for prefix in ("cas", "kv")):
        raise RuntimeError("No persistent Xcode objects or keys")
    with server(tmp, binary) as url:
        check(url, "restart", 42, 0)
        check(url, "changed", 43, 1)
        if before != set(store.iterdir()):
            raise RuntimeError("Read-only build changed the server cache")
    check(url, "disconnected", 42, None)
    for item in store.glob("cas-*"):
        item.write_bytes(b"corrupt")
    with server(tmp, binary) as url:
        check(url, "corrupt objects", 42, None, push=True)
        check(url, "repaired", 42, 0)
    with server(tmp, binary, anonymous=True) as url:
        check(url, "override", 42, None, push=True, project_config=True, disable_push=True)
        if any((Path(tmp) / "xcas-default").glob("cas-*")):
            raise RuntimeError("XCAS_PUSH=false allowed uploads")
        check(url, "project-write", 42, None, push=True, project_config=True)
        check(url, "project-read", 42, 0, project_config=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        smoke(tmp)
