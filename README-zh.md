# xcas

[English](README.md) · [设计约定](docs/design.md) · [术语表](GLOSSARY.md)

xcas 在同一台 Mac 上共享 Xcode 编译缓存，减少本地开发和 CI 构建中的重复编译。

- **日常开发** · 切回分支、清理构建目录或删除 DerivedData 后，重新构建时仍可复用缓存中的编译结果。
- **新建 Git worktree** · 即使有独立的 DerivedData，首次构建也能复用其他 worktree 的编译结果。

## 构建加速实测

| 项目 | 优化方式 | 新 worktree 首次构建 | 耗时减少 |
| --- | --- | ---: | ---: |
| Flutter iOS · 大型应用 | 复用缓存后再开启 [Pub 预检](docs/usage/flutter-zh.md#pub-预检) | 10 分 33 秒 → 4 分 7 秒 | **60.9%** |

<details open>
<summary>测试条件与更多数据</summary>

- **Flutter** · iOS 真机无签名 Debug 构建。两次均复用 Xcode 缓存，从 `--no-pub` 改为默认预检后，完整构建从 632.79 秒降至 247.25 秒，其中 Flutter 脚本从 469.72 秒降至 94.70 秒。两次为不同代码版本的单次实测，计时不含预检。
- **仅测缓存复用** · 同一提交下，Flutter 完整构建（`--no-pub`）耗时减少 4.5%，单独构建 CocoaPods 依赖减少 37.9%。

测试环境为 Apple M1 Max、macOS 26.6、Xcode 27.1 和 Flutter 3.44.9。

</details>

## 安装

需要 macOS 13+ 和完整版 Xcode 26+。Xcode 27 起支持路径映射。无需第三方依赖。

Homebrew 和安装脚本使用同一个[发布包](https://github.com/LinXunFeng/xcas/releases/latest)，支持 Apple Silicon 和 Intel。两种方式都会校验 SHA-256。

### Homebrew

```sh
brew install LinXunFeng/tap/xcas
```

### curl

脚本将 xcas 安装到 `~/.local/bin`。请将该目录加入 PATH。

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
```

### 从源码构建

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
```

安装后检查版本和环境。

```sh
xcas --version
xcas doctor
```

### 升级

```sh
xcas update --check
xcas update
```

第一条命令只显示当前版本和最新稳定版。第二条升级当前使用的 xcas。Homebrew 安装沿用原来的来源。自有源只刷新 `LinXunFeng/tap`。如果通过官方源 `homebrew/core` 安装，xcas 会向 Homebrew 查询匹配的版本，并保留版本锁定。两种方式均不执行全局 `brew update`。如果配方还在同步，请稍后重试。脚本安装会先校验压缩包的 SHA-256 和新程序的版本，再原子替换旧文件。

旧版没有 `xcas update` 时，先按原安装方式升级一次。

- 自有源执行 `brew upgrade LinXunFeng/tap/xcas`。
- 已通过官方源安装的用户执行 `brew upgrade --formula homebrew/core/xcas`。
- 脚本安装的用户重新执行 curl 安装命令。

源码安装请自行重新构建。如果脚本安装标记丢失，确认要覆盖当前文件后再重新执行 curl 安装命令。

## 使用

- [使用指南](docs/usage/README-zh.md) · 常用命令和环境检查
- [Xcode 和 xcodebuild](docs/usage/xcode-zh.md) · 本地编译、CI 归档
- [Flutter 和 FVM](docs/usage/flutter-zh.md) · VS Code、Android Studio、终端和 CI 打包
- [命令行参考](docs/usage/cli-zh.md) · 项目配置、构建报告、缓存管理和基准测试
- [发布流程](docs/releasing.md) · GitHub Actions、版本标签和 Homebrew

<details>
<summary>运行测试</summary>

```sh
swift test
bash scripts/cli-smoke.sh
python3 scripts/reports-smoke.py
bash scripts/ide-smoke.sh
bash scripts/native-smoke.sh
bash scripts/flutter-smoke.sh
```

脚本默认使用 Debug 版本，也可用 `XCAS_BIN` 指定可执行文件的绝对路径。原生测试在 Xcode 27 下跨目录编译并运行 Swift/C 示例，同时验证并发构建。Flutter 测试需要提前准备好 SDK、离线依赖和 iOS 构建产物。脚本创建临时工程，验证模拟器构建与未签名归档，不上传。

</details>
