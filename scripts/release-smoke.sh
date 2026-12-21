#!/bin/bash
set -euo pipefail
unset XCAS_PASSTHROUGH
export dist="$PWD/.build/dist"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/test home" PATH="$tmp:$PATH"
cat >"$tmp/curl" <<'SH'
#!/bin/sh
set -eu
test "$6" = "https://github.com/LinXunFeng/xcas/releases/download/v$version/xcas-macos.tar.gz"
cp "$dist/xcas-macos.tar.gz" "$5"
if [ -n "${corrupt:-}" ]; then echo bad >>"$5"; fi
SH
chmod +x "$tmp/curl"
version=$("$dist/xcas" --version)
export version=${version#xcas }
ruby -c "$dist/xcas.rb"
grep -Fq "sha256 \"$(shasum -a 256 "$dist/xcas-macos.tar.gz" | cut -d ' ' -f1)\"" "$dist/xcas.rb"
XCAS_PASSTHROUGH=/bin/echo sh <"$dist/install.sh"
installed="$HOME/.local/bin/xcas"
cmp "$dist/xcas" "$installed"
test "$(/usr/bin/xattr -p com.linxunfeng.xcas.installer "$installed")" = "$version"
echo old >"$installed"
if corrupt=yes sh <"$dist/install.sh" >"$tmp/result" 2>&1; then exit 1; fi
grep -q FAILED "$tmp/result"
test "$(cat "$installed")" = old
test "$(XCAS_PASSTHROUGH=/bin/echo "$dist/xcas" --version)" = --version
