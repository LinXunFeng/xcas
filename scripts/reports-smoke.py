"""Run from the repository root after swift build."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

binary = Path(os.environ.get("XCAS_BIN", ".build/debug/xcas")).resolve()

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp).resolve()
    app = root / "demo app"
    app.mkdir()
    store = root / "store"
    env = dict(os.environ, XCAS_HOME=str(store), PATH=f"{root}:{os.environ['PATH']}")
    missing = dict(env, DEVELOPER_DIR=str(root / "missing"))

    def run(*args, code=0, variables=env, stderr=False):
        result = subprocess.run([binary, *args], env=variables, cwd=app, capture_output=True,
                                text=True, timeout=20)
        assert result.returncode == code, (args, result)
        if args[0] == "doctor" and code != 0:
            assert not result.stderr
        return result.stderr if stderr else result.stdout

    def report(command, *args, error=False, **kwargs):
        obj = json.loads(run(command, "--json", *args, **kwargs))
        assert obj["schemaVersion"] == 1 and obj["command"] == command
        if error:
            assert obj["error"] and "data" not in obj
        else:
            return obj["data"]

    zh = dict(env, XCAS_LANG="zh")
    en = dict(env, XCAS_LANG="en")
    assert "用法：" in run("-h", variables=zh)
    assert "Usage:" in run("-h", variables=en)
    assert run("--version", variables=zh) == run("--version", variables=en)
    assert "暂无构建记录" in run("stats", variables=zh)
    missing_file = run("rollback", code=1, variables=zh, stderr=True)
    assert "找不到文件" in missing_file and "Xcas.xcconfig" in missing_file, missing_file
    executable = str(app / "missing")
    assert "找不到文件或目录" in run("exec", "--", executable, code=1, variables=zh, stderr=True)
    invalid = ("stats", "--json", "--limit", "-1")
    error = run(*invalid, code=1, variables=zh)
    assert error == run(*invalid, code=1, variables=en)
    assert json.loads(error)["error"] == "Expected --limit N"

    policy = root / ".xcas.json"
    policy.write_text('{"ci":1}')
    assert "字段 ci 的类型不正确" in run("config", code=1, variables=zh, stderr=True)
    policy.write_text('{"enabled":false}')
    policy = root / ".xcas.yaml"
    policy.write_text("remote: [secret-canary")
    for language in (en, zh):
        for args in (("config",), ("config", "--json")):
            message = run(*args, variables=language, code=1, stderr=len(args) == 1)
            assert ".xcas.yaml" in message and "YAML" in message and "secret-canary" not in message
        assert ".xcas.yaml" in run("config", "--help", variables=language)
    policy.write_text("root: .\nci: true\ndiagnostics: true\nremote: http://192.168.1.100 # LAN\n")
    effective = report("config", variables=dict(missing, YAMS_DEFAULT_ENCODING="UTF8"))
    assert effective == report("config", variables=dict(missing, YAMS_DEFAULT_ENCODING="UTF16"))
    assert Path(effective["root"]).samefile(root) and Path(effective["configPath"]).samefile(policy)
    assert effective["enabled"] and effective["remote"] == {"url": "http://192.168.1.100:45931", "project": "default"}
    policy.write_text("root: .\nci: true\ndiagnostics: true\n")
    assert report("stats", variables=missing)["builds"] == 0
    report("stats", "--limit", "-1", error=True, code=1)
    report("doctor", variables=missing, error=True, code=1)
    assert not store.exists()
    assert run("config", "--json", variables=zh) == run("config", "--json", variables=en)
    doctor = report("doctor")
    # Compare an initialized store so /private/var aliases resolve identically.
    assert run("env", "--flutter", variables=zh) == run("env", "--flutter", variables=en)
    assert doctor["writable"] and doctor["project"]["ci"]
    cache = Path(doctor["cachePath"])
    (cache / "item").write_text("cached")
    assert report("status")["entries"][0]["bytes"] > 0
    assert json.loads(run("cache", "size", "--json"))["data"]["entries"][0]["path"] == str(cache)
    assert report("cache", "clean", "--build", "old-build")["entries"] == []
    assert report("cache", "prune")["entries"] == []
    assert not report("cache", "clean")["confirmed"] and cache.exists()
    assert report("cache", "clean", "--yes")["confirmed"] and not cache.exists()
    tool = root / "flutter"
    tool.write_text("""#!/bin/bash
if [[ -z "$FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING" ]]; then
  printf '%s\\n' "$@"
  exit 0
fi
[[ "$FLUTTER_XCODE_COMPILER_INDEX_STORE_ENABLE" == NO ]] || exit 88
[[ "$FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_DIAGNOSTIC_REMARKS" == YES ]] || exit 89
echo 'note: 2 hits / 4 cacheable tasks (50%)'
echo 'private-output' >&2
exit "${TEST_EXIT:-0}"
""")
    tool.chmod(0o755)
    failed = dict(env, TEST_EXIT="17")
    run("exec", "--", "flutter", "build", "ios", "private-argument", variables=failed, code=17)
    runs = report("benchmark", "--", "flutter", "build", "ios")["runs"]
    assert set(runs) == {"baseline", "cold", "warm"}
    partial = report("benchmark", "--", "flutter", "build", "ios", variables=failed, code=17)
    assert partial["runs"]["baseline"]["status"] == 17
    stats = report("stats", "--current-project", variables=missing)
    assert stats["builds"] == stats["failures"] == 1 and stats["hitRate"] == 0.5
    assert "缓存命中 2/4 (50.0%)" in run("stats", variables=zh)
    assert "cache 2/4 (50.0%)" in run("stats", variables=en)
    assert run("stats", "--json", variables=zh) == run("stats", "--json", variables=en)
    assert stats["records"][0]["date"].endswith("Z")
    assert stats["records"][0]["tool"] == "flutter"
    assert report("stats", "--limit", "0")["records"] == []
    assert report("stats", "--build", "Other")["builds"] == 0
    saved = next((store / "history").glob("*.json")).read_text()
    assert all(word not in saved for word in ("private-argument", "private-output", "demo app", str(root)))
    policy.write_text("enabled: false\nroot: other\n")
    assert run("exec", "--", "flutter", "build", "ios", variables=missing) == "build\nios\n"
    assert run("env", "--flutter", variables=missing) == ""
    policy.write_text("misspelled: true\n")
    report("config", error=True, code=1)
    assert run("exec", "--", "flutter", "build", "apk", variables=missing) == "build\napk\n"
    assert run("stats", "--json", variables=dict(missing, XCAS_PASSTHROUGH=str(tool))) == "stats\n--json\n"
    assert run("run", "-d", "ios", variables=dict(env, XCAS_PASSTHROUGH=str(tool))) == "run\n-d\nios\n"
print("Report and project checks passed")
