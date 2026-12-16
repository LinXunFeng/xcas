# xcas

[简体中文](README-zh.md)

Share Xcode compilation results across local checkouts and CI workspaces on one Mac. xcas wraps xcodebuild, Flutter and FVM. It leaves project files alone during builds. Xcode decides which Swift and C-family compiler tasks can be reused. Dart AOT, linking, signing, exports and uploads still run.

## Install

Select a full Xcode installation. Xcode 26 supports caching. Xcode 27 adds the path mappings used here. The Swift package targets macOS 13 or later and has no third-party dependencies.

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
```

## Build

Place xcas options before `--` and the executable and its arguments after it. Generic tools such as `react-native` pass through without Xcode discovery or cache injection. An IDE can set `XCAS_PASSTHROUGH` to one executable name on `PATH` or a path. Scope it to that launch and supply arguments separately.

```sh
xcas exec -- flutter run
xcas exec -- fvm flutter build ios --simulator --debug -v
xcas exec --ci -- fvm spawn 3.44.9 build ipa --release
xcas exec --diagnostics -- xcodebuild -workspace App.xcworkspace -scheme App build
xcas exec --root ../.. --dry-run -- flutter build ios
xcas exec -- react-native run-ios
```

- The mapping root defaults to a containing Jenkins `WORKSPACE`, an ancestor with melos.yaml or a Dart workspace declaration, the nearest Git checkout, then the working directory. Use `--root` to choose a containing directory with the same relative layout in every checkout. Mapping roots containing `=`, `$` or newlines are unsupported.
- Keep Xcode's per-workspace DerivedData default or pass a unique `-derivedDataPath` per checkout with a scheme. xcas preserves explicit settings and paths. Never share a writable build directory between concurrent jobs. Keep Flutter build directories, Pods and generated files separate too.
- `--ci` disables indexing. `--diagnostics` enables extra cache remarks. `--dry-run` shows settings without launching a build. Existing xcodebuild assignments and Flutter environment overrides win in normal builds.
- Interactive Flutter commands take over the terminal. Native commands and cache-enabled Flutter builds stream output and report elapsed time, status and observed cache hits on stderr. Use `-v` for Flutter builds to expose Xcode summaries. Quiet builds may show `cache n/a`. Verbose logs may contain sensitive build settings. Protect CI output.

## Project defaults and reports

Place an optional `.xcas.json` in the project. The nearest file wins. A relative `root` starts at the file’s directory and must contain the launch directory. Explicit CLI options override file defaults, then automatic discovery applies. Set `enabled` to false to forward builds without injection. This leaves existing environment variables intact, suppresses exports and disables init and benchmark. Unknown fields fail validation. Interactive Flutter runs fall back to direct execution.

```json
{"enabled": true, "root": ".", "ci": false, "diagnostics": false}
```

```sh
xcas config --json
xcas status --json
xcas cache size --json
xcas stats --json --current-project --limit 10
xcas stats --json --build 27A9275
```

Each JSON response contains `schemaVersion: 1`, `command` and either `data` or `error`. Also supported on doctor, cache clean/prune and benchmark. Place the flag before the benchmark separator. Benchmark logs go to stderr. A failing build returns its exit code and completed runs. Leave the flag off for human output.

Stats cover all matching recorded builds, including failures. The default limit of 20 only caps recent rows. Use 0 for totals only. `hitRate` is hits divided by observed lookups (0–1), omitted when unknown. Dates use ISO 8601, durations use seconds and cache sizes use allocated bytes rounded to KiB. `skipped` counts unreadable files before filtering. Older records lack a project ID and are excluded by `--current-project`. Changing the mapping root changes the ID.

Swift clients can depend on the `XcasCore` library product. Use `Project(directory:)` for effective settings, `History(base:)` for statistics and `Store(base:toolchain:).manage(.size)` for cache inventory. Run filesystem and toolchain queries off the main thread.

## VS Code

In your existing Dart launch configuration, set `customTool` and add `XCAS_PASSTHROUGH` to `env`. Keep your original `cwd`, `args` and `toolArgs`. This example assumes the app is the workspace root.

```json
{
  "name": "Flutter (xcas)",
  "type": "dart",
  "request": "launch",
  "customTool": "${env:HOME}/.local/bin/xcas",
  "env": { "XCAS_PASSTHROUGH": "flutter" }
}
```

Select a device and press F5. Leave `customToolReplacesArgs` at its default. The wrapper runs the adapter's `FLUTTER_ROOT/bin/flutter`, falling back to Flutter on PATH.

- Android and web targets bypass Xcode and cache setup. For opaque IDs, xcas waits up to 600 ms for an exact connected ID in `adb devices` without running `flutter devices`. Set ANDROID_HOME or ANDROID_SDK_ROOT to select your SDK.
- iOS, macOS and unresolved targets attempt cache setup. Missing selectors, ID prefixes or unavailable ADB can put Android in this group. Flutter consumes these settings only for Apple builds. If Xcode detection or cache setup fails, Flutter still launches unchanged. A failing Flutter process is never retried.
- Flutter owns the debug session and hot reload. Interactive runs do not create xcas history records.

## CI and Xcode

Prefer wrapping the build command. To keep an existing Flutter script, evaluate the exports in a fresh job shell before the first build. Regenerate them when changing checkouts or Xcode versions.

```sh
exports="$(xcas env --flutter --ci)" || exit 1
eval "$exports"
flutter build ipa --release
```

For Xcode, run `xcas init` beside a local xcconfig and add `#include? "Xcas.xcconfig"` to that local configuration. The generated file contains machine-specific paths. Keep it out of Git. Only targets using the configuration inherit it. Remove the include and run `xcas rollback` there to remove the unchanged file. Regenerate after moving or changing Xcode.

