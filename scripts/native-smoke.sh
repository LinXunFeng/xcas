#!/bin/bash
set -euo pipefail
export XCAS_LANG=en
# Run from the repository root after swift build.
bin="${XCAS_BIN:-$PWD/.build/debug/xcas}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XCAS_HOME="$tmp/store"
mkdir -p "$tmp/one/Sources/Hello" "$tmp/one/Sources/Library/include"
cd "$tmp/one"
cat > Package.swift <<'EOF'
// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "Hello", targets: [
    .target(name: "Library"), .executableTarget(name: "Hello", dependencies: ["Library"])
])
EOF
echo 'int answer(void);' > Sources/Library/include/Library.h
echo 'int answer(void) { return 42; }' > Sources/Library/answer.c
printf 'import Library\nprint(answer())\n' > Sources/Hello/main.swift
cp -R . "$tmp/two with spaces"
build() {
    cd "$tmp/$1"
    "$bin" exec --diagnostics -- xcodebuild -scheme Hello -destination 'platform=macOS' \
        -derivedDataPath "$tmp/dd-$2" build >"$tmp/$2.log" 2>&1 || { tail -40 "$tmp/$2.log"; return 1; }
    test "$("$tmp/dd-$2/Build/Products/Debug/Hello")" = 42
    grep '^xcas:' "$tmp/$2.log"
}
build one first
build 'two with spaces' second
grep -Eq '^xcas: .*cache [1-9][0-9]*/' "$tmp/second.log"
build one third &
pid=$!
build 'two with spaces' fourth
wait "$pid"
cd "$tmp/one"
"$bin" benchmark -- xcodebuild -scheme Hello -destination 'platform=macOS' build >"$tmp/bench.log" 2>&1 || { tail -35 "$tmp/bench.log"; exit 1; }
grep -E '^(xcas: baseline|cold|warm):' "$tmp/bench.log"
grep -q '^warm: .*exit 0' "$tmp/bench.log"
"$bin" stats
