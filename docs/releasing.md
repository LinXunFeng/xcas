# Releasing xcas

1. Update `cliVersion` in `Sources/xcas/CLI.swift` using semantic versioning. Leave the JSON report schema version unchanged for CLI-only releases.
2. Run `swift test`, `bash scripts/package.sh v0.1.0` (substitute the intended tag) and `bash scripts/release-smoke.sh`. The package contains an ad hoc signed universal binary. The smoke test simulates downloads, including a damaged archive.
3. After the change lands, push a matching `vMAJOR.MINOR.PATCH` tag. GitHub Actions checks the compiled version, then publishes the archive, installer and formula to the GitHub Release. Branch and pull request builds only test and package.
4. Download `xcas.rb` and `xcas-macos.tar.gz` from that release. Verify the URL and SHA-256 in the formula against the published archive. Publish the formula as `Formula/xcas.rb` in the [Homebrew tap](https://github.com/LinXunFeng/homebrew-tap). This separate step keeps cross-repository credentials out of the workflow.
5. Test both README installation commands without GitHub credentials and check `xcas --version` against the tag.
