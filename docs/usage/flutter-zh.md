# Flutter 和 FVM

[English](flutter.md) · [使用指南](README-zh.md)

## IDE 调试

1. 在包含 `pubspec.yaml` 的应用目录运行 `xcas flutter init`。
2. 用 IDE 打开该目录，选择 **Flutter (xcas)**。
3. 选择设备，在 VS Code 按 **F5**，或在 Android Studio 点击 **Run** / **Debug**。

| 用法 | 命令 |
| --- | --- |
| 配置两个 IDE | `xcas flutter init` |
| 只配置 VS Code | `xcas flutter init --vscode` |
| 只配置 Android Studio | `xcas flutter init --android-studio` |
| 移除自动生成的配置 | `xcas flutter rollback` |

- **VS Code** 在 `.vscode/launch.json` 中新增一项，使用当前 xcas 路径。
- **Android Studio** 在 `.run/Flutter_xcas.run.xml` 中保存本机缓存设置，入口为 `lib/main.dart`。只加速 iOS 和 macOS 原生编译。
- **更新** 移动项目、更换 Xcode 或 xcas 安装路径后，重新运行初始化命令。请勿提交本机路径。
- **保留自定义配置** 在生成区域外添加配置。遇到同名项或生成内容被修改时，xcas 会停止覆盖。手动添加的配置需自行移除。

<details>
<summary>手动配置 VS Code</summary>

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

- Android 和 Web 跳过 Xcode。配置[远程缓存](remote-zh.md)后，xcas 会为明确识别的 Android 设备自动接入 Gradle，准备失败仍启动 Flutter。设备 ID 不明确时最多等待 600 毫秒查询 `adb devices`，按已连接设备的完整 ID 匹配。不会执行 `flutter devices`。可通过 ANDROID_HOME 或 ANDROID_SDK_ROOT 指定 SDK。
- iOS、macOS 和未识别的目标会尝试启用缓存。未指定设备、使用 ID 前缀或 ADB 不可用时，Android 也可能进入此分支。Flutter 仅在 Apple 构建中使用这些参数。若 Xcode 探测或缓存初始化失败，仍按原参数启动。Flutter 自身报错不会触发重试。
- Flutter 接管调试和热重载。原生构建完成后，运行 `xcas stats --current-project` 查看 Xcode 的缓存统计。

</details>

<details>
<summary>手动配置 Android Studio</summary>

1. 在 Flutter 应用目录运行以下命令，将全部变量复制到剪贴板。

   ```sh
   xcas exec --dry-run -- flutter run | pbcopy
   ```

2. 打开 **Run → Edit Configurations**，复制现有的 **Flutter** 配置，命名为 `Flutter (xcas)`。
3. 点击 **Environment variables** 旁的 **…**，在变量表中点击 **Paste**，再点 **OK**。
4. 保存配置，选择 iOS 模拟器或 macOS，点击 **Run** 或 **Debug**。

> 变量里有本机路径，请勿提交。移动项目或切换 Xcode 后，重新生成并更新变量。可用 `xcas stats --current-project` 导入构建记录。

</details>

## 终端

进入 Flutter 应用目录，在原命令前加 `xcas exec --`。

| 目标 | 命令 |
| --- | --- |
| 运行 | `xcas exec -- flutter run` |
| 用 FVM 运行 | `xcas exec -- fvm flutter run` |
| 构建 iOS 模拟器版本 | `xcas exec -- flutter build ios --simulator --debug` |
| 用 FVM 构建 macOS 版本 | `xcas exec -- fvm flutter build macos --release` |

- **查看命中次数**：运行 `xcas stats --current-project`，无需加 `-v`。只触发 Dart 热重载不会产生新的 Xcode 构建。
- **多包仓库**：xcas 会查找 `melos.yaml` 或 Dart workspace。若应用在 `apps/mobile`，可用以下命令指定仓库根目录并预览配置。去掉 `--dry-run` 即可构建。

```sh
xcas exec --root ../.. --dry-run -- flutter build ios
```

## Pub 预检

新检出的包可能导致 Flutter 在转换资源时反复解析依赖。通过 xcas 执行 Apple 平台的 Flutter 构建或启动时，默认检查应用及其 Pub 工作区。Flutter 基准测试在三轮构建前检查一次。支持 Flutter、FVM 和 VS Code 包装入口。Android Studio 仅注入环境变量，启动时不执行 xcas。

如果 `pubspec.yaml` 或 `pubspec_overrides.yaml` 比 `pubspec.lock` 新，或锁文件比 `.dart_tool/package_config.json` 新，xcas 会用当前选定的 SDK 执行 `flutter pub get --offline --enforce-lockfile`。Pub 可能重新生成项目元数据。验证成功且输入未变时，xcas 只更新仍然过期的时间戳。验证失败时，原命令仍按自身的依赖策略执行。

元数据正常或缺失时不会额外运行 Pub。用 `xcas exec --dry-run -- flutter build ios` 可在标准错误中查看提示。预览和 `--no-pub` 只检测，不修复。设置 `pubPreflight: false` 可关闭检查。构建耗时不含预检。

## CI 和 Jenkins

### 能改构建命令时，直接用 exec

在应用目录任选一种方式。`--ci` 会关闭索引。

| SDK | 命令 |
| --- | --- |
| Flutter | `xcas exec --ci -- flutter build ipa --release` |
| FVM | `xcas exec --ci -- fvm flutter build ipa --release` |
| FVM 指定版本 | `xcas exec --ci -- fvm spawn 3.44.9 build ipa --release` |

把 `3.44.9` 换成项目版本。无需添加 `-v`。Flutter 没有输出查询统计时，xcas 从默认 DerivedData 中读取已完成的 Xcode 日志，优先匹配缓存路径和调用 ID。仅当日志缺少调用 ID 时，才按构建时段、缓存路径、映射根目录和当前应用的 `ios/Runner.xcworkspace` 或 `macos/Runner.xcworkspace` 匹配唯一日志。同一范围内并发构建时不做推断。摘要缺失或不完整时，稍后运行 `xcas stats` 可补查。加 `-v` 可查看详细日志，注意限制访问权限。

### 需要保留原脚本时，先加载环境变量

在同一个 Shell 中运行以下命令。第三行可换成原打包脚本。

```sh
exports="$(xcas env --flutter --ci)" || exit 1
eval "$exports"
flutter build ipa --release
```

1. `xcas env` 生成环境变量配置。生成失败时，`exit 1` 终止脚本。
2. `eval` 让设置在当前 Shell 中生效。
3. 原脚本沿用这些设置。切换目录或 Xcode 后，重新执行前两行。

> 仅加载环境变量不会写入 xcas 历史。多个任务同时打包时，参考[跨任务复用缓存](xcode-zh.md#跨任务复用缓存)。
