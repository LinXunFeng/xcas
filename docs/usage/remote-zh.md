# 自托管远程缓存

[English](remote.md)

Gradle 直接读写 HTTP 服务。Xcode 通过本机 Swift gRPC 代理读写同一服务，按 Xcode 构建版本隔离编译索引。两端各自计算缓存键，不共享产物。原有本地安装无需改动。

## 1. 启动服务

macOS 安装包包含 CLI、服务端、Apple 代理和 Gradle 脚本。旧版 curl 单文件安装请重新运行安装脚本。从源码构建时，运行 `bash remote/build.sh` 并把 `.build/release` 加入 PATH。

在 [Linux](#linux) 上，将下列示例中的 `xcas serve` 换成 `xcas-server serve`。参数和默认值相同。

- **可信内网**运行 `xcas serve --lan`，复制打印的地址。默认匿名读写。多网卡时可用 `--host 192.168.1.100` 指定私有 IPv4。明文 HTTP 允许窃听和篡改，只用于隔离的可信网络。仅支持 10/8、172.16/12、192.168/16 的具体地址，不接受令牌。
- **本机**运行 `xcas serve`，默认监听 `127.0.0.1:45931`，禁止匿名。未设置令牌时生成权限为 0600 的读写令牌文件 `local.token`。启动日志只显示路径，重启复用。客户端配置 `http://127.0.0.1` 后用 `xcas login` 输入令牌。
- **公网**运行 `xcas serve --public --cert fullchain.pem --key key.pem`，监听所有 IPv4 地址，默认端口 45931。必须设置读或写令牌，禁止匿名。客户端填写 `https://cache.example.com:45931`。配置防火墙限制来源。
- macOS 默认存储在 `~/Library/Caches/xcas/server`，Linux 使用 `$XDG_CACHE_HOME/xcas/server` 或 `~/.cache/xcas/server`。可用 `--storage` 覆盖。系统清理缓存后可能需要重新登录。

### Linux

Linux 和 macOS 使用同一个安装脚本。脚本自动选择 amd64 或 arm64 版本，用 `sha256sum` 校验 SHA-256，仅安装 `~/.local/bin/xcas-server`。无需 sudo、Go、Swift 或 Xcode。

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
```

脚本不修改 shell 配置，也不自动启动服务。如果安装目录尚未加入 PATH，执行 `export PATH="$HOME/.local/bin:$PATH"`。运行 `xcas-server serve` 仅允许本机访问。在隔离的可信内网中，可用 `xcas-server serve --lan` 开放匿名读写。

升级时重新执行安装命令并重启服务。固定版本时，选择支持 Linux 的[发行版](https://github.com/LinXunFeng/xcas/releases)，将 `releases/latest/download` 替换为 `releases/download/<标签>`。手动下载时，可用对应的 `.sha256` 文件校验独立可执行文件。

从源码构建时，在 Linux 或 macOS 上安装 Go 1.23+，在仓库根目录运行 `go -C remote/server build -trimpath -o ../../xcas-server .`，再执行 `./xcas-server serve`。

### 团队部署

每个项目使用一个进程、一组凭据和独立端口。以下示例为独立服务端启用 TLS。

```sh
export XCAS_PROJECT=my-app
# 从密钥管理器注入 XCAS_READ_TOKEN 和 XCAS_WRITE_TOKEN
xcas-server serve --storage /var/lib/xcas --host 0.0.0.0 --port 8443 \
  --cert /etc/xcas/fullchain.pem --key /etc/xcas/key.pem
```

- 项目名使用 1 到 64 个英文字母、数字、下划线或连字符。省略项目名时使用 `default`。非回环且禁止匿名访问时至少设置一个令牌，两者同时设置时必须不同，各至少 32 个可见 ASCII 字符，不含空格。可分别用 `openssl rand -hex 32` 生成。只给受信任的 CI 写令牌。读者能拿到整个项目的构建结果，写者能影响其他构建。不要给不受信任的 PR、脚本或依赖提供凭据。
- 使用专用低权限账户和私有本地磁盘。服务在存储目录下创建 `xcas-项目名`，启动时独占加锁。项目名区分大小写，在不区分大小写的磁盘上拒绝复用大小写不匹配的目录。仅允许可信网络访问。除上述免认证内网模式外，对外监听必须配置 TLS，客户端需信任证书。仅本机试用可省略 `--host`、`--port`、`--cert` 和 `--key`，默认地址为 `http://127.0.0.1:45931`。
- 默认总量 10 GiB，单条上限 256 MiB。用 `--max-bytes`、`--max-entry-bytes` 调整。总量按文件内容及每条 32 字节校验头计算，预留文件系统开销和 4 个并发上传的临时空间。满时优先清理旧 Xcode 索引，再按写入时间清理其他条目。清理后可能需要重新编译。不要在线手动修改目录。
- 切换项目或轮换密钥时重启进程。怀疑产物不可信时停服并改用新的空目录，同时隔离客户端已有缓存。

## 2. 随项目共享配置

在工作区根目录创建 `.xcas.yaml`，`apps/client` 和 `packages/shared` 即使是独立 Git 仓库也会继承它。

```yaml
# 可信内网的共享缓存
remote: http://192.168.1.100
```

字符串简写只设置 `remote.url`。HTTP 默认端口为 45931，HTTPS 为 443。子目录只需写差异。例如在 `packages/shared/.xcas.yaml` 中禁用上传，保留上级地址和项目名。

```yaml
remote:
  push: false
```

同一字段就近取值。单独克隆子仓库后，需要另行提供上级配置。跨目录可混用新旧格式，同目录优先选 YAML。详见[项目配置](cli-zh.md#项目配置)。只在可信目录树使用共享配置。

完整示例

```yaml
remote:
  url: https://cache.example.com:8443
  project: my-app
  push: false
```

- 只需填写 `url`。地址仅含协议、主机和可选端口。省略 `project` 时使用 `default`，须与服务端一致。省略 `push` 时，客户端查询服务端权限，仅在返回读写权限后上传。查询失败按只读处理。设置为 true 只表示请求上传，服务端仍会检查权限。
- 逐项覆盖使用 `XCAS_REMOTE_URL`、`XCAS_PROJECT`、`XCAS_PUSH`（`true` / `false` 或 `1` / `0`）。临时关闭远程缓存用 `XCAS_REMOTE_URL=""`。取消环境变量会恢复项目设置。`enabled: false` 禁用本配置的接入。
- 除 `--lan` 外默认禁止匿名访问。可加 `--anonymous read` 或 `--anonymous read-write`。匿名模式无需客户端令牌，服务端可省略读写令牌。有令牌时只按令牌授权，无效令牌不会回退到匿名。匿名写入允许任何能连接的用户影响构建，仅限隔离可信网络。
- 在项目内执行 `xcas login`，令牌按服务地址和项目保存在 macOS 钥匙串。`xcas logout` 移除令牌。环境变量优先。CI 通过构建环境注入 `XCAS_TOKEN`，配置文件拒绝 `token` 字段。只在可信项目使用令牌。CI 建议同时固定 `XCAS_REMOTE_URL`，避免仓库中的地址变更将凭据发往其他服务。可信 CI 使用写令牌和 `XCAS_PUSH=1`，仅指定 `--ci` 不会开启上传。
- 用 `xcas config --json` 检查生效的地址、项目名和上传设置，输出不含令牌。

### Gradle 和 Flutter Android

```sh
xcas exec -- ./gradlew assembleDebug
xcas exec -- flutter build apk
xcas exec -- fvm flutter build appbundle
```

配置远程地址后首次执行会在 `${GRADLE_USER_HOME:-$HOME/.gradle}/init.d/` 写入 `xcas-managed.init.gradle`。只在 xcas 启动的 Gradle 构建中生效，不写入令牌或项目地址。卸载可删除该文件。以前手动安装过的脚本请先移除。Gradle 构建脚本可以读取令牌，只对可信代码使用。

自动启用构建缓存，保留已有远程配置。支持 `--offline`、`--no-build-cache` 和 `org.gradle.caching=false`。Flutter Android 从 `android/` 开始查找，模块使用 `.android/`（首次生成 AAR 前使用模块根目录），原生 Gradle 从启动目录或 `-p` 指定目录开始。项目配置和上传权限统一由 xcas 解析。直接运行 Gradle 或只传 `-I` 不会启用 xcas，请使用 `xcas exec -- ./gradlew assembleDebug`。验证远程命中时关闭本地构建缓存，再检查 `FROM-CACHE`。

### Xcode 和 Flutter Apple 构建

远程代理需 macOS 15+ 和支持编译缓存插件的 Xcode，已在 Xcode 27.1 验证。仅从源码构建组件时需要 Swift 6.1+、Go 和首次下载依赖。

```sh
xcas exec --diagnostics -- xcodebuild -scheme App build
xcas exec --ci -- fvm flutter build ipa --release
```

Apple 构建及 Pub 预检会移除远程凭据。交互式启动仅在明确指定 iOS 或 macOS 时移除，以免影响 Android。每次受管构建使用私有 Unix socket。代理把临时文件读成字节再上传，构建结束后清理本次临时文件。显式插件或 socket 配置优先。`flutter run`、基准测试和静态 IDE 配置不自动启动代理。缺少代理或配置无效时会报错，网络失败时代理停止本次远程请求，继续本地构建。编译器统计不区分本地命中和远程命中。两端都不保证加速 Dart AOT、签名或完整打包。

## 3. 本机验收

在仓库根目录运行。测试仅使用临时项目、随机令牌和回环服务。Gradle 测试需要 JDK 和已安装的 Gradle，可用 `GRADLE_BIN` 指定可执行文件。

```sh
bash remote/build.sh debug
go -C remote/server test -race ./...
python3 remote/test_defaults.py .build/debug/xcas 45931
python3 remote/test_gradle.py .build/debug/xcas-server
python3 remote/test_xcode.py
```
