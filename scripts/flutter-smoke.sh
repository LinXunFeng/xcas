#!/bin/bash
set -euo pipefail
export XCAS_LANG=en
bin="${XCAS_BIN:-$PWD/.build/debug/xcas}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export XCAS_HOME="$tmp/store"
export XCAS_PRIVATE_CANARY=xcas-smoke-private-value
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
    if grep -Eq 'xcas-smoke-private-value|VERBOSE_SCRIPT_LOGGING|DART_DEFINES=' "$tmp/$label.log"; then
        return 1
    fi
    if [[ $1 == exec ]]; then
        grep -Eq '^xcas: .*cache [0-9]+/[1-9][0-9]*' "$tmp/$label.log"
    fi
}
for checkout in demo other; do
    cd "$tmp/$checkout"
    run_build "$checkout" exec --diagnostics -- flutter build ios --simulator --debug --no-pub
    test -d build/ios/iphonesimulator/Runner.app
    "$bin" stats --current-project | grep -q '^1 builds, 0 failed, 1 observed'
done
cd "$tmp/demo"
run_build bench benchmark --ci -- flutter build ios --simulator --debug --no-pub
# Opt in with an already installed SDK version to exercise FVM without installing it.
if [[ -n ${XCAS_FVM_VERSION:-} ]]; then
    # Reproduce Xcode logs without the invocation marker while running the real SDK.
    export XCAS_TEST_FVM="$(command -v fvm)"
    cat >"$tmp/fvm" <<'EOF'
#!/bin/bash
unset XCAS_INVOCATION_ID
exec "$XCAS_TEST_FVM" "$@"
EOF
    chmod +x "$tmp/fvm"
    run_build archive exec --ci -- "$tmp/fvm" spawn "$XCAS_FVM_VERSION" build ipa --release --no-codesign
else
    run_build archive exec --ci -- flutter build ipa --release --no-codesign --no-pub
fi
test -d build/ios/archive/Runner.xcarchive
"$bin" stats --current-project | grep -q '^2 builds, 0 failed, 2 observed'
