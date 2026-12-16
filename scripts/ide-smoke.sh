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

export XCAS_PASSTHROUGH=flutter
cat > "$FLUTTER_ROOT/bin/flutter" <<'EOF'
#!/bin/bash
set -eu
[[ "${FLUTTER_XCODE_COMPILATION_CACHE_ENABLE_CACHING-unset}" == "$EXPECTED" ]]
[[ -z "${XCAS_PASSTHROUGH+x}" ]]
[[ "$1" == run && "$2" == --machine && "$3" == --start-paused ]]
[[ "$4" == -d && "$5" == "$DEVICE" && "$6" == '--dart-define=key=a b;$HOME' ]]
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
