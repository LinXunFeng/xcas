# xcas

[简体中文](README-zh.md) · [Design](docs/design.md) · [Glossary](GLOSSARY.md)

xcas shares Xcode’s compilation cache across checkouts and CI jobs on one Mac. Xcode can reuse eligible Swift and C-family compilation results. Dart AOT, linking and signing still run when needed.

## Why use xcas?

- **Compile less on repeat builds.** After a branch switch, fresh checkout or CI retry, Xcode can reuse results when the Xcode build and compiler inputs match. Each job keeps its own DerivedData.
- **Keep your build commands.** Prefix an existing `xcodebuild`, Flutter or FVM command with `xcas exec --` to try caching without editing project files.
- **Measure the benefit.** See durations and reported cache hits with `xcas stats`. Use [benchmark](docs/usage/cli.md#benchmark) to compare elapsed times for the same build. Hit rate alone cannot tell you how much time you saved.

## Install

Requires macOS 13 or later and a full installation of Xcode 26 or later. Path mapping requires Xcode 27 or later. There are no third-party dependencies.

Homebrew and the shell installer use the same [release archive](https://github.com/LinXunFeng/xcas/releases/latest) for Apple Silicon and Intel. Both verify its SHA-256 checksum.

### Homebrew

```sh
brew install LinXunFeng/tap/xcas
```

### curl

The script installs xcas into `~/.local/bin`. Add this directory to your PATH.

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
```

### Build from source

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
```

Check the installed version and environment.

```sh
xcas --version
xcas doctor
```

## Usage

- [Usage guide](docs/usage/README.md) · Setup checks and common commands
- [Xcode and xcodebuild](docs/usage/xcode.md) · Local builds and CI archives
- [Flutter and FVM](docs/usage/flutter.md) · VS Code, Android Studio, terminal and CI builds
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

</details>
