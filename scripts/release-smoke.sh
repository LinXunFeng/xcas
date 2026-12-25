#!/bin/bash
set -euo pipefail
unset XCAS_PASSTHROUGH
export dist="$PWD/.build/dist"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/test home" PATH="$tmp:$PATH" LC_ALL=C
bin="$HOME/.local/bin"
version=$(sed -n 's/^let cliVersion = "\(.*\)"$/\1/p' Sources/xcas/CLI.swift)
export version
cat >"$tmp/curl" <<'SH'
#!/bin/sh
set -eu
output=$5
url=$6
test "$url" = "https://github.com/LinXunFeng/xcas/releases/download/v$version/$expected_asset"
cat "$dist/$expected_asset" >"$output"
if [ -n "${corrupt:-}" ]; then echo bad >>"$output"; fi
SH
chmod +x "$tmp/curl"

if (cd "$tmp" && HOME=relative sh <"$dist/install.sh") >"$tmp/result" 2>&1; then exit 1; fi
grep -q 'HOME must be an absolute path' "$tmp/result"
test ! -e "$tmp/relative"

check_corrupt_download() {
  if corrupt=yes sh <"$dist/install.sh" >"$tmp/result" 2>&1; then exit 1; fi
  grep -q FAILED "$tmp/result"
  echo old | cmp - "$1"
}

if [ "$(uname -s)" = Linux ]; then
  export expected_asset="xcas-server-linux-${1:?expected amd64 or arm64}"
  (cd "$dist" && sha256sum --check "$expected_asset.sha256")
  sh <"$dist/install.sh"
  test "$(ls -A "$bin")" = xcas-server
  installed="$bin/xcas-server"
  cmp "$dist/$expected_asset" "$installed"
  echo old >"$installed"
  check_corrupt_download "$installed"
  sh <"$dist/install.sh"
  cmp "$dist/$expected_asset" "$installed"
  python3 remote/test_defaults.py "$installed"
  exit 0
fi

(
  cd "$dist"
  for arch in amd64 arm64; do
    server="xcas-server-linux-$arch"
    shasum -a 256 "$server" | cmp - "$server.sha256"
    info=$(go version -m "$server")
    for setting in GOOS=linux GOARCH="$arch" CGO_ENABLED=0; do
      grep -Fxq $'\tbuild\t'"$setting" <<<"$info" || {
        echo "Expected $setting in $server" >&2
        exit 1
      }
    done
  done
)
export expected_asset=xcas-macos.tar.gz
test "$("$dist/xcas" --version)" = "xcas $version"
ruby -c "$dist/xcas.rb"
tar -xOzf "$dist/xcas-macos.tar.gz" yaml-licenses.txt | cmp docs/yaml-licenses.txt -
grep -Fq "sha256 \"$(shasum -a 256 "$dist/xcas-macos.tar.gz" | cut -d ' ' -f1)\"" "$dist/xcas.rb"
XCAS_PASSTHROUGH=/bin/echo sh <"$dist/install.sh"
installed="$bin/xcas"
for file in xcas xcas-server xcas-proxy xcas.init.gradle; do
  cmp "$dist/$file" "$bin/$file"
done
test -x "$bin/xcas-proxy"
if (( $(sw_vers -productVersion | cut -d. -f1) >= 15 )); then
  if "$bin/xcas-proxy" >"$tmp/proxy-usage" 2>&1; then exit 1; fi
  grep -q 'Usage: xcas-proxy' "$tmp/proxy-usage"
fi
"$bin/xcas-server" serve --help >"$tmp/server-usage" 2>&1
grep -q 'Usage of serve' "$tmp/server-usage"
cmp remote/xcas.init.gradle "$bin/xcas.init.gradle"
test "$(/usr/bin/xattr -p com.linxunfeng.xcas.installer "$installed")" = "$version"
echo old >"$installed"
echo old >"$bin/xcas-server"
rm "$bin/xcas.init.gradle"
mkdir "$bin/xcas.init.gradle"
if sh <"$dist/install.sh" >"$tmp/result" 2>&1; then exit 1; fi
grep -q 'Cannot replace a directory' "$tmp/result"
test "$(cat "$bin/xcas-server")" = old
rmdir "$bin/xcas.init.gradle"
check_corrupt_download "$installed"
test "$(XCAS_PASSTHROUGH=/bin/echo "$dist/xcas" --version)" = --version
