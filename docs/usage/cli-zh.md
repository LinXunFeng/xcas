# 命令行参考

[English](cli.md) · [使用指南](README-zh.md)

## 输出语言

macOS 首选语言为中文时，xcas 显示简体中文，其他语言显示英文。可用 `XCAS_LANG=zh` 或 `XCAS_LANG=en` 指定语言。其他值跟随系统。

```sh
XCAS_LANG=zh xcas -h
XCAS_LANG=en xcas stats
```

语言设置只影响帮助、提示、报错和供人阅读的报告。子命令输出、Shell 导出、生成的配置和 JSON（含错误消息）保持不变。脚本优先使用 `--json`，需要匹配英文提示时可指定 `XCAS_LANG=en`。

## 构建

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

## 项目配置

可以在项目中添加 `.xcas.json`。从启动目录向上查找，只读取最近一份。相对 `root` 以配置文件所在目录为基准，必须包含启动目录。命令行选项优先，其次是文件配置，最后自动推断。将 `enabled` 设为 false 会直接透传构建，保留原环境变量，停止导出设置并禁用 init 和 benchmark。未知字段会报错，交互式 Flutter 启动会回退到直接运行。

```json
{"enabled": true, "root": ".", "ci": false, "diagnostics": false, "pubPreflight": true}
```

## Pub 预检

新检出的包可能导致 Flutter 在转换资源时反复解析依赖。通过 xcas 执行 Apple 平台的 Flutter 构建或启动时，默认检查应用及其 Pub 工作区。Flutter 基准测试在三轮构建前检查一次。支持 Flutter、FVM 和 VS Code 包装入口。Android Studio 仅注入环境变量，启动时不执行 xcas。

如果 `pubspec.yaml` 或 `pubspec_overrides.yaml` 比 `pubspec.lock` 新，或锁文件比 `.dart_tool/package_config.json` 新，xcas 会用当前选定的 SDK 执行 `flutter pub get --offline --enforce-lockfile`。Pub 可能重新生成项目元数据。验证成功且输入未变时，xcas 只更新仍然过期的时间戳。验证失败时，原命令仍按自身的依赖策略执行。

元数据正常或缺失时不会额外运行 Pub。用 `xcas exec --dry-run -- flutter build ios` 可在标准错误中查看提示。预览和 `--no-pub` 只检测，不修复。设置 `"pubPreflight": false` 可关闭检查。构建耗时不含预检。

## 构建报告

```sh
xcas config --json
xcas status --json
xcas cache size --json
xcas stats --json --current-project --limit 10
xcas stats --json --build 27A9275
```

JSON 响应包含 `schemaVersion: 1`、`command` 和 `data` 或 `error`。doctor、cache clean/prune 和 benchmark 也支持该选项。benchmark 的选项放在分隔符前，日志走标准错误，构建失败仍返回已执行轮次和实际退出码。省略该选项可查看文本输出。

`stats` 自动读取 `~/Library/Developer/Xcode/DerivedData` 下已完成的 Xcode 构建日志（`.xcactivitylog`），仅导入使用当前 xcas 存储目录下 `<Xcode 构建编号>/CAS` 的构建。自定义 DerivedData 路径、缺失或无法识别的日志不在导入范围内。首次读取后只保存脱敏的构建记录，按日志 ID 去重。

导入的耗时只覆盖 Xcode 构建，状态 0 表示成功或有警告，1 表示错误。同一项目和 Xcode 版本下，如果只有一条命令记录的执行时间包含该构建，则保留命令的耗时和退出码，只补缺失的统计。没有汇总的构建不参与命中率计算。命中率反映该缓存目录的使用情况，无法据此推算额外节省的时间。

统计包括所有匹配的成功和失败构建，默认只展示最近 20 条明细。用 `--limit 0` 仅查看汇总。`hitRate` 为总命中数除以总查询数，取值 0 到 1，缺少观测时省略。日期采用 ISO 8601，耗时单位为秒，缓存占用按 KiB 计量后换算为字节。`skipped` 统计筛选前无法读取的文件数。旧记录没有项目标识，使用 `--current-project` 时会排除。改变映射根目录会改变项目标识。

Swift 客户端可直接依赖 `XcasCore`。用 `Project(directory:)` 解析项目配置、`History(base:)` 读取统计、`Store(base:toolchain:).manage(.size)` 查询缓存。在主线程之外执行文件和工具链查询。

## 缓存管理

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

## 基准测试

```sh
xcas benchmark -- xcodebuild -scheme App -destination 'platform=macOS' build
xcas benchmark --ci -- flutter build ios --debug --simulator -v
```

请从未加载 xcas 环境变量的 Shell 启动，移除 `XCODE_XCCONFIG_FILE` 和自定义缓存或构建目录参数。使用独立的测试工作目录，确保构建脚本可信且适合重复跑。工具连续执行三轮，遇到失败即停止。第一轮关闭 CAS，后两轮使用同一个新建的临时 CAS。原生构建使用临时 DerivedData。Flutter 通过 OBJROOT 和 SYMROOT 隔离中间产物，仍会写入常规 Flutter 构建产物。SDK 模块、依赖下载和 Dart 产物可能已预热，各轮任务数也可能不同。请结合多轮耗时与任务数评估收益，命中率不能直接换算成整体加速比例。
