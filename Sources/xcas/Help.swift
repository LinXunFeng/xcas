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
                        Use xcas exec --ci -- <command> to skip Xcode indexing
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
      login / logout    Save or remove a cache token in Keychain
      serve             Start xcas-server (serve --help)
      cache size        Show disk usage by Xcode build ID
      cache clean       Preview removal of the current Xcode build's cache
      cache prune       Preview removal of all other Xcode builds' caches

    Maintenance:
      update [--check]  Upgrade xcas or check for updates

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
                        CI 打包可用 xcas exec --ci -- <命令> 跳过 Xcode 索引生成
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
      login / logout    在钥匙串中保存或移除缓存令牌
      serve             启动 xcas-server（serve --help）
      cache size        按 Xcode 构建标识查看缓存占用
      cache clean       预览清理当前 Xcode 构建版本的缓存
      cache prune       预览清理其他 Xcode 构建版本的缓存

    维护：
      update [--check]  升级 xcas 或检查新版本

    选项：
      -h, --help        显示帮助，如 xcas exec --help 或 xcas cache --help
      --version         显示版本号

    设置 XCAS_LANG=zh 或 XCAS_LANG=en 可切换语言。
    """)

  let buildOptions = language.text(
    """
      --root DIR       Set the project root to the current directory or a parent.
                   Xcode 27+ maps paths relative to this root.
      --ci             Skip writing Xcode index data to reduce CI overhead.
                       Cache settings are unchanged. Off by default unless
                       .xcas.yaml sets ci: true.
      --diagnostics    Request cache diagnostics in the build log (off by default)
    """,
    """
      --root DIR       指定当前目录或其上级目录为项目根目录。
                   Xcode 27 及以上版本以此为基准映射路径。
      --ci             跳过 Xcode 索引数据写入，减少 CI 打包开销。
                       不改变编译缓存设置。默认保留索引，除非在 .xcas.yaml 中
                       设置了 ci: true。
      --diagnostics    请求编译器在构建日志中输出缓存诊断信息，默认关闭
    """)

  let pubNote = language.text(
    """
    If Pub timestamps are stale, xcas may run pub get --offline --enforce-lockfile
    before building. To check without repairing, pass --no-pub to Flutter after
    the separator, or preview with --dry-run before it.
    """,
    """
    Pub 时间戳过期时，xcas 可能在构建前运行 pub get --offline --enforce-lockfile。
    如需只检查不修复，在 Flutter 命令末尾加 --no-pub，或在 -- 前加 --dry-run 预览。
    """)
  switch topic {
  case .login, .logout:
    return language.text(
      "xcas login / logout — save or remove a token for this remote URL and project in Keychain.",
      "xcas login / logout — 在钥匙串中保存或移除当前远程地址和项目的令牌。")
  case .serve:
    return language.text(
      """
      Usage: xcas serve [--lan | --public] [--storage DIR] [--host IP] [--port PORT] [--cert FILE --key FILE]
                        [--max-bytes BYTES] [--max-entry-bytes BYTES]
                        [--anonymous none|read|read-write]

      --lan shares a trusted private IPv4 network (anonymous read-write by default).
      --public requires TLS and tokens. XCAS_PROJECT defaults to default.
      Anonymous access defaults to none. Set XCAS_READ_TOKEN and/or XCAS_WRITE_TOKEN.
      Use distinct tokens of at least 32 visible ASCII characters each.
      Defaults: 127.0.0.1:45931, 10 GiB total, 256 MiB per entry.
      Storage defaults to the user cache directory under xcas/server.
      Without credentials, loopback creates a private local.token file.
      LAN HTTP requires a private IPv4 address, anonymous access and no tokens.
      """,
      """
      用法： xcas serve [--lan | --public] [--storage DIR] [--host IP] [--port PORT] [--cert FILE --key FILE]
                        [--max-bytes BYTES] [--max-entry-bytes BYTES]
                        [--anonymous none|read|read-write]

      --lan 在可信私有 IPv4 网络共享，默认匿名读写。
      --public 需要 TLS 和令牌。XCAS_PROJECT 默认为 default。
      默认禁止匿名访问。可设置 XCAS_READ_TOKEN、XCAS_WRITE_TOKEN 或两者。
      读写令牌必须不同，各至少 32 个可见 ASCII 字符，不含空格。
      默认监听 127.0.0.1:45931，总量 10 GiB，单条 256 MiB。
      默认存储在用户缓存目录的 xcas/server 下。仅本机且默认禁止匿名时，
      缺少凭据会生成私有 local.token。内网 HTTP 仅限私有 IPv4、开启匿名且不配置令牌。
      """)
  case .update:
    return language.text(
      """
      Usage: xcas update [--check]

      Check GitHub for the latest stable release. With --check, only show versions.
      Upgrade the active Homebrew or shell installation. Rebuild source installs manually.
      """,
      """
      用法： xcas update [--check]

      查询 GitHub 最新稳定版。加 --check 只显示版本，不安装。
      升级当前使用的 Homebrew 或脚本安装版本。源码安装请自行重新构建。
      """)
  case .exec:
    return language.text(
      """
      Usage: xcas exec [options] -- <command> [args...]

      Place xcas options before -- and the command to run after it.
      Supported tools: xcodebuild, gradle, gradlew, flutter, fvm flutter, fvm spawn VERSION.
      For a trusted LAN, put remote: http://192.168.1.100 in .xcas.yaml.
      xcas resolves the settings for Apple and Gradle builds automatically.
      XCAS_REMOTE_URL, XCAS_PROJECT and XCAS_PUSH override the file.
      Uploads follow server permissions by default. Use login or XCAS_TOKEN for authentication.
      Explicit xcodebuild settings and existing FLUTTER_XCODE_* variables win.

      Options:
      \(buildOptions)
        --dry-run        Show injected settings without running the command

      For local development, keep indexing for code navigation and completion.
      --ci sets COMPILER_INDEX_STORE_ENABLE=NO and INDEX_ENABLE_DATA_STORE=NO.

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
      支持 xcodebuild、gradle、gradlew、flutter、fvm flutter 和 fvm spawn VERSION。
      在可信内网可在 .xcas.yaml 写入 remote: http://192.168.1.100。
      Apple 和 Gradle 构建自动接入。XCAS_REMOTE_URL、XCAS_PROJECT、XCAS_PUSH 优先。
      默认按服务端权限上传。需认证时使用 login 或 XCAS_TOKEN。
      优先保留 xcodebuild 显式指定的设置和已有的 FLUTTER_XCODE_* 环境变量。

      选项：
      \(buildOptions)
        --dry-run        只显示将注入的设置，不执行命令

      本地开发建议保留索引，方便代码跳转和补全。
      --ci 会设置 COMPILER_INDEX_STORE_ENABLE=NO 和 INDEX_ENABLE_DATA_STORE=NO。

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
      Use xcodebuild ... build or flutter build ios. A failed build ends the test.
      Start without XCODE_XCCONFIG_FILE or custom cache and output paths.
      Cold and warm runs share a temporary cache.
      Flutter still writes its usual outputs.

      Options:
      \(buildOptions)
        --dry-run        Preview the benchmark without building
        --json           Print the report as JSON

      Examples:
        xcas benchmark -- xcodebuild -scheme App build
        xcas benchmark --ci -- flutter build ios --debug --simulator

      \(pubNote)
      """,
      """
      用法： xcas benchmark [选项] -- <命令> [参数...]

      依次执行无缓存、冷缓存和热缓存构建。
      仅支持 xcodebuild ... build 和 flutter build ios，任一轮失败即停止。
      请先取消 XCODE_XCCONFIG_FILE 和自定义缓存、构建目录设置。
      冷缓存和热缓存共用一份临时缓存。Flutter 仍会写入常规构建产物。

      选项：
      \(buildOptions)
        --dry-run        预览测试计划，不执行构建
        --json           以 JSON 输出报告

      示例：
        xcas benchmark -- xcodebuild -scheme App build
        xcas benchmark --ci -- flutter build ios --debug --simulator

      \(pubNote)
      """)
  case .flutter:
    return language.text(
      """
      Usage: xcas flutter init [--vscode | --android-studio]
             xcas flutter rollback

      Run init in the app directory containing pubspec.yaml.
      By default, init configures both IDEs in these files:
        VS Code         .vscode/launch.json
        Android Studio  .run/Flutter_xcas.run.xml
      Choose --vscode or --android-studio to configure just one IDE.
      Rollback removes only unchanged settings managed by xcas.
      """,
      """
      用法： xcas flutter init [--vscode | --android-studio]
             xcas flutter rollback

      在包含 pubspec.yaml 的应用目录中运行 init。
      默认同时配置两个 IDE，写入以下文件：
        VS Code         .vscode/launch.json
        Android Studio  .run/Flutter_xcas.run.xml
      使用 --vscode 或 --android-studio 可只配置一个 IDE。
      rollback 只移除由 xcas 管理且未经修改的配置。
      """)
  case .env:
    return language.text(
      """
      Usage: xcas env --flutter [options]

      Print exports for unset FLUTTER_XCODE_* variables. The example applies
      them to the current shell and its child processes.

      Options:
      \(buildOptions)

      Example:
        eval "$(xcas env --flutter)"
      """,
      """
      用法： xcas env --flutter [选项]

      仅为尚未设置的 FLUTTER_XCODE_* 变量输出 export 命令。
      下方示例用 eval 让配置在当前 Shell 及其子进程中生效。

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
      in your Xcode build configuration. Existing files are never overwritten.
      After moving the project or upgrading Xcode, run xcas rollback followed
      by xcas init.

      Options:
      \(buildOptions)
      """,
      """
      用法： xcas init [选项]

      在当前目录生成 Xcas.xcconfig，请手动引入 Xcode 构建配置。
      不会覆盖已有文件。移动项目或升级 Xcode 后，先运行 xcas rollback，
      再运行 xcas init 重新生成。

      选项：
      \(buildOptions)
      """)
  case .rollback:
    return language.text(
      """
      Usage: xcas rollback

      Remove Xcas.xcconfig only if it was generated by xcas and is unchanged.
      Remove any manual #include from your build configuration yourself.
      Use xcas flutter rollback for Flutter IDE settings.
      """,
      """
      用法： xcas rollback

      仅当 Xcas.xcconfig 由 xcas 生成且未经修改时才会删除。
      请自行移除构建配置中手动添加的 #include。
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
        --root DIR       Use the current directory or a parent as the mapping root
        --json           Print the report as JSON
      """,
      """
      用法： xcas \(doctor ? "doctor" : "status") [--root DIR] [--json]

      \(doctor ? "检查 Xcode 和缓存写入权限。" : "查看当前 Xcode、路径映射和缓存占用。")
      需要 Xcode 26 或更高版本，路径映射需要 Xcode 27 或更高版本。

      选项：
        --root DIR       指定当前目录或其上级目录为路径映射根目录
        --json           以 JSON 输出报告
      """)
  case .config:
    return language.text(
      """
      Usage: xcas config [options]

      Merge ancestor .xcas.yaml files across Git roots. Nearest field wins.
      Each directory uses .xcas.json only if .xcas.yaml is absent.
      CLI options override files. Relative roots start at the declaring file.
      By default, enabled and pubPreflight are true, ci and diagnostics are false.
      Without an explicit root, xcas checks WORKSPACE, a Melos or Dart workspace,
      the nearest Git checkout, then the current directory.

      Options:
      \(buildOptions)
        --json           Print the settings as JSON
      """,
      """
      用法： xcas config [选项]

      跨 Git 仓库逐字段合并上级 .xcas.yaml，就近取值，命令行选项优先。
      每个目录仅在缺少 .xcas.yaml 时读取该目录的 .xcas.json。
      文件中的相对 root 路径以配置文件所在目录为基准。
      enabled 和 pubPreflight 默认为 true，ci 和 diagnostics 默认为 false。
      未指定 root 时，依次查找包含当前目录的 WORKSPACE、Melos 或 Dart 工作区、
      最近的 Git 仓库，最后使用当前目录。

      选项：
      \(buildOptions)
        --json           以 JSON 输出配置
      """)
  case .stats:
    return language.text(
      """
      Usage: xcas stats [options]

      Import Xcode builds using this cache from standard DerivedData.
      Totals include successes and failures. Only builds with cache data count
      toward the hit rate. --limit affects the list, not the totals.

      Options:
        --limit N          Show N recent builds (default 20, 0 for totals only)
        --build ID         Filter by Xcode build ID
        --current-project  Show only builds for this project
        --json             Print the report as JSON
      """,
      """
      用法： xcas stats [选项]

      自动从默认 DerivedData 导入使用此缓存的 Xcode 构建。
      汇总包含成功和失败的构建。仅有缓存统计的构建参与命中率计算。
      --limit 只限制明细条数，不影响汇总。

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

      Use xcas cache size to find build IDs. Add --json for JSON output.
      Set XCAS_HOME to an absolute path to override ~/Library/Caches/xcas.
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

      用 xcas cache size 查看构建标识。加 --json 可输出 JSON 格式的结果。
      默认缓存目录为 ~/Library/Caches/xcas，可用 XCAS_HOME 指定绝对路径。
      """)
  case .version, .help, nil:
    return overview
  }
}
