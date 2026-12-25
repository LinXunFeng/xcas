# xcas usage guides

[简体中文](README-zh.md) · [Install](../../README.md#install)

For Android, go directly to [Gradle and Flutter Android remote caching](remote.md). For Apple builds follow these steps.

1. Install full Xcode 26 or later. Path mapping requires Xcode 27 or later.
2. Run `xcas doctor` as the build user.
3. Pick your build tool.

| Tool | Local development | CI |
| --- | --- | --- |
| Native | [Xcode](xcode.md#xcode) · [xcodebuild](xcode.md#xcodebuild) | [Archive](xcode.md#ci-and-jenkins) |
| Flutter | [VS Code and Android Studio](flutter.md#ide-debugging) · [Terminal and FVM](flutter.md#terminal) | [Build an IPA](flutter.md#ci-and-jenkins) |

[CLI reference](cli.md) · [Project settings](cli.md#project-settings) · [Build reports](cli.md#build-reports) · [Cache management](cli.md#cache-management)

## Quick checks

| What to check | Command |
| --- | --- |
| Project settings | `xcas config` |
| Xcode version and cache path | `xcas status` |
| Build times and cache hits | `xcas stats --current-project` |
| Compare build times | [Run a three-build benchmark](cli.md#benchmark) |

> `stats` imports Xcode builds using the xcas cache directory, including native builds during `flutter run`. With `cache n/a`, the log has too little information to count hits.