## Inspect and maintain

```sh
xcas status
xcas stats
xcas cache size
xcas cache clean
xcas cache clean --build 27A9275 --yes
xcas cache prune
```

The default store is `~/Library/Caches/xcas/<Xcode build ID>/CAS`. Set `XCAS_HOME` to a dedicated absolute local directory to change the parent. Use separate stores for different trust boundaries. History stores timing, Xcode build ID, exit status, cache counts, tool family and a SHA-256 digest of the mapping root. It excludes arguments, paths and build logs.

`clean` targets the selected Xcode build by default. `prune` targets every other build ID. Both preview unless given `--yes`. Stop external users of the cache first, including Xcode and shells using exported settings. The wrapper lock cannot track them. Cleanup leaves build products and history alone.

## Measure

```sh
xcas benchmark -- xcodebuild -scheme App -destination 'platform=macOS' build
xcas benchmark --ci -- flutter build ios --debug --simulator -v
```

Start in a fresh shell without exported xcas settings, `XCODE_XCCONFIG_FILE`, cache or build directory overrides. Use a disposable checkout with trusted, repeatable build scripts. Each command runs three times and stops on failure. The baseline disables caching. The cold and warm runs share a new temporary CAS. Native builds use temporary DerivedData. Flutter respecifies OBJROOT and SYMROOT for temporary intermediates but still writes normal Flutter products. Xcode SDK modules, package downloads and Dart outputs may already be warm. Task counts can differ. Compare repeated timings alongside the counts. A high hit rate does not measure end-to-end speedup.

## Test

```sh
swift test
bash scripts/cli-smoke.sh
python3 scripts/reports-smoke.py
bash scripts/ide-smoke.sh
bash scripts/native-smoke.sh
bash scripts/flutter-smoke.sh
```

The scripts expect a debug build or an absolute `XCAS_BIN`. The native check builds and executes a Swift/C package in two paths and tests concurrent builds on Xcode 27. The Flutter check needs a provisioned Flutter SDK with offline dependencies and iOS artifacts. It creates a temporary app, runs simulator builds and archives without signing. No uploads are performed.

See [design](docs/design.md) and [terminology](GLOSSARY.md).
