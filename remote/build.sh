#!/bin/bash
# Build optional components without changing the local-only release or user settings.
set -eu
cd "$(dirname "$0")/.."
config=${1:-release}
case "$config" in
  debug|release) ;;
  *) echo "Usage: bash remote/build.sh [debug|release]" >&2; exit 64 ;;
esac
swift build -c "$config" --product xcas
swift build -c "$config" --package-path scripts/remote-smoke --only-use-versions-from-resolved-file
out="$(swift build -c "$config" --show-bin-path)"
proxy="$(swift build -c "$config" --package-path scripts/remote-smoke --show-bin-path)"
install -m 644 remote/xcas.init.gradle "$out/xcas.init.gradle"
install -m 755 "$proxy/xcas-proxy" "$out/xcas-proxy"
go -C remote/server build -trimpath -o "$out/xcas-server" .
echo "Built xcas, xcas-server and xcas-proxy in $out"
