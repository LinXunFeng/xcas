#!/bin/bash
set -euo pipefail
unset XCAS_PASSTHROUGH
out=.build/dist
mkdir -p "$out"
sign_binary() {
  local file=$1 archs
  archs=$(lipo -archs "$out/$file")
  [[ $archs == *arm64* && $archs == *x86_64* ]]
  codesign --force --sign - "$out/$file"
  codesign --verify --all-architectures "$out/$file"
  check_paths "$file"
}

check_paths() {
  local file=$1
  if LC_ALL=C grep -aqF -e "$PWD/" -e '/Users/' -e '/private/var/folders/' "$out/$file"; then
    echo "Local paths found in $file" >&2
    exit 1
  else
    [[ $? == 1 ]] || { echo "Binary scan failed" >&2; exit 1; }
  fi
}

build_server() {
  CGO_ENABLED=0 GOOS=$1 GOARCH=$2 go -C remote/server build \
    -trimpath -buildvcs=false -ldflags="-s -w" -o "$PWD/$3" .
}

build=(swift build -c release --arch arm64 --arch x86_64)
"${build[@]}" --product xcas
strip -S -no_code_signature_warning -o "$out/xcas" "$("${build[@]}" --show-bin-path)/xcas"
sign_binary xcas
version=$("$out/xcas" --version)
version=${version#xcas }
[[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
if [[ -n ${1:-} ]]; then
  if [[ $1 != "v$version" ]]; then
    echo "Release tag must match v$version" >&2
    exit 1
  fi
  notes="docs/releases/$1.md"
  if ! grep -q '[^[:space:]]' "$notes"; then
    echo "Missing or empty release notes in $notes" >&2
    exit 1
  fi
  cp "$notes" "$out/release-notes.md"
fi

# BoringSSL embeds source locations in diagnostics, even after stripping debug symbols.
# Build each architecture separately so Xcode 26 can resolve the gRPC plugin.
proxy=(swift build -c release -debug-info-format none --package-path scripts/remote-smoke --scratch-path .build/release-proxy
  --product xcas-proxy -Xcc "-ffile-prefix-map=$PWD/=./" -Xcxx "-ffile-prefix-map=$PWD/=./")
for arch in arm64 x86_64; do
  "${proxy[@]}" --arch "$arch"
  strip -S -no_code_signature_warning -o ".build/xcas-proxy-$arch" "$("${proxy[@]}" --arch "$arch" --show-bin-path)/xcas-proxy"
done
lipo -create .build/xcas-proxy-{arm64,x86_64} -output "$out/xcas-proxy"
for arch in arm64 amd64; do
  build_server darwin "$arch" ".build/xcas-server-$arch"
  server="xcas-server-linux-$arch"
  build_server linux "$arch" "$out/$server"
  check_paths "$server"
  (cd "$out" && shasum -a 256 "$server" >"$server.sha256")
done
lipo -create .build/xcas-server-{arm64,amd64} -output "$out/xcas-server"
cp remote/xcas.init.gradle docs/yaml-licenses.txt "$out/"
binaries=(xcas xcas-server xcas-proxy)
sign_binary xcas-server
sign_binary xcas-proxy

COPYFILE_DISABLE=1 tar -czf "$out/xcas-macos.tar.gz" --format ustar --uid 0 --gid 0 --uname root --gname wheel -C "$out" "${binaries[@]}" xcas.init.gradle yaml-licenses.txt
digest=$(shasum -a 256 "$out/xcas-macos.tar.gz")
read -r amd64_digest _ <"$out/xcas-server-linux-amd64.sha256"
read -r arm64_digest _ <"$out/xcas-server-linux-arm64.sha256"
release_url="https://github.com/LinXunFeng/xcas/releases/download/v$version"
for file in install.sh xcas.rb; do
  sed -e "s|@URL@|$release_url/xcas-macos.tar.gz|g" -e "s/@VERSION@/$version/g" \
    -e "s|@RELEASE_URL@|$release_url|g" \
    -e "s/@LINUX_AMD64_SHA256@/$amd64_digest/g" \
    -e "s/@LINUX_ARM64_SHA256@/$arm64_digest/g" \
    -e "s/@SHA256@/${digest%% *}/g" "scripts/$file.in" >"$out/$file"
done
