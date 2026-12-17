# Xcode 和 xcodebuild

[English](xcode.md) · [使用指南](README-zh.md)

## Xcode

1. 在 **Project → Info → Configurations** 找到 Debug 对应的 `.xcconfig`。没有就新建 `Config/Debug.xcconfig`，并关联到 Debug。
2. 在该文件所在目录运行 `xcas init`，生成 `Xcas.xcconfig`。
3. 在 Debug 配置末尾加一行。Release 也要用缓存时，同样添加。

   ```xcconfig
   #include? "Xcas.xcconfig"
   ```

4. 把 `Xcas.xcconfig` 加到 `.gitignore`。文件里有本机路径。`#include?` 允许同事跳过这份配置。
5. 照常按 **⌘B** 编译或 **⌘R** 运行。

> 使用 CocoaPods 时，保留原有引用，不要改 Pods 生成的文件。配置文件不在同一目录时，调整引用的相对路径。

### 检查和更新配置

在 **Target → Build Settings** 中检查缓存设置。

| 设置 | 预期值 |
| --- | --- |
| `COMPILATION_CACHE_ENABLE_CACHING` | `YES` |
| `COMPILATION_CACHE_CAS_PATH` | `xcas status` 显示的 CAS 路径 |

在 `Xcas.xcconfig` 所在目录操作。

- **移动项目或切换 Xcode**：运行 `xcas rollback && xcas init`。
- **移除配置**：先删除引用，再运行 `xcas rollback`。手动改过的文件会保留。

## xcodebuild

在原命令前加 `xcas exec --`。把示例中的 `App` 换成实际工程名和 Scheme。

```sh
xcas exec -- xcodebuild \
  -project App.xcodeproj -scheme App -configuration Debug \
  -destination 'generic/platform=iOS Simulator' build
```

| 场景 | 改法 |
| --- | --- |
| Workspace | 用 `-workspace App.xcworkspace` 替换 `-project App.xcodeproj` |
| macOS | 改用 `-destination 'platform=macOS'` |
| 只预览配置 | 在 `exec` 后加 `--dry-run` |
| 查看缓存诊断 | 在 `exec` 后加 `--diagnostics` |

## CI 和 Jenkins

1. 在 Jenkins 的 Shell 步骤中，给归档命令加上 `xcas exec --ci --`。`--ci` 会关闭索引。
2. 保留原有签名、导出和上传步骤。其他 CI 环境把 `$WORKSPACE` 换成任务目录。

```sh
set -e
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
xcas exec --ci -- xcodebuild \
  -workspace App.xcworkspace -scheme App -configuration Release \
  -archivePath "$WORKSPACE/build/App.xcarchive" archive
```

### 跨任务复用缓存

- **共享缓存**：同一台 Mac 上保留 `~/Library/Caches/xcas/<Xcode 构建编号>/CAS`。
- **隔离产物**：并发任务各用自己的工作目录、DerivedData、Pods、Flutter 产物和归档路径。
- **隔离缓存**：不同信任级别的项目应分别将 `XCAS_HOME` 设为工作目录外的不同绝对路径。
- **检查路径映射**：Xcode 27 起，用 `xcas status` 对比各任务的映射根目录。默认优先用包含当前目录的 `WORKSPACE`。检出层级不同时，在项目根目录运行 `xcas exec --ci --root . -- xcodebuild …`。
