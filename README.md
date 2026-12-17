# xcas

[简体中文](README-zh.md) · [Design](docs/design.md) · [Glossary](GLOSSARY.md)

xcas shares Xcode’s compilation cache across checkouts and CI jobs on one Mac. Xcode can reuse eligible Swift and C-family compilation results. Dart AOT, linking and signing still run when needed.

## Install

Requires macOS 13 or later and a full installation of Xcode 26 or later. Path mapping requires Xcode 27 or later. There are no third-party dependencies.

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
```

## Usage

- [Usage guide](docs/usage/README.md) · Setup checks and common commands
- [Xcode and xcodebuild](docs/usage/xcode.md) · Local builds and CI archives
- [Flutter and FVM](docs/usage/flutter.md) · VS Code, Android Studio, terminal and CI builds
- [CLI reference](docs/usage/cli.md) · Project settings, reports, cache management and benchmarks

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
