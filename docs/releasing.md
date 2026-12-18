# Releasing xcas

## One-time setup

1. Deploy `.github/workflows/update_tap_xcas.yaml`, `scripts/update_xcas.py` and `scripts/test_update_xcas.py` on the default branch of [homebrew-tap](https://github.com/LinXunFeng/homebrew-tap). Its Actions bot needs permission to push to main.
2. Install a GitHub App with **Contents: Read and write** on just that tap. In [xcas Actions secrets](https://github.com/LinXunFeng/xcas/settings/secrets/actions), set `TAP_APP_PRIVATE_KEY` to its PEM private key and provide either `TAP_APP_CLIENT_ID` (preferred) or `TAP_APP_ID` (numeric App ID). The client ID takes precedence. Use the secrets UI or standard input. Never commit the key. Restrict who can push release tags.
3. Deploy the xcas workflow. Only the tap sync job requests a short-lived token scoped to the tap. The tap uses its own Actions token for the commit.

## Publish

1. Update `cliVersion` in `Sources/xcas/CLI.swift` using semantic versioning. Leave the JSON report schema version unchanged for CLI-only releases.
   Include `docs/releases/$TAG.md` in the same commit. The xcas-release skill drafts English notes from the changes since the previous stable tag. For a manual release, write the file before packaging. Review the user impact, compatibility and migration instructions against the diff. Use versioned links and omit private details.
2. Run `swift test`, `bash scripts/package.sh "$TAG"` and `bash scripts/release-smoke.sh` with `TAG` set to the intended tag, including the `v` prefix. The archive contains an ad hoc signed universal binary.
3. After the change lands, push the matching `vMAJOR.MINOR.PATCH` tag. Branch and pull request builds only test and package. Tagged packaging checks the compiled version and rejects missing or blank notes. The workflow uses the notes as the GitHub Release body, publishes the archive, installer and formula, then checks the published body. The README curl command follows the latest release.
4. The `update-tap` job sends `update-tap-xcas` with the version to the tap. The receiver downloads that version's archive and formula from xcas. It computes SHA-256 and compares the published formula with the existing one updated only for the version, URL and checksum. It commits matching changes to main. The sender waits up to roughly five minutes for the remote formula to match the published file.
5. Verify both [installation methods](../README.md#install). Existing Homebrew users can run `brew update` and `brew upgrade xcas`. Check `xcas --version` and `xcas doctor`.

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
