#!/bin/bash
set -euo pipefail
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
