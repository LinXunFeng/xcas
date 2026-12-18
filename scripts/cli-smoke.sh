#!/bin/bash
set -euo pipefail
export XCAS_LANG=en
bin="${XCAS_BIN:-$PWD/.build/debug/xcas}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export XCAS_HOME="$tmp/cache ' dir"
export PATH="$tmp:$PATH"
cat > flutter <<'EOF'
#!/bin/bash
set -eu
test "$FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING" = YES
if [[ $1 == run ]]; then
  read -r text
  echo "$text"
  exit 0
fi
test "$FLUTTER_XCODE_COMPILER_INDEX_STORE_ENABLE" = NO
test "$2" = ios
test "$3" = 'a b;$HOME'
echo "stdout"
echo "stderr" >&2
echo "note: 2 hits / 4 cacheable tasks (50%)" >&2
exit 17
EOF
chmod +x flutter
"$bin" doctor
"$bin" exec --ci -- flutter build ios 'a b;$HOME' >out 2>err && exit 1 || test "$?" = 17
test "$(cat out)" = stdout
grep -q '^stderr$' err
grep -q 'exit 17 .*cache 2/4' err
"$bin" stats | grep -q 'exit 17'
test "$(echo input | "$bin" exec -- flutter run)" = input
"$bin" exec --dry-run -- fvm spawn 3.44.9 build ipa | grep -q FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING
"$bin" init
cp Xcas.xcconfig original
if "$bin" init 2>/dev/null; then exit 1; fi
echo 'edited' >>Xcas.xcconfig
if "$bin" rollback 2>/dev/null; then exit 1; fi
mv original Xcas.xcconfig
"$bin" rollback
test ! -e Xcas.xcconfig
mkdir alternate
cat >alternate/xcodebuild <<'EOF'
#!/bin/bash
if [[ $1 == -version ]]; then
  printf 'Xcode 26.1\nBuild version 17A123\n'
  exit 0
fi
[[ "$*" == *"/17A123/CAS"* && "$*" != *"PREFIX_MAPPING"* ]]
EOF
chmod +x alternate/xcodebuild
"$bin" exec -- "$PWD/alternate/xcodebuild" build
eval "$("$bin" env --flutter --ci)"
test "$FLUTTER_XCODE_COMPILER_INDEX_STORE_ENABLE" = NO
test -d "$FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH"
"$bin" cache clean
test -d "$FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH"
"$bin" cache clean --yes
test ! -d "$FLUTTER_XCODE_COMPILATION_CACHE_CAS_PATH"

# Check the actual child arguments, interactive input and exit status across wrappers.
python3 - "$bin" <<'PY'
import json, os, subprocess, sys
from pathlib import Path

root = Path.cwd()
app = root / "pub app"
tool = app / ".dart_tool"
tool.mkdir(parents=True)
manifest, lock = app / "pubspec.yaml", app / "pubspec.lock"
config = tool / "package_config.json"
manifest.write_text("name: app\n")
lock.write_text("locked")
config.write_text(json.dumps({"configVersion": 2, "generator": "pub",
                              "packages": [{"name": "app", "rootUri": "../"}]}))
(tool / "package_graph.json").write_text('{"roots":["app"]}')
calls = app / "calls"
for name in ["flutter", "fvm"]:
    path = app / name
    path.write_text("#!" + sys.executable + """
import json, os, sys
with open("calls", "a") as f:
    print(json.dumps(sys.argv[1:]), file=f)
if "--enforce-lockfile" in sys.argv:
    assert sys.stdin.read() == ""
    print("private pub output")
    noise = "x" * 200000
    reason = "could not find package private in cache"
    print(noise + reason if os.getenv("XCAS_LANG") == "zh" else reason + noise, file=sys.stderr)
    sys.exit(int(os.environ.get("FAIL_GET", "0")))
if "run" in sys.argv:
    assert sys.stdin.readline() == "input\\n"
print("original")
sys.exit(17)
""")
    path.chmod(0o755)

def stale():
    os.utime(lock, (100, 100))
    os.utime(config, (101, 101))
    os.utime(manifest, (102, 102))

def run(prefix, args, *, dry=False, ide=False, **env):
    calls.write_text("")
    command = [sys.argv[1]]
    if ide:
        env["XCAS_PASSTHROUGH"] = str(app / "flutter")
    else:
        command += ["exec"] + (["--dry-run"] if dry else []) + ["--", str(app / prefix[0]), *prefix[1:]]
    result = subprocess.run(command + args, cwd=app, input="input\n", text=True,
                            capture_output=True, timeout=20, env={**os.environ, **env})
    assert result.returncode == (0 if dry else 17), result
    assert "private" not in result.stdout + result.stderr
    if "FAIL_GET" in env:
        reason = "pub get exited with code 65 (offline cache miss)" if env.get("XCAS_LANG") != "zh" else "pub get 退出码 65（离线缓存缺失）"
        assert reason in result.stderr, result.stderr
    else:
        assert "offline cache miss" not in result.stderr
    if not dry:
        assert result.stdout == "original\n", result
    return [json.loads(line) for line in calls.read_text().splitlines()]

build = ["build", "ios"]
get = ["pub", "get", "--offline", "--enforce-lockfile"]
for prefix in [["flutter"], ["fvm", "flutter"], ["fvm", "spawn", "3.44.9"]]:
    stale()
    assert run(prefix, build) == [prefix[1:] + get, prefix[1:] + build]
    assert run(prefix, build) == [prefix[1:] + build]
stale()
for args in [build + ["--no-pub"], ["run", "-d", "android"], ["build", "web"], ["pub", "get"]]:
    assert run(["flutter"], args) == [args]
assert run(["flutter"], build, dry=True) == []
policy = app / ".xcas.json"
policy.write_text('{"pubPreflight":false}')
assert run(["flutter"], build) == [build]
policy.unlink()
assert run(["flutter"], build, FAIL_GET="65") == [get, build]
assert lock.stat().st_mtime == 100 and config.stat().st_mtime == 101
args = ["run", "--machine", "-d", "ios"]
assert run([], args, ide=True, FAIL_GET="65", XCAS_LANG="zh") == [get, args]
assert run([], args, ide=True) == [get, args]
PY
