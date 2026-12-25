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
xcas exec -- fvm flutter build ios --simulator --debug
xcas exec --ci -- fvm spawn 3.44.9 build ipa --release
xcas exec --diagnostics -- xcodebuild -workspace App.xcworkspace -scheme App build
xcas exec --root ../.. --dry-run -- flutter build ios
xcas exec -- react-native run-ios
```

- 默认依次查找包含当前目录的 Jenkins `WORKSPACE`、带 melos.yaml 或 Dart workspace 声明的上级目录、最近的 Git 工作目录、当前目录。用 `--root` 手动指定各份代码相对布局一致的根目录。映射根路径不支持等号、美元符号和换行。
- 保留 Xcode 按工作区隔离 DerivedData 的默认设置。也可以在指定 scheme 时，为每个工作目录传不同的 `-derivedDataPath`。并发任务各用一份代码，独立维护 Flutter 构建目录、Pods 和生成文件。
- `--ci` 关闭索引，`--diagnostics` 开启缓存诊断，`--dry-run` 只预览配置。常规构建优先保留已有的 xcodebuild 参数和 Flutter 环境变量。
- 交互式 Flutter 命令直接接管终端。原生命令和启用缓存的 Flutter 构建会实时转发输出，在标准错误中报告耗时、退出码和观测到的命中数。Flutter 隐藏汇总时，xcas 会读取默认 DerivedData 中匹配的 Xcode 活动日志。零命中显示为 `0/N`，未观测到查询时显示「无缓存命中数据」。详细日志可能包含敏感构建配置，请控制 CI 日志的访问权限。

## 项目配置

在项目或工作区根目录创建可选的 `.xcas.yaml`。

```yaml
enabled: true
root: .
ci: false
diagnostics: false
pubPreflight: true
```

- xcas 从启动目录向上查找，跨 Git 仓库逐字段合并，包括 `remote` 的子字段。命令行选项和对应环境变量优先，其次是最近声明的值，最后使用默认值。相对 `root` 以声明它的文件所在目录为基准，必须包含启动目录。
- **从 JSON 迁移**时可逐个目录处理。每个目录只读一份文件，优先读取 `.xcas.yaml`，缺少时读取 `.xcas.json`。同目录两份文件不合并。YAML 无效时会报错，即使同目录有可用的 JSON。
- 布尔值使用不带引号的 `true` 或 `false`。未知字段、空值和类型错误会报错。交互式 Flutter 启动在准备失败后直接运行。
- `enabled: false` 透传构建，停止导出设置并禁用 init 和 benchmark。Apple 构建仍会移除远程缓存凭据。`pubPreflight: false` 关闭 [Flutter Pub 预检](flutter-zh.md#pub-预检)。
- 共享缓存可写 `remote: http://192.168.1.100`，更多示例见[远程缓存](remote-zh.md)。不要把令牌写入配置。
- 运行 `xcas config` 检查生效值。`xcas config --json` 继续输出 JSON，`configPath` 是最近一份生效配置的路径。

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

导入的耗时只覆盖 Xcode 构建，状态 0 表示成功或有警告，1 表示错误。按 Xcode 构建编号、调用 ID 和时间范围匹配唯一的命令记录。缺少调用 ID 时，新版 Flutter 构建还需唯一匹配缓存路径、映射根目录和应用工作空间。指定相同 Runner 的原生构建也参与并发检查。双方都没有匹配范围的旧记录沿用项目匹配。带工作空间信息的新日志不能归给缺少该信息的旧 Flutter 命令。保留命令耗时、退出码和已输出的统计，延迟写入的日志只补计一次。没有汇总的构建不参与命中率计算。命中率反映该缓存目录的使用情况，无法据此推算额外节省的时间。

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

默认存储路径为 `~/Library/Caches/xcas/<Xcode 构建编号>/CAS`。可用 `XCAS_HOME` 指定专用本地绝对目录。不同信任级别的项目应使用不同缓存。历史记录包含时间、耗时、Xcode 构建编号、退出码、命中统计、工具类型、可选的调用及日志 UUID 和映射根目录及 Flutter 匹配范围的 SHA-256 摘要，不保存命令参数、路径原文或日志。

`clean` 默认针对当前 Xcode 构建编号，`prune` 针对其余所有编号。两者默认只预览，加 `--yes` 才会删除。先停止直接使用缓存的 Xcode 和已导入变量的外部脚本，工具的锁无法跟踪这些进程。清理保留构建产物和历史记录。

## 基准测试

```sh
xcas benchmark -- xcodebuild -scheme App -destination 'platform=macOS' build
xcas benchmark --ci -- flutter build ios --debug --simulator
```

请从未加载 xcas 环境变量的 Shell 启动，移除 `XCODE_XCCONFIG_FILE` 和自定义缓存或构建目录参数。使用独立的测试工作目录，确保构建脚本可信且适合重复跑。工具连续执行三轮，遇到失败即停止。第一轮关闭 CAS，后两轮使用同一个新建的临时 CAS。原生构建使用临时 DerivedData。Flutter 通过 OBJROOT 和 SYMROOT 隔离中间产物，仍会写入常规 Flutter 构建产物。SDK 模块、依赖下载和 Dart 产物可能已预热，各轮任务数也可能不同。请结合多轮耗时与任务数评估收益，命中率不能直接换算成整体加速比例。
