# xcas

[简体中文](README-zh.md) · [Design](docs/design.md) · [Glossary](GLOSSARY.md)

xcas caches Xcode and Gradle build results for native and Flutter projects targeting iOS, macOS, and Android.

- **Local cache** · Xcode can reuse compilation results on the same Mac after you switch branches, create a Git worktree, or clear DerivedData.
- **[Remote cache](docs/usage/remote.md)** · Host a cache server on macOS or Linux to share Xcode compilation results or Gradle task outputs across developer machines and CI.

## Build benchmarks

| Project | Optimization | First build in a new worktree | Time saved |
| --- | --- | ---: | ---: |
| Flutter iOS · Large app | Enable [Pub preflight](docs/usage/flutter.md#pub-preflight) with a shared cache | 10 min 33 s → 4 min 7 s | **60.9%** |

<details>
<summary>Test conditions and additional results</summary>

- **Flutter** · Unsigned Debug builds for iOS devices. Both runs reused Xcode’s cache. Switching from `--no-pub` to default preflight reduced full build time from 632.79 s to 247.25 s, including a drop from 469.72 s to 94.70 s in the Flutter script. These single runs used different app revisions and exclude preflight time.
- **Cache reuse alone** · At the same commit, the full Flutter build (`--no-pub`) took 4.5% less time. Building CocoaPods dependencies alone took 37.9% less time.

Tested on an Apple M1 Max with macOS 26.6, Xcode 27.1 and Flutter 3.44.9.

</details>

## Install

The CLI requires macOS 13+. Apple builds require full Xcode 26+, path mapping requires Xcode 27+ and the remote proxy requires macOS 15+. Gradle builds do not require Xcode.

### Homebrew (macOS)

```sh
brew install LinXunFeng/tap/xcas
```

### curl

The installer sets up the full toolchain on macOS and only `xcas-server` on [Linux](docs/usage/remote.md#linux).

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
```

<details>
<summary>Build from source on macOS</summary>

These commands install only the local CLI. See [remote caching](docs/usage/remote.md) to build the server and proxy.

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas --version
xcas doctor
```

</details>

### Update on macOS

```sh
xcas update --check
xcas update
```

`xcas update` is available from [v0.5.0](docs/releases/v0.5.0.md). Use `--check` to check without installing. For earlier versions, upgrade through the original installer. Rebuild source installs manually.

## Usage

- [Usage guide](docs/usage/README.md) · Setup checks and common commands
- [Xcode and xcodebuild](docs/usage/xcode.md) · Local builds and CI archives
- [Flutter and FVM](docs/usage/flutter.md) · VS Code, Android Studio, terminal and CI builds
- [Remote cache](docs/usage/remote.md) · Self-host Gradle Build Cache and Xcode CAS with one workspace-wide `.xcas.yaml`
- [CLI reference](docs/usage/cli.md) · Project settings, reports, cache management and benchmarks
- [Release guide](docs/releasing.md) · GitHub Actions, version tags and Homebrew

<details>
<summary>Run tests</summary>

```sh
swift test
bash scripts/cli-smoke.sh
python3 scripts/reports-smoke.py
bash scripts/ide-smoke.sh
bash scripts/native-smoke.sh
bash scripts/flutter-smoke.sh
```

The scripts expect a debug build or an absolute `XCAS_BIN`. The native check builds and executes a Swift/C package in two paths and tests concurrent builds on Xcode 27. The Flutter check needs a provisioned Flutter SDK with offline dependencies and iOS artifacts. It creates a temporary app, runs simulator builds and archives without signing. No uploads are performed.

For an optional local sharing check with Xcode 27 and Python 3, run `python3 scripts/remote-smoke/run.py`. It builds a separate Swift gRPC proxy and tests a cold build, reuse across directories and invalidation after a source change over a local Unix socket. The first build downloads Swift dependencies. The proxy keeps the cache in memory and exits when the test ends.

</details>
