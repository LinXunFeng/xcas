#!/bin/bash
set -euo pipefail
unset XCAS_PASSTHROUGH
build=(swift build -c release --product xcas --arch arm64 --arch x86_64)
"${build[@]}"
bin=$("${build[@]}" --show-bin-path)/xcas
out=.build/dist
mkdir -p "$out"
# Remove debug map entries containing absolute source and object paths before signing.
strip -S -no_code_signature_warning -o "$out/xcas" "$bin"
if LC_ALL=C grep -aqF -e "$PWD/" -e '/Users/' -e '/private/var/folders/' "$out/xcas"; then
  echo "Local paths found in release binary" >&2
  exit 1
else
  [[ $? == 1 ]] || { echo "Binary scan failed" >&2; exit 1; }
fi
archs=$(lipo -archs "$out/xcas")
[[ $archs == *arm64* && $archs == *x86_64* ]]
codesign --force --sign - "$out/xcas"
codesign --verify --all-architectures "$out/xcas"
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

COPYFILE_DISABLE=1 tar -czf "$out/xcas-macos.tar.gz" --format ustar --uid 0 --gid 0 --uname root --gname wheel -C "$out" xcas
digest=$(shasum -a 256 "$out/xcas-macos.tar.gz")
url="https://github.com/LinXunFeng/xcas/releases/download/v$version/xcas-macos.tar.gz"
for file in install.sh xcas.rb; do
  sed -e "s|@URL@|$url|g" -e "s/@VERSION@/$version/g" \
    -e "s/@SHA256@/${digest%% *}/g" "scripts/$file.in" >"$out/$file"
done
