#!/bin/bash
set -euo pipefail
export XCAS_LANG=en
bin="${XCAS_BIN:-$PWD/.build/debug/xcas}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XCAS_HOME="$tmp/store"
# Older Flutter templates still specify iOS 13, below the Xcode 27.1 simulator minimum.
export FLUTTER_XCODE_IPHONEOS_DEPLOYMENT_TARGET=15.0
cd "$tmp"
flutter create --offline --platforms=ios --empty demo
cp -R demo other
(
    cd other
    flutter pub get --offline
)
run_build() {
    local label=$1
    shift
    "$bin" "$@" >"$tmp/$label.log" 2>&1 || {
        grep -E ' error: |^xcas:' "$tmp/$label.log" | tail -20
        return 1
    }
    grep -E '^(xcas:|cold:|warm:)' "$tmp/$label.log"
}
for checkout in demo other; do
    cd "$tmp/$checkout"
    run_build "$checkout" exec --diagnostics -- flutter build ios --simulator --debug --no-pub -v
    test -d build/ios/iphonesimulator/Runner.app
done
cd "$tmp/demo"
run_build bench benchmark --ci -- flutter build ios --simulator --debug --no-pub -v
run_build archive exec --ci -- flutter build ipa --release --no-codesign --no-pub -v
test -d build/ios/archive/Runner.xcarchive
