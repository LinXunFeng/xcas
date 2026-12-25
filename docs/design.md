# Local build contract

- Wrap xcodebuild, Flutter, FVM flutter and FVM spawn. Preserve arguments, output channels, interactive input and exit status. Support CI environment exports and optional Xcode configuration without rewriting existing projects.
- Enable native compilation caching on Xcode 26+. Add project and checkout prefix mappings on 27+. Prefer explicit roots, then a containing Jenkins workspace or Flutter workspace, then the checkout. Preserve explicit build settings and DerivedData choices. Keep indexing unless CI mode is selected.
- Provide doctor, status, cache size, scoped cleanup, history and a three-run benchmark. Report only observed cache diagnostics. Never persist command arguments or build output. Use dedicated benchmark caches and separate intermediates. Do not clean user build products or run publishing commands as a benchmark.
- Verify native cross-directory reuse, Flutter iOS builds, failure handling and concurrent use. A shared remote server and publishing packages are outside this local build contract.

## Passthrough

- Ship one executable. Use `xcas exec [OPTIONS] -- COMMAND [ARGS...]` for explicit execution. Reject implicit shortcuts. Keep existing management commands and benchmark restrictions.
- For IDE launches, `XCAS_PASSTHROUGH` names one executable on PATH or a path. Consume it before parsing any arguments and remove it from the environment. Forward even empty argument lists, help flags and names shared with xcas. Never split a command string.
- Both entries use the same routing. Execute generic commands directly with the original arguments, working directory, streams, PID and exit status. Skip Xcode discovery and cache setup. Only xcodebuild and recognized Flutter/FVM invocations have cache integrations.

## Flutter IDE launch

- Use one Dart Code customTool with the adapter's SDK, unchanged arguments, working directory, machine streams and child exit status. Do not invoke Flutter discovery on launch.
- Route Android and Web directly before Xcode probing, cache path resolution or locking. Resolve opaque connected Android IDs by exact match in ADB. Preserve existing Flutter settings.
- For iOS, macOS and unresolved run targets, try Apple cache setup. If probing, mapping, permissions or locking fail, execute Flutter once without injecting settings. Do not retry a failed Flutter process.

## Mac app preparation

- Publish XcasCore as a SwiftPM library consumed by the standalone CLI. Provide public typed project resolution, settings, cache inventory, safe cleanup and history queries. Keep the library free of terminal output and process-wide state changes.
- Support JSON for doctor, status, config, stats, cache size/clean/prune and benchmark. Return one versioned document on stdout, including errors. Preserve exit codes, human defaults, cleanup previews, shell exports and direct passthrough.
- Aggregate recorded builds including failures, duration, observed builds, hits and lookups. Weight by lookups, keep absent observations distinct from zero hits. Allow history filtering by Xcode build and current project. Limit recent rows separately from totals. Read old records without migration, count malformed files, and keep arguments, output and project paths out of history.
- Resolve project policy in XcasCore for all CLI entry points. In each directory prefer `.xcas.yaml`, falling back to `.xcas.json` only when YAML is absent. Fail on invalid selected files. Merge across Git boundaries, with the nearest declaration winning per field including nested remote options. Support enabled, root relative to the file, ci and diagnostics. Explicit options override file defaults. Provide config inspection without Xcode. Disabled execution forwards without cache preparation. Ignore configuration for generic and web passthrough. Preserve best-effort Flutter launches.
- Keep benchmarks separate from ordinary history. Do not infer savings from hit counts. Building a GUI and changing global IDE or Jenkins settings are outside this change.
- Import completed Xcode build activity logs from standard DerivedData during stats. Require the exact managed CAS path, count only Xcode summary notes, and retain builds without a summary as unobserved. Deduplicate by log ID and supplement matching supervised builds without counting them twice. Preserve filtering, JSON, and interactive launch behavior.

## Flutter build summaries

- Keep Flutter output and arguments unchanged. When a supervised Apple build reports no lookups on its streams, read completed Xcode activity logs from standard DerivedData. Match the cache path and a random invocation ID passed through the environment. Only decompress logs started during the command.
- Keep the optional invocation ID and included log UUIDs in history so concurrent commands sharing a project can be distinguished. If the invocation ID is absent, require a unique untagged Flutter log in the command window, with the same cache, mapped root and exact Runner workspace. Store only a digest of this combination. Disable inference for concurrent commands sharing it. Never fall back from a conflicting ID. Count each build once. When untagged logs could duplicate stream counts in the same scope and time window, keep the stream counts only.

## Flutter IDE configuration

- Run `xcas flutter init` in the app root to create **Flutter (xcas)** for both editors. Select one with `--vscode` or `--android-studio`. Repeating the command refreshes generated settings without adding a second entry.
- VS Code runs the current xcas executable with the debugger's Flutter SDK. Android Studio starts Flutter with the current project's Xcode settings and the default entry point `lib/main.dart`.
- Preserve existing launch configurations, comments and custom arguments. Check both destinations for conflicts before writing. Refuse to replace user files or modified generated content. Keep generated paths local.
- `xcas flutter rollback` removes only managed content, even without Xcode or when caching is disabled. Leave unrelated settings intact. Keep native `xcas init` and `xcas rollback` independent.

## Pub preflight

- Check the current Flutter app and its Pub workspace before cache-enabled Apple builds and runs, including FVM and wrapped IDE launches. Check once before a Flutter benchmark. Do not run Pub for healthy or missing metadata, disabled projects, unrelated commands or explicit opt-outs.
- Detect manifests or overrides newer than the lockfile and a lockfile newer than the Pub-generated package configuration. Preview and `--no-pub` only report the risk. Set `pubPreflight` to false in project policy to skip the check.
- Use the same Flutter executable or FVM selector for one offline, locked dependency check. Only correct stale timestamps after success with unchanged inputs. Preserve the original invocation, stdin, stdout protocol and exit status if verification fails. Keep dependency details out of diagnostics and history.

## Shared remote cache

- Follow ADRs 0009 and 0010. Bundle the HTTP server, Xcode proxy and Gradle script. Use an explicit trusted LAN listener for anonymous read-write sharing. Public mode requires TLS and authentication.
- Accept a URL as shorthand for remote.url. Inherit project and push independently. Use default project, HTTP port 45931 and HTTPS port 443 when omitted. Resolve automatic writes from the server's permissions. Keep secrets out of files, reports and Apple build commands.
- Enable Gradle automatically for configured Android builds. The init script only applies settings that xcas exec already resolved, without reading project files or probing permissions. Preserve explicit opt-outs, existing remotes and unrelated invocations. Keep user-modified init scripts intact.
