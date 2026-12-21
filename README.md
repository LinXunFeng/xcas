# xcas

[简体中文](README-zh.md) · [Design](docs/design.md) · [Glossary](GLOSSARY.md)

xcas shares Xcode’s compilation cache on one Mac to reduce redundant compilation in local development and CI.

- **Everyday development** · Reuse cached compilation results when you switch back to a branch, clean the build folder, or delete DerivedData and rebuild.
- **New Git worktrees** · The first build can reuse results from another worktree, even with separate DerivedData.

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

### Update

```sh
xcas update --check
xcas update
```

The first command shows the installed and latest stable versions without installing anything. The second upgrades the active copy. Homebrew keeps the original installation source. For `LinXunFeng/tap`, xcas refreshes only that tap. For a `homebrew/core` installation, xcas asks Homebrew for the matching version and respects pins. Neither path runs a global `brew update`. If the formula is behind, retry later. Shell installs verify the archive's SHA-256 and the new version before replacing the executable.

If your version lacks `xcas update`, upgrade once through the original installer.

- Custom tap: `brew upgrade LinXunFeng/tap/xcas`
- Homebrew core (if installed from core): `brew upgrade --formula homebrew/core/xcas`
- Shell installer: repeat the curl installation.

Rebuild source installs manually. If the shell install marker is missing, repeat the curl installation only if you intend to replace that copy.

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
