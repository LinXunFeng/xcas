# CLI reference

[简体中文](cli-zh.md) · [Usage guides](README.md)

## Output language

xcas uses Simplified Chinese when the first preferred language in macOS is Chinese and English otherwise. Set `XCAS_LANG=zh` or `XCAS_LANG=en` to override it. Other values follow the system preference.

```sh
XCAS_LANG=zh xcas -h
XCAS_LANG=en xcas stats
```

This changes help, diagnostics and human-readable reports. Child output, shell exports, generated settings and JSON (including error messages) stay unchanged. Use `--json` for scripts or pin `XCAS_LANG=en` when matching English text.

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

## Project settings

Place an optional `.xcas.json` in the project. The nearest file wins. A relative `root` starts at the file’s directory and must contain the launch directory. Explicit CLI options override file defaults, then automatic discovery applies. Set `enabled` to false to forward builds without injection. This leaves existing environment variables intact, suppresses exports and disables init and benchmark. Unknown fields fail validation. Interactive Flutter runs fall back to direct execution.

```json
{"enabled": true, "root": ".", "ci": false, "diagnostics": false, "pubPreflight": true}
```

## Pub preflight

When you run an Apple build or `flutter run` through xcas, a newly checked-out package can trigger repeated dependency resolution during asset conversion. By default xcas checks the app and its Pub workspace before launch. It also checks once before a Flutter benchmark. This works with Flutter, FVM and the VS Code wrapper. Android Studio’s environment-only configuration does not run xcas at launch.

If a manifest or override is newer than `pubspec.lock`, or the lockfile is newer than `.dart_tool/package_config.json`, xcas runs `flutter pub get --offline --enforce-lockfile` with the selected SDK. Pub may regenerate project metadata. After successful validation with unchanged inputs, xcas advances only the stale timestamps. If validation fails, the original command still runs with its normal dependency policy.

Healthy or missing metadata requires no extra Pub command. Run `xcas exec --dry-run -- flutter build ios` to check for a warning on stderr. Previews and `--no-pub` never initiate a repair. Set `"pubPreflight": false` to disable the check. Build timings exclude preflight.

## Build reports

```sh
xcas config --json
xcas status --json
xcas cache size --json
xcas stats --json --current-project --limit 10
xcas stats --json --build 27A9275
```

Each JSON response contains `schemaVersion: 1`, `command` and either `data` or `error`. Also supported on doctor, cache clean/prune and benchmark. Place the flag before the benchmark separator. Benchmark logs go to stderr. A failing build returns its exit code and completed runs. Leave the flag off for human output.

`stats` automatically imports completed Xcode builds from `.xcactivitylog` files under `~/Library/Developer/Xcode/DerivedData` when the CAS path matches `<Xcode build ID>/CAS` in the active xcas store. Custom DerivedData locations and missing or unrecognized logs are skipped. Only sanitized records are saved, keyed by log ID.

Imported durations cover the Xcode build. Status 0 means success or warnings and 1 means an error. When exactly one command for the same project and Xcode build ID spans the build, its duration and exit status take precedence. Only missing metrics are filled in. Builds without summaries contribute no lookups. Hits describe reuse in this cache and cannot quantify additional time saved.

Stats cover all matching recorded builds, including failures. The default limit of 20 only caps recent rows. Use 0 for totals only. `hitRate` is hits divided by observed lookups (0–1), omitted when unknown. Dates use ISO 8601, durations use seconds and cache sizes use allocated bytes rounded to KiB. `skipped` counts unreadable files before filtering. Older records lack a project ID and are excluded by `--current-project`. Changing the mapping root changes the ID.

Swift clients can depend on the `XcasCore` library product. Use `Project(directory:)` for effective settings, `History(base:)` for statistics and `Store(base:toolchain:).manage(.size)` for cache inventory. Run filesystem and toolchain queries off the main thread.

## Cache management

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

## Benchmark

```sh
xcas benchmark -- xcodebuild -scheme App -destination 'platform=macOS' build
xcas benchmark --ci -- flutter build ios --debug --simulator -v
```

Start in a fresh shell without exported xcas settings, `XCODE_XCCONFIG_FILE`, cache or build directory overrides. Use a disposable checkout with trusted, repeatable build scripts. Each command runs three times and stops on failure. The baseline disables caching. The cold and warm runs share a new temporary CAS. Native builds use temporary DerivedData. Flutter respecifies OBJROOT and SYMROOT for temporary intermediates but still writes normal Flutter products. Xcode SDK modules, package downloads and Dart outputs may already be warm. Task counts can differ. Compare repeated timings alongside the counts. A high hit rate does not measure end-to-end speedup.
