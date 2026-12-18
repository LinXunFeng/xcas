func help(for topic: Operation?, language: Language = .current) -> String {
  let overview = language.text(
    """
    Share Xcode's compilation cache across builds on this Mac.

    Usage: xcas <command> [options]
           xcas exec [options] -- <command> [args...]

    Examples:
      xcas doctor
      xcas exec -- xcodebuild -scheme App build
      xcas exec -- flutter run

    Build:
      exec              Run a command with caching for supported builds
      benchmark         Compare uncached, cold and warm builds

    Project setup:
      flutter init      Configure VS Code and Android Studio for Flutter
      flutter rollback  Remove managed Flutter IDE settings
      env --flutter     Print shell exports for Flutter
      init              Generate Xcas.xcconfig for manual inclusion in Xcode
      rollback          Remove an unchanged Xcas.xcconfig

    Inspect:
      doctor            Check Xcode and cache write access
      status            Show Xcode, path mapping and cache usage
      config            Show effective project settings
      stats             Show build history, timings and cache hits

    Cache:
      cache size        Show disk usage by Xcode build ID
      cache clean       Preview removal of the current Xcode build's cache
      cache prune       Preview removal of all other Xcode builds' caches

    Options:
      -h, --help        Show help (try xcas exec --help or xcas cache --help)
      --version         Print the installed version

    Set XCAS_LANG=zh or XCAS_LANG=en to switch languages.
    """,
    """
    在本机的多个构建之间共享 Xcode 编译缓存。

    用法： xcas <命令> [选项]
           xcas exec [选项] -- <命令> [参数...]

    示例：
      xcas doctor
      xcas exec -- xcodebuild -scheme App build
      xcas exec -- flutter run

    构建：
      exec              执行命令，为支持的构建启用缓存
      benchmark         对比无缓存、冷缓存和热缓存的构建耗时

    项目配置：
      flutter init      为 Flutter 配置 VS Code 和 Android Studio
      flutter rollback  移除 xcas 管理的 Flutter IDE 配置
      env --flutter     输出 Flutter 环境变量
      init              生成 Xcas.xcconfig，需手动引入 Xcode 项目
      rollback          移除未修改的 Xcas.xcconfig

    检查与统计：
      doctor            检查 Xcode 和缓存写入权限
      status            查看 Xcode、路径映射和缓存占用
      config            查看当前生效的项目配置
      stats             查看构建记录、耗时和缓存命中率

    缓存管理：
      cache size        按 Xcode 构建标识查看缓存占用
      cache clean       预览清理当前 Xcode 构建版本的缓存
      cache prune       预览清理其他 Xcode 构建版本的缓存

    选项：
      -h, --help        显示帮助，如 xcas exec --help 或 xcas cache --help
      --version         显示版本号

    设置 XCAS_LANG=zh 或 XCAS_LANG=en 可切换语言。
    """)

  let buildOptions = language.text(
    """
      --root DIR       Set the project root for path mapping (Xcode 27+)
      --ci             Disable indexing
      --diagnostics    Request compiler cache remarks
    """,
    """
      --root DIR       设置路径映射的根目录（需要 Xcode 27 或更高版本）
      --ci             禁用索引
      --diagnostics    请求编译器输出缓存诊断信息
    """)

  let pubNote = language.text(
    """
    Flutter Pub preflight checks for stale timestamps. With --no-pub or
    --dry-run, xcas reports stale timestamps without repairing them.
    """,
    """
    Flutter Pub 预检会检查时间戳是否过期。使用 --no-pub 或 --dry-run 时，
    只报告过期的时间戳，不执行修复。
    """)
  switch topic {
  case .exec:
    return language.text(
      """
      Usage: xcas exec [options] -- <command> [args...]

      Place xcas options before -- and the command to run after it.
      Supported tools: xcodebuild, flutter, fvm flutter, fvm spawn VERSION.
      Other commands pass through unchanged.

      Options:
      \(buildOptions)
        --dry-run        Show injected settings without running the command

      Examples:
        xcas exec --diagnostics -- xcodebuild -scheme App build
        xcas exec --dry-run -- flutter build ios
        xcas exec --ci -- fvm flutter build ipa --release

      \(pubNote)
      IDE wrappers can use XCAS_PASSTHROUGH=COMMAND xcas [args...].
      """,
      """
      用法： xcas exec [选项] -- <命令> [参数...]

      在 -- 前填写 xcas 选项，在 -- 后填写要执行的命令。
      支持 xcodebuild、flutter、fvm flutter 和 fvm spawn VERSION。
      其他命令原样执行。

      选项：
      \(buildOptions)
        --dry-run        只显示将注入的设置，不执行命令

      示例：
        xcas exec --diagnostics -- xcodebuild -scheme App build
        xcas exec --dry-run -- flutter build ios
        xcas exec --ci -- fvm flutter build ipa --release

      \(pubNote)
      IDE 可使用 XCAS_PASSTHROUGH=COMMAND xcas [参数...] 转发命令。
      """)
  case .benchmark:
    return language.text(
      """
      Usage: xcas benchmark [options] -- <command> [args...]

      Build once without caching, once with an empty cache and once with
      the populated cache.
      Use an explicit xcodebuild build or flutter build ios command.

      Options:
      \(buildOptions)
        --dry-run        Preview the benchmark without building
        --json           Print the report as JSON

      Examples:
        xcas benchmark -- xcodebuild -scheme App build
        xcas benchmark --ci -- flutter build ios --debug --simulator -v

      \(pubNote)
      """,
      """
      用法： xcas benchmark [选项] -- <命令> [参数...]

      依次执行无缓存、冷缓存和热缓存构建。
      请使用 xcodebuild ... build 或 flutter build ios。

      选项：
      \(buildOptions)
        --dry-run        预览测试计划，不执行构建
        --json           以 JSON 输出报告

      示例：
        xcas benchmark -- xcodebuild -scheme App build
        xcas benchmark --ci -- flutter build ios --debug --simulator -v

      \(pubNote)
      """)
  case .flutter:
    return language.text(
      """
      Usage: xcas flutter init [--vscode | --android-studio]
             xcas flutter rollback

      Run init in the app directory containing pubspec.yaml.
      By default, init configures both VS Code and Android Studio.
      Choose --vscode or --android-studio to configure just one IDE.
      Rollback removes only unchanged settings managed by xcas.
      """,
      """
      用法： xcas flutter init [--vscode | --android-studio]
             xcas flutter rollback

      在包含 pubspec.yaml 的应用目录中运行 init。
      默认同时配置 VS Code 和 Android Studio。
      使用 --vscode 或 --android-studio 可只配置一个 IDE。
      rollback 只移除由 xcas 管理且未经修改的配置。
      """)
  case .env:
    return language.text(
      """
      Usage: xcas env --flutter [options]

      Print Flutter cache settings as shell exports.

      Options:
      \(buildOptions)

      Example:
        eval "$(xcas env --flutter)"
      """,
      """
      用法： xcas env --flutter [选项]

      输出设置 Flutter 缓存环境变量的 Shell 命令。

      选项：
      \(buildOptions)

      示例：
        eval "$(xcas env --flutter)"
      """)
  case .initialize:
    return language.text(
      """
      Usage: xcas init [options]

      Write Xcas.xcconfig in the current directory. Include it manually
      in your Xcode build configuration. Regenerate after upgrading Xcode.

      Options:
      \(buildOptions)
      """,
      """
      用法： xcas init [选项]

      在当前目录生成 Xcas.xcconfig，请手动引入 Xcode 构建配置。
      升级 Xcode 后请重新生成。

      选项：
      \(buildOptions)
      """)
  case .rollback:
    return language.text(
      """
      Usage: xcas rollback

      Remove Xcas.xcconfig only if it was generated by xcas and is unchanged.
      Use xcas flutter rollback for Flutter IDE settings.
      """,
      """
      用法： xcas rollback

      仅当 Xcas.xcconfig 由 xcas 生成且未经修改时才会删除。
      移除 Flutter IDE 配置请使用 xcas flutter rollback。
      """)
  case .doctor, .status:
    let doctor = topic == .doctor
    return language.text(
      """
      Usage: xcas \(doctor ? "doctor" : "status") [--root DIR] [--json]

      \(doctor ? "Check Xcode and write access to the cache." : "Show the active Xcode, path mapping and cache usage.")
      Xcode 26+ is required. Path mapping requires Xcode 27+.

      Options:
        --root DIR       Set the project root for path mapping
        --json           Print the report as JSON
      """,
      """
      用法： xcas \(doctor ? "doctor" : "status") [--root DIR] [--json]

      \(doctor ? "检查 Xcode 和缓存写入权限。" : "查看当前 Xcode、路径映射和缓存占用。")
      需要 Xcode 26 或更高版本，路径映射需要 Xcode 27 或更高版本。

      选项：
        --root DIR       设置路径映射的根目录
        --json           以 JSON 输出报告
      """)
  case .config:
    return language.text(
      """
      Usage: xcas config [options]

      Show effective settings. Command-line options override the nearest
      .xcas.json file (enabled, root, ci, diagnostics, pubPreflight).

      Options:
      \(buildOptions)
        --json           Print the settings as JSON
      """,
      """
      用法： xcas config [选项]

      显示当前生效的配置。命令行选项优先于最近的 .xcas.json 文件。
      支持的字段为 enabled、root、ci、diagnostics、pubPreflight。

      选项：
      \(buildOptions)
        --json           以 JSON 输出配置
      """)
  case .stats:
    return language.text(
      """
      Usage: xcas stats [options]

      Import Xcode builds using this cache from standard DerivedData.
      Show totals for all matching builds and a list of recent builds.

      Options:
        --limit N          Show N recent builds (default 20, 0 for totals only)
        --build ID         Filter by Xcode build ID
        --current-project  Show only builds for this project
        --json             Print the report as JSON
      """,
      """
      用法： xcas stats [选项]

      自动从默认 DerivedData 导入使用此缓存的 Xcode 构建。
      显示所有匹配构建的汇总数据和最近的构建记录。

      选项：
        --limit N          显示最近 N 条记录（默认 20，设为 0 只显示汇总）
        --build ID         按 Xcode 构建标识筛选
        --current-project  只统计当前项目
        --json             以 JSON 输出报告
      """)
  case .cache:
    return language.text(
      """
      Usage: xcas cache size [--json]
             xcas cache clean [--build ID] [--yes] [--json]
             xcas cache prune [--yes] [--json]

        size     Show disk usage by Xcode build ID
        clean    Target the current Xcode build or the specified --build ID
        prune    Target every Xcode build except the current one

      Clean and prune only preview changes by default. Stop builds using
      the cache before adding --yes to delete it. Build history is kept.

      Set XCAS_HOME to override ~/Library/Caches/xcas.
      """,
      """
      用法： xcas cache size [--json]
             xcas cache clean [--build ID] [--yes] [--json]
             xcas cache prune [--yes] [--json]

        size     按 Xcode 构建标识查看缓存占用
        clean    清理当前 Xcode 构建版本的缓存，可用 --build ID 指定其他版本
        prune    清理当前 Xcode 构建版本以外的所有缓存

      clean 和 prune 默认只预览。请先停止使用该缓存的构建，再加 --yes 删除。
      清理缓存会保留构建记录。

      可通过 XCAS_HOME 更改默认缓存目录 ~/Library/Caches/xcas。
      """)
  case .version, .help, nil:
    return overview
  }
}
