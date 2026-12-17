# xcas

[English](README.md) · [设计约定](docs/design.md) · [术语表](GLOSSARY.md)

xcas 让同一台 Mac 上的不同工作目录和 CI 任务共享 Xcode 编译缓存。Xcode 可复用部分 Swift 和 C 系列语言的编译结果。Dart AOT、链接和签名仍按需执行。

## 为什么用 xcas

- **减少重复编译**。切换分支、换工作目录或重新跑 CI 时，如果 Xcode 版本和编译输入匹配，Xcode 可直接复用已有结果。每个任务仍使用独立的 DerivedData。
- **沿用现有构建命令**。在 `xcodebuild`、Flutter 或 FVM 命令前加 `xcas exec --` 即可试用，无需修改项目配置。
- **验证实际收益**。用 `xcas stats` 查看耗时和已报告的缓存命中，用 [benchmark](docs/usage/cli-zh.md#基准测试) 对比同一构建的耗时。命中率不能直接换算成节省的时间。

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
