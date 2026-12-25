---
name: xcas-release
description: Guide, prepare, publish, or resume an xcas CLI release, including GitHub Actions, the Homebrew tap, and installation checks. Use for xcas 发版、选版本、发布前检查、续发 or 补发 Homebrew.
---

# Release xcas

Work from the xcas repository root. Read [the release guide](../../../docs/releasing.md), [the workflow](../../../.github/workflows/release.yml) and [the packager](../../../scripts/package.sh) before acting. Follow the user's language.

## Guide the decision

- For guidance or an invocation without a version, start read-only. Compare the working tree, local HEAD, remote main, latest published release, tags and `cliVersion` in `Sources/xcas/CLI.swift`. Summarize changes since the last release. Identify uncommitted or unpushed changes separately.
- Honor a specified version. Otherwise recommend a patch for fixes or a minor for new features. Flag breaking changes separately, especially before 1.0. If nothing changed, explain that and offer to verify the existing release.
- Show the current and proposed versions, intended changes, checks and pending actions. For guidance, ask only for unresolved decisions. For local preparation, stop before committing. Require explicit authorization for commits, pushes, tag publication (which also updates the tap) and any manual recovery. Bundle missing permissions in one question and reuse prior authorization for this release.
- Check the actual remotes, GitHub account and access to `LinXunFeng/xcas` and `LinXunFeng/homebrew-tap` before writing. Check the tap workflow is on main and the required Actions secret names are present in xcas. Follow the release guide for missing setup. Keep unrelated changes out of commits. Never print tokens, personal emails or local paths.

## Prepare and publish

1. Use a stable `MAJOR.MINOR.PATCH` and matching `vMAJOR.MINOR.PATCH` tag. Check local and remote tags, releases and the tap first. For an existing tag, follow the recovery rules below. Before creating a new tag, require a numerically higher version than both the latest stable release and the tap.
2. Generate concise English release notes in `docs/releases/vMAJOR.MINOR.PATCH.md` from the actual changes since the previous stable tag. Explain user-visible behavior, defaults, breaking changes and migration steps where relevant. Review the notes for accuracy and sensitive information. Include them in the version commit. Follow the [publish checklist](../../../docs/releasing.md#publish) for the version edit and local tests. Run additional README checks relevant to the changes.
3. Review the staged diff and scan for sensitive data. Use the authenticated account's GitHub noreply identity for author, committer and annotated tagger for the release commit and tag. Scope it to the commands, verify metadata before pushing and use English commit messages.
4. Push the authorized release commit to main. Confirm the intended SHA is on remote main. Create and push only the matching annotated tag. Track the tag run of `release.yml` by tag and SHA using `gh run list`, then `gh run watch RUN_ID --exit-status`. The main branch run cannot publish a release.

## Update Homebrew and verify

Compare the published GitHub Release body with the [version-specific source](../../../docs/releasing.md#correct-release-notes) before reporting success. For a missing or incorrect body, follow that recovery procedure with authorization.

1. Download all [release files](../../../docs/releasing.md#release-files) from the exact published tag into a fresh temporary directory. Check the shared installer against all three versioned URLs and SHA-256 checksums, and the Homebrew formula against the macOS archive. Verify the archive contents, neutral ownership, both architectures and valid signatures on all three macOS executables. Check each Linux executable against its matching SHA-256 and target architecture, and confirm both Linux smoke jobs passed. Check for personal paths or credentials and stop on any mismatch.
2. Check the tag run’s `update-tap` job and the matching `Update xcas` run in the tap. Verify remote `Formula/xcas.rb` on main matches the **published** asset. A successful dispatch alone does not prove the update landed. The tap bot handles the commit.
3. Test the [README](../../../README.md) commands without GitHub credentials. Use a temporary HOME and pipefail for `curl | sh`. Check that latest resolves to the target before using the latest URL. On Linux, check `~/.local/bin/xcas-server serve --help` and compare the installed file with the matching release executable. On macOS, use a fresh Homebrew install or upgrade an existing installation when authorized, then run `brew test LinXunFeng/tap/xcas`. Run each installed CLI by its own path with `--version` and `doctor`. Compare both CLIs with the published executable. Preserve pre-existing installations and disclose any untested path.
4. Report the release, tag workflow and tap commit links, verified versions, privacy checks and any remaining failures. Distinguish local results from published results.

## Resume safely

After a timeout or interruption, inspect the remote SHA, tag target, workflow run ID, release assets and tap state. Resume only missing authorized steps. Never move an existing tag or overwrite a published asset.

- If the tag points elsewhere or a fix requires a different commit, explain the conflict and propose a fresh version.
- If the correct tag exists, watch its active run. For a failed run, inspect `gh run view RUN_ID --log-failed` privately. Only for a transient failure with no release or draft and no active retry, rerun the failed jobs with `gh run rerun RUN_ID --failed` within the authorized scope. Track the new attempt on the same run.
- If the release already exists, verify its assets before continuing. For a tap-only failure, use the [recovery procedure](../../../docs/releasing.md#resume-after-a-tap-failure) and verify the remote formula. Do not republish.
