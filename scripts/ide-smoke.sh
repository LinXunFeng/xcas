#!/bin/bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/ide bin" "$tmp/selected sdk/bin" "$tmp/android/platform-tools"
cp "${XCAS_BIN:-$PWD/.build/debug/xcas}" "$tmp/ide bin/"
cd "$tmp"
export FLUTTER_ROOT="$PWD/selected sdk" ANDROID_HOME="$PWD/android" XCAS_HOME="$PWD/store"
tool="$PWD/ide bin/xcas"
python3 - "$tool" <<'PASSTHROUGH'
import json, os, pathlib, subprocess, sys
tool = sys.argv[1]
root = pathlib.Path.cwd()
target = root / "ide bin/react-native"
target.write_text("#!" + sys.executable + """
import json, os, sys
assert 'XCAS_PASSTHROUGH' not in os.environ
assert 'FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING' not in os.environ
print(json.dumps([sys.argv[1:], os.getcwd(), os.getpid()]))
sys.stderr.write(sys.stdin.read())
sys.exit(23)
""")
target.chmod(0o755)
env = dict(os.environ, PATH=str(target.parent) + ':' + os.environ['PATH'],
           DEVELOPER_DIR=str(root / 'missing'))
args = ['run-ios', '--ci', '--', '', 'a b;$HOME', '中文']
flutter = root / 'ide bin/flutter'
flutter.symlink_to(target)
for name, tail in [
    ('react-native', args), (str(target), ['doctor']), ('react-native', []),
    ('react-native', ['--help']), ('react-native', ['--', 'exec']),
    (str(flutter), ['doctor']), (str(flutter), ['build', '--help']),
    (str(flutter), ['build', 'bundle']),
]:
    for command, variables in [([tool, 'exec', '--', name] + tail, env),
                               ([tool] + tail, dict(env, XCAS_PASSTHROUGH=name))]:
        p = subprocess.Popen(command, env=variables, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.PIPE, text=True)
        out, err = p.communicate('machine input\n', timeout=5)
        assert (p.returncode, err) == (23, 'machine input\n'), (out, err)
        assert json.loads(out) == [tail, str(root), p.pid]
for command, variables in [([tool, 'exec', '--', '/usr/bin/printf'], env),
                           ([tool], dict(env, XCAS_PASSTHROUGH='/usr/bin/printf'))]:
    assert subprocess.check_output(command + ['%s', b'abc\xff'], env=variables) == b'abc\xff'
for args in [['exec', '--'], ['exec', '--', ''], ['flutter', 'run'], ['exec', 'react-native']]:
    assert subprocess.run([tool] + args, env=env, capture_output=True).returncode != 0
assert not pathlib.Path(env['XCAS_HOME']).exists()
PASSTHROUGH

python3 - "$tool" <<'SETUP'
import json, os, pathlib, subprocess, sys, xml.etree.ElementTree as ET

tool = sys.argv[1]
app = pathlib.Path("app & '中文").resolve()
app.mkdir()
launch = app / ".vscode/launch.json"
studio = app / ".run/Flutter_xcas.run.xml"
cache = str(app / 'cache "a&b"')
missing = str(app / 'missing')

def run(*args, fail=False, **env):
    result = subprocess.run([tool, "flutter", *args], cwd=app, text=True, capture_output=True,
                            env={**os.environ, "XCAS_HOME": cache, **env})
    assert result.returncode == int(fail), (args, result)

run("init", "--vscode", fail=True)
(app / "pubspec.yaml").write_text("name: demo\n")
for args in [[], ["run"], ["init", "--vscode", "--android-studio"], ["rollback", "--ci"]]:
    run(*args, fail=True)
run("init")
original = launch.read_bytes(), studio.read_bytes()
run("init")
assert original[0] == launch.read_bytes(), launch.read_text()
assert original[1] == studio.read_bytes()
# Parse the generated entry without the JSONC markers.
block = launch.read_text().split("// xcas:begin ")[1].split("\n", 1)[1].split("// xcas:end")[0]
item = json.loads(block.strip().removesuffix(","))
assert item["name"] == "Flutter (xcas)" and item["type"] == "dart" and item["request"] == "launch"
assert os.path.samefile(item["customTool"], tool) and item["env"] == {"XCAS_PASSTHROUGH": "flutter"}
config = ET.parse(studio).find("configuration")
assert config.get("name") == item["name"] and config.get("type") == "FlutterRunConfigurationType"
assert config.find("option[@name='filePath']").get("value") == "$PROJECT_DIR$/lib/main.dart"
entries = config.findall("option[@name='envs']/entry")
actual = {e.get("key"): e.get("value") for e in entries}
expected = subprocess.check_output([tool, "exec", "--dry-run", "--", "flutter", "run"], cwd=app,
                                   env=dict(os.environ, XCAS_HOME=cache), text=True)
assert actual == dict(line.split("=", 1) for line in expected.splitlines())
run("init", "--android-studio", XCAS_HOME=cache+"2")
assert studio.read_bytes() != original[1] and launch.read_bytes() == original[0]
run("rollback", DEVELOPER_DIR=missing)
run("rollback")
assert not launch.exists() and not studio.exists()

