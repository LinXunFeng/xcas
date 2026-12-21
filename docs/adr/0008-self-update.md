# Keep upgrades with the original installer

Both the shell installer and the documented source build install into the same directory. Mark the shell install with a versioned extended attribute and require the Homebrew receipt for a keg. A missing marker can require reinstalling, but guessing from PATH could overwrite a local build or upgrade the wrong copy.

## Update contract

- Only an explicit `xcas update` or `xcas update --check` queries the latest stable GitHub release. Checking prints both versions without changing the installation. Never downgrade.
- Keep Homebrew upgrades on the tap named by the active keg's receipt. Disable global auto-update, dependent upgrades and cleanup. Never switch sources implicitly.
- For `LinXunFeng/tap`, fast-forward only that tap and verify the formula against the release asset.
- For `homebrew/core`, ask Homebrew for the available xcas version and upgrade the fully qualified formula only if it matches the GitHub release and is not pinned. Homebrew owns the formula and bottle checksums. A formula revision such as `_1` does not change the CLI version.
- For a shell installation, verify the versioned archive against GitHub's SHA-256 digest and check the staged executable's version before an atomic replacement. Leave unknown installations alone.
