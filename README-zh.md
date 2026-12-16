# xcas

[English](README.md)

让同一台 Mac 上的多个工作目录和 CI 任务共享 Xcode 编译缓存。支持 xcodebuild、Flutter 和 FVM。常规构建无需改工程文件。Xcode 决定哪些 Swift 和 C 系列编译任务可以复用。Dart AOT、链接、签名、导出和上传仍需执行。

## 安装

选择完整的 Xcode。Xcode 26 支持编译缓存，Xcode 27 起额外启用路径映射。Swift 包的最低部署目标为 macOS 13，无第三方依赖。

```sh
swift build -c release
mkdir -p "$HOME/.local/bin"
install -m 755 .build/release/xcas "$HOME/.local/bin/"
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
```

## 日常构建

把 xcas 选项放在 `--` 前，后面接可执行文件和参数。一般工具（如 `react-native`）直接透传，不探测 Xcode，也不自动加速原生构建。IDE 也可用 `XCAS_PASSTHROUGH` 指定 `PATH` 中的命令名或可执行文件路径。仅在本次启动中设置，值不含参数。

```sh
xcas exec -- flutter run
xcas exec -- fvm flutter build ios --simulator --debug -v
xcas exec --ci -- fvm spawn 3.44.9 build ipa --release
xcas exec --diagnostics -- xcodebuild -workspace App.xcworkspace -scheme App build
xcas exec --root ../.. --dry-run -- flutter build ios
xcas exec -- react-native run-ios
```

- 默认依次查找包含当前目录的 Jenkins `WORKSPACE`、带 melos.yaml 或 Dart workspace 声明的上级目录、最近的 Git 工作目录、当前目录。用 `--root` 手动指定各份代码相对布局一致的根目录。映射根路径不支持等号、美元符号和换行。
- 保留 Xcode 按工作区隔离 DerivedData 的默认设置。也可以在指定 scheme 时，为每个工作目录传不同的 `-derivedDataPath`。并发任务各用一份代码，独立维护 Flutter 构建目录、Pods 和生成文件。
- `--ci` 关闭索引，`--diagnostics` 开启缓存诊断，`--dry-run` 只预览配置。常规构建优先保留已有的 xcodebuild 参数和 Flutter 环境变量。
- 交互式 Flutter 命令直接接管终端。原生命令和启用缓存的 Flutter 构建会实时转发输出，在标准错误中报告耗时、退出码和观测到的命中数。Flutter 可用 `-v` 显示 Xcode 汇总。日志缺失时显示 `cache n/a`。详细日志可能包含敏感构建配置，请控制 CI 日志的访问权限。

## 项目默认值与结构化报告

可以在项目中添加 `.xcas.json`。从启动目录向上查找，只读取最近一份。相对 `root` 以配置文件所在目录为基准，必须包含启动目录。命令行选项优先，其次是文件配置，最后自动推断。将 `enabled` 设为 false 会直接透传构建，保留原环境变量，停止导出设置并禁用 init 和 benchmark。未知字段会报错，交互式 Flutter 启动会回退到直接运行。

```json
{"enabled": true, "root": ".", "ci": false, "diagnostics": false}
```

```sh
xcas config --json
xcas status --json
xcas cache size --json
xcas stats --json --current-project --limit 10
xcas stats --json --build 27A9275
```

JSON 响应包含 `schemaVersion: 1`、`command` 和 `data` 或 `error`。doctor、cache clean/prune 和 benchmark 也支持该选项。benchmark 的选项放在分隔符前，日志走标准错误，构建失败仍返回已执行轮次和实际退出码。省略该选项可查看文本输出。

统计包括所有匹配的成功和失败构建，默认只展示最近 20 条明细。用 `--limit 0` 仅查看汇总。`hitRate` 为总命中数除以总查询数，取值 0 到 1，缺少观测时省略。日期采用 ISO 8601，耗时单位为秒，缓存占用按 KiB 计量后换算为字节。`skipped` 统计筛选前无法读取的文件数。旧记录没有项目标识，使用 `--current-project` 时会排除。改变映射根目录会改变项目标识。

Swift 客户端可直接依赖 `XcasCore`。用 `Project(directory:)` 解析项目配置、`History(base:)` 读取统计、`Store(base:toolchain:).manage(.size)` 查询缓存。在主线程之外执行文件和工具链查询。

## VS Code

安装后，在已有的 Dart 启动配置中添加 `customTool`，将 `XCAS_PASSTHROUGH` 合并到 `env`，保留原来的 `cwd`、`args` 和 `toolArgs`。例如在 Flutter 应用根目录打开项目时可以使用下面的配置。

