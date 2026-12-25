# Releasing xcas

## One-time setup

1. Deploy `.github/workflows/update_tap_xcas.yaml`, `scripts/update_xcas.py` and `scripts/test_update_xcas.py` on the default branch of [homebrew-tap](https://github.com/LinXunFeng/homebrew-tap). Its Actions bot needs permission to push to main.
2. Install a GitHub App with **Contents: Read and write** on just that tap. In [xcas Actions secrets](https://github.com/LinXunFeng/xcas/settings/secrets/actions), set `TAP_APP_PRIVATE_KEY` to its PEM private key and provide either `TAP_APP_CLIENT_ID` (preferred) or `TAP_APP_ID` (numeric App ID). The client ID takes precedence. Use the secrets UI or standard input. Never commit the key. Restrict who can push release tags.
3. Deploy the xcas workflow. Only the tap sync job requests a short-lived token scoped to the tap. The tap uses its own Actions token for the commit.

## First release with remote cache support

Before tagging, review the new install and test blocks in `scripts/xcas.rb.in` with the tap maintainer. The tap rejects changes beyond the URL, version and checksum. Coordinate the trusted formula change with publication so the new install block never runs against a CLI-only archive. Verify that the formula matches the published `xcas.rb` byte for byte before dispatching a retry.

Include a migration note for curl users. The new CLI prefers `.xcas.yaml` and still reads `.xcas.json` in directories without YAML. Keep JSON until all build machines can read YAML. Older versions of `xcas update` extract only the CLI. Run the installer again or run `xcas update` a second time with the new CLI to install missing components.

## Release files

The packager writes the following files to `.build/dist` for the same tag.

- **Both platforms** — `install.sh` selects the macOS archive or the Linux server for the host CPU. It embeds versioned URLs and SHA-256 checksums for all three downloads.
- **macOS** — `xcas-macos.tar.gz` and `xcas.rb`. The archive contains three ad hoc signed universal binaries (`xcas`, `xcas-server`, `xcas-proxy`), `xcas.init.gradle` and `yaml-licenses.txt`. Keep the four runtime files together. The CLI requires macOS 13+ and the Xcode remote proxy requires macOS 15+.
- **Linux** — `xcas-server-linux-amd64` and `xcas-server-linux-arm64`, each with a matching `.sha256` file. These are standalone, statically linked executables. The [Linux instructions](usage/remote.md#linux) cover download, checksum verification and startup.

## Publish

1. Update `cliVersion` in `Sources/xcas/CLI.swift` using semantic versioning. Leave the JSON report schema version unchanged for CLI-only releases.
   Include `docs/releases/$TAG.md` in the same commit. The xcas-release skill drafts English notes from the changes since the previous stable tag. For a manual release, write the file before packaging. Review the user impact, compatibility and migration instructions against the diff. Use versioned links and omit private details.
2. Run `swift test`, `go -C remote/server test ./...`, `bash scripts/package.sh "$TAG"` and `bash scripts/release-smoke.sh` with `TAG` set to the intended tag, including the `v` prefix. Packaging requires Xcode 26 or later with a Swift toolchain compatible with the pinned proxy dependencies, plus Go 1.23+. The smoke test checks the Linux targets and checksums alongside the macOS installers.
3. After the change lands, push the matching `vMAJOR.MINOR.PATCH` tag. Branch and pull request builds only test and package. Tagged packaging checks the compiled version and rejects missing or blank notes. On both Linux architectures, Actions runs `bash scripts/release-smoke.sh <arch>` with `amd64` or `arm64`. It runs the packaged installer against local assets, compares the installed server with the expected binary and checks that corrupt downloads fail. It runs `remote/test_defaults.py` on the installed server to check authentication, cache reads and writes, and persistence after restart. Both jobs must pass before the workflow publishes the [release files](#release-files) and checks the published body against the tagged notes. The README curl command follows the latest release.
4. The `update-tap` job sends `update-tap-xcas` with the version to the tap. The receiver downloads that version's archive and formula from xcas. It computes SHA-256 and compares the published formula with the existing one updated only for the version, URL and checksum. It commits matching changes to main. The sender waits up to roughly five minutes for the remote formula to match the published file.
5. Verify both [macOS installation methods](../README.md#install). Existing Homebrew users can run `brew update` and `brew upgrade xcas`. Check `xcas --version` and `xcas doctor`. Download both Linux binaries and their checksum files from the exact tag and run `shasum -a 256 -c xcas-server-linux-{amd64,arm64}.sha256` in the download directory. On Linux, run the same installer in a temporary HOME, compare the installed server with the matching binary and check `~/.local/bin/xcas-server serve --help`.

## Correct release notes

Inspect the existing body and assets first. Read the notes from the release tag. For `v0.1.0` and `v0.2.0` only, use the reviewed backfill on main because those tags predate versioned notes. With approval, edit only the body and verify it again. Never move a tag or replace assets to correct notes.

```sh
set -euo pipefail
source_ref=$TAG
case "$TAG" in
  v0.1.0|v0.2.0) source_ref=main ;;
esac
notes=$(git show "$source_ref:docs/releases/$TAG.md")
grep -q '[^[:space:]]' <<<"$notes"
gh release edit "$TAG" --notes "$notes"
body=$(gh release view "$TAG" --json body --jq .body)
test "$body" = "$notes"
```

If verification stopped the workflow after publication, check the tap before resuming the sync below.

## Resume after a tap failure

A failed tap job leaves the GitHub Release available. Check the [Update xcas runs](https://github.com/LinXunFeng/homebrew-tap/actions/workflows/update_tap_xcas.yaml) and the remote formula before retrying. Wait for any active attempt. Fix missing credentials or push permissions first.

- To sync the latest release, run `gh workflow run release.yml --ref main` in xcas. This skips the build and publication jobs but **can commit to the tap's main branch** if the formula is behind. For a credential check without a new tap commit, first confirm that the remote formula already matches the latest release. Check the corresponding tap run for success.
- For an older tag, inspect the tap version first. Never downgrade the tap.
- If the receiver failed, run **Update xcas** on the tap's main branch with the published version **without** the `v` prefix. An identical version and digest cause no commit. Older versions and changed checksums for an existing version are rejected.
- If the formula structure changed, review the differences and update the trusted tap formula before retrying. Do not bypass checksum verification, recreate the release or move the tag.
