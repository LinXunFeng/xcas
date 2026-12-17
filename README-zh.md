# xcas

[English](README.md) · [设计约定](docs/design.md) · [术语表](GLOSSARY.md)

xcas 让同一台 Mac 上的不同工作目录和 CI 任务共享 Xcode 编译缓存。Xcode 可复用部分 Swift 和 C 系列语言的编译结果。Dart AOT、链接和签名仍按需执行。

## 安装

需要 macOS 13+ 和完整版 Xcode 26+。Xcode 27 起支持路径映射。无需第三方依赖。

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
```

## 使用

- [使用指南](docs/usage/README-zh.md) · 常用命令和环境检查
- [Xcode 和 xcodebuild](docs/usage/xcode-zh.md) · 本地编译、CI 归档
- [Flutter 和 FVM](docs/usage/flutter-zh.md) · VS Code、Android Studio、终端和 CI 打包
- [命令行参考](docs/usage/cli-zh.md) · 项目配置、构建报告、缓存管理和基准测试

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