```json
{
  "name": "Flutter (xcas)",
  "type": "dart",
  "request": "launch",
  "customTool": "${env:HOME}/.local/bin/xcas",
  "env": { "XCAS_PASSTHROUGH": "flutter" }
}
```

选择设备后按 F5，同一份配置可切换平台。保留默认的 `customToolReplacesArgs`。包装器优先使用调试适配器提供的 `FLUTTER_ROOT/bin/flutter`，缺少该变量时从 PATH 查找 Flutter。

- Android 和 Web 目标直接启动 Flutter，跳过 Xcode 和缓存初始化。设备 ID 不明确时最多等待 600 毫秒查询 `adb devices`，按已连接设备的完整 ID 匹配。不会执行 `flutter devices`。可通过 ANDROID_HOME 或 ANDROID_SDK_ROOT 指定 SDK。
- iOS、macOS 和未识别的目标会尝试启用缓存。未指定设备、使用 ID 前缀或 ADB 不可用时，Android 也可能进入此分支。Flutter 仅在 Apple 构建中使用这些参数。若 Xcode 探测或缓存初始化失败，仍按原参数启动。Flutter 自身报错不会触发重试。
- 调试会话由 Flutter 直接接管，不写 xcas 构建历史。热重载仍由 Flutter 处理。

## Jenkins 与 Xcode

建议直接包装构建命令。已有 Flutter 脚本也可以在独立的 Job Shell 中先加载变量。切换工作目录或 Xcode 版本后重新生成。

```sh
exports="$(xcas env --flutter --ci)" || exit 1
eval "$exports"
flutter build ipa --release
```

在本地 xcconfig 旁执行 `xcas init`，再向本地配置添加 `#include? "Xcas.xcconfig"`。生成文件包含本机路径，请勿提交。只有使用该配置的 Target 会继承设置。移除引用后，在同一目录执行 `xcas rollback` 可删除未被编辑的生成文件。目录或 Xcode 版本变化后需重新生成。

## 查看与清理

```sh
xcas status
xcas stats
xcas cache size
xcas cache clean
xcas cache clean --build 27A9275 --yes
xcas cache prune
```

默认存储路径为 `~/Library/Caches/xcas/<Xcode 构建编号>/CAS`。可用 `XCAS_HOME` 指定专用本地绝对目录。不同信任级别的项目应使用不同缓存。历史记录包含时间、耗时、Xcode 构建编号、退出码、命中统计、工具类型和映射根目录的 SHA-256 摘要，不保存命令参数、路径原文或日志。

`clean` 默认针对当前 Xcode 构建编号，`prune` 针对其余所有编号。两者默认只预览，加 `--yes` 才会删除。先停止直接使用缓存的 Xcode 和已导入变量的外部脚本，工具的锁无法跟踪这些进程。清理保留构建产物和历史记录。

## 测量收益

```sh
xcas benchmark -- xcodebuild -scheme App -destination 'platform=macOS' build
xcas benchmark --ci -- flutter build ios --debug --simulator -v
```

请从未加载 xcas 环境变量的 Shell 启动，移除 `XCODE_XCCONFIG_FILE` 和自定义缓存或构建目录参数。使用独立的测试工作目录，确保构建脚本可信且适合重复跑。工具连续执行三轮，遇到失败即停止。第一轮关闭 CAS，后两轮使用同一个新建的临时 CAS。原生构建使用临时 DerivedData。Flutter 通过 OBJROOT 和 SYMROOT 隔离中间产物，仍会写入常规 Flutter 构建产物。SDK 模块、依赖下载和 Dart 产物可能已预热，各轮任务数也可能不同。请结合多轮耗时与任务数评估收益，命中率不能直接换算成整体加速比例。

## 测试

```sh
swift test
bash scripts/cli-smoke.sh
python3 scripts/reports-smoke.py
bash scripts/ide-smoke.sh
bash scripts/native-smoke.sh
bash scripts/flutter-smoke.sh
```

脚本默认使用 Debug 版本，也可用 `XCAS_BIN` 指定可执行文件的绝对路径。原生测试在 Xcode 27 下跨目录编译并运行 Swift/C 示例，同时验证并发构建。Flutter 测试需要提前准备好 SDK、离线依赖和 iOS 构建产物。脚本创建临时工程，验证模拟器构建与未签名归档，不上传。

另见[设计约定](docs/design.md)和[术语表](GLOSSARY.md)。
