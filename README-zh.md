# xcas

[English](README.md) · [设计约定](docs/design.md) · [术语表](GLOSSARY.md)

xcas 为原生和 Flutter 项目提供 Xcode 与 Gradle 构建缓存，支持 iOS、macOS 和 Android。

- **本机缓存** · 切换分支、新建 Git worktree 或清理 DerivedData 后，Xcode 仍可复用同一台 Mac 上的编译结果。
- **[远程缓存](docs/usage/remote-zh.md)** · 在 macOS 或 Linux 上自托管缓存服务，让开发机和 CI 共享 Xcode 编译结果或 Gradle 任务输出。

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

CLI 需要 macOS 13+。Apple 构建需要完整版 Xcode 26+，Xcode 27 起支持路径映射，远程代理需要 macOS 15+。Gradle 构建不需要 Xcode。

### Homebrew（macOS）

```sh
brew install LinXunFeng/tap/xcas
```

### curl

macOS 安装完整工具链，[Linux](docs/usage/remote-zh.md#linux) 仅安装 `xcas-server`。

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
```

<details class="orca-details">
<summary>在 macOS 上从源码构建</summary>

以下命令仅安装本地 CLI。构建服务端和代理请参阅[远程缓存指南](docs/usage/remote-zh.md)。

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas --version
xcas doctor
```

</details>

### 在 macOS 上升级

```sh
xcas update --check
xcas update
```

`xcas update` 从 [v0.5.0](docs/releases/v0.5.0.md) 起可用。加 `--check` 仅检查更新。更早版本请按原安装方式升级，源码安装请重新构建。

## 使用

- [使用指南](docs/usage/README-zh.md) · 常用命令和环境检查
- [Xcode 和 xcodebuild](docs/usage/xcode-zh.md) · 本地编译、CI 归档
- [Flutter 和 FVM](docs/usage/flutter-zh.md) · VS Code、Android Studio、终端和 CI 打包
- [远程缓存](docs/usage/remote-zh.md) · 自托管 Gradle Build Cache 和 Xcode CAS，多个仓库共用一份工作区 `.xcas.yaml`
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

可选的本机共享测试使用 Xcode 27 和 Python 3。运行 `python3 scripts/remote-smoke/run.py` 会单独构建 Swift gRPC 代理，通过本机 Unix 套接字验证冷构建、跨目录复用和源码修改后的缓存失效。首次构建需要下载 Swift 依赖。代理只在内存中保存缓存，随测试结束退出。

</details>