# Comments, nested arrays, trailing commas, CRLF and user arguments survive exactly.
for raw in [b'{}', b'{"version":"0.2.0"}', b'{"configurations":[]}',
            b'{// "configurations":[\r\n"compounds":[{"configurations":["dev"]}],'
            b'"configurations" /* [ */ : [{"name":"dev","args":["https://a","[","]"],'
            b'"toolArgs":["--verbose"],"cwd":"apps/foo","env":{"A":"B"}},],}']:
    launch.write_bytes(raw)
    run("init", "--vscode", DEVELOPER_DIR=missing)
    assert not studio.exists()
    run("init", "--vscode")
    assert launch.read_text().count("Flutter (xcas)") == 1
    run("rollback")
    assert launch.read_bytes() == raw

for bad in ['{"configurations":[{"name":"Flutter (xcas)"}]}', '{"configurations":false}', '{']:
    launch.write_text(bad)
    run("init", fail=True)
    assert launch.read_text() == bad and not studio.exists()
launch.unlink()
studio.write_text("<user/>")
run("init", fail=True)
run("rollback")
assert not launch.exists() and studio.read_text() == "<user/>"
studio.unlink()
studio.parent.rmdir()
studio.parent.touch()
run("init", fail=True)
assert not launch.exists()
run("init", "--vscode")
run("rollback")
assert not launch.exists() and studio.parent.is_file()
studio.parent.unlink()
studio.parent.mkdir()
other = studio.with_name("existing.run.xml")
other.write_text('<component><configuration name="Flutter (xcas)" type="FlutterRunConfigurationType"/></component>')
run("init", fail=True)
assert not launch.exists() and not studio.exists()
other.unlink()
launch.symlink_to(app / "pubspec.yaml")
run("init", fail=True)
assert not studio.exists() and launch.is_symlink()
run("init", "--android-studio")
run("rollback")
assert not studio.exists() and launch.is_symlink()
launch.unlink()
run("init", "--android-studio")
assert not launch.exists()
run("init")
for dest in [studio, launch]:
    before = dest.read_text()
    dest.write_text(before.replace("Flutter (xcas)", "my edit"))
    edited = launch.read_bytes(), studio.read_bytes()
    run("init", fail=True)
    run("rollback", fail=True)
    assert edited == (launch.read_bytes(), studio.read_bytes())
    dest.write_text(before)
before = launch.read_text()
for edited in [before.replace("    // xcas:begin", "  // xcas:begin"),
               before.replace("// xcas:begin new ", "// xcas:begin ")]:
    launch.write_text(edited)
    run("rollback", fail=True)
    assert launch.read_text() == edited and studio.exists()
launch.write_text(before)
(app / ".xcas.yaml").write_text("enabled: false\n")
run("init", fail=True)
run("rollback")
assert not launch.exists() and not studio.exists()
SETUP

cat > "$FLUTTER_ROOT/bin/flutter" <<'EOF'
#!/bin/bash
set -eu
[[ "${FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING-unset}" == "$EXPECTED" ]] || exit 1
[[ -z "${XCAS_PASSTHROUGH+x}" ]] || exit 1
[[ "$1" == run && "$2" == --machine && "$3" == --start-paused ]] || exit 1
[[ "$4" == -d && "$5" == "$DEVICE" && "$6" == '--dart-define=key=a b;$HOME' ]] || exit 1
read -r line
printf '%s\n' "$line"
echo "app stderr" >&2
exit 17
EOF
cat > "$ANDROID_HOME/platform-tools/adb" <<'EOF'
#!/bin/bash
[[ -z "${XCAS_PASSTHROUGH+x}" ]] || exit 1
[[ "$1" == devices ]] || exit 1
echo "List of devices attached"
printf 'opaque-serial\tdevice\n'
echo "probe stderr" >&2
EOF
chmod +x "$FLUTTER_ROOT/bin/flutter" "$ANDROID_HOME/platform-tools/adb"
# Keep the mock's first launch outside the ADB probe timeout.
"$ANDROID_HOME/platform-tools/adb" devices >/dev/null 2>&1

export XCAS_PASSTHROUGH=flutter
launch() {
  export DEVICE="$1" EXPECTED="$2"
  echo '{"id":1}' | "$tool" run --machine --start-paused -d "$1" '--dart-define=key=a b;$HOME' >out 2>err && exit 1 || test "$?" = 17
  test "$(cat out)" = '{"id":1}'
  test "$(cat err)" = "app stderr"
}
launch chrome unset
launch opaque-serial unset
test ! -e "$XCAS_HOME"
DEVELOPER_DIR="$tmp/missing" launch unknown unset
test ! -e "$XCAS_HOME"
touch blocked
XCAS_HOME="$tmp/blocked" launch unknown unset
launch unknown YES
launch macos YES
FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING=NO launch ios NO
test -d "$XCAS_HOME"

python3 - "$tool" <<'LOCKTEST'
import fcntl, os, subprocess, sys
with open(os.path.join(os.environ['XCAS_HOME'], '.lock'), 'r') as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    result = subprocess.run([sys.argv[1], 'run', '--machine', '--start-paused', '-d', 'macos',
                             '--dart-define=key=a b;$HOME'], env=dict(os.environ, DEVICE='macos', EXPECTED='unset'),
                            input='locked\n', capture_output=True, text=True, timeout=8)
    assert (result.returncode, result.stdout, result.stderr) == (17, 'locked\n', 'app stderr\n'), result
LOCKTEST
