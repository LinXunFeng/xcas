# Self-hosted remote cache

[简体中文](remote-zh.md)

Gradle connects directly over HTTP. Xcode uses a local Swift gRPC proxy to reach the same service. Each build system computes its own keys and uses separate entries. Xcode lookup keys also include the Xcode build version. Local-only installations need no changes.

## 1. Run a server

The macOS package bundles the CLI, server, Apple proxy and Gradle script. For older single-file curl installations rerun the installer. To build from source run `bash remote/build.sh` and add `.build/release` to PATH.

On [Linux](#linux), replace `xcas serve` in the examples below with `xcas-server serve`. The flags and defaults are the same.

- **Trusted LAN** — run `xcas serve --lan` and copy the printed URL. Anonymous clients can read and write by default. Use `--host 192.168.1.100` to choose a private IPv4 interface. Plain HTTP permits eavesdropping and tampering. Use an isolated network and a literal IP in 10/8, 172.16/12 or 192.168/16 without tokens.
- **Loopback** — run `xcas serve` for `127.0.0.1:45931` with anonymous access disabled. Without tokens the server generates a private read/write token in `local.token` (0600), logs its path and reuses it across restarts. Configure `http://127.0.0.1` and enter the token with `xcas login`.
- **Public** — run `xcas serve --public --cert fullchain.pem --key key.pem` to listen on all IPv4 interfaces, port 45931 by default. Set a read or write token. Anonymous access is forbidden. Use `https://cache.example.com:45931` and restrict sources with a firewall.
- Storage defaults to `~/Library/Caches/xcas/server` on macOS and `$XDG_CACHE_HOME/xcas/server` or `~/.cache/xcas/server` on Linux. Override with `--storage`. OS cache cleanup can require a new login.

### Linux

Run the same installer as on macOS. It selects the amd64 or arm64 executable, verifies SHA-256 with `sha256sum` and installs only `~/.local/bin/xcas-server`. No sudo, Go, Swift or Xcode is required.

```sh
curl -fsSL https://github.com/LinXunFeng/xcas/releases/latest/download/install.sh | sh
```

The installer leaves your shell configuration unchanged and does not start the server. If needed, run `export PATH="$HOME/.local/bin:$PATH"`. Start the server on loopback with `xcas-server serve`. For anonymous reads and writes on an isolated, trusted LAN, use `xcas-server serve --lan`.

To upgrade, rerun the installer and restart the server. To pin a version, replace `releases/latest/download` with `releases/download/<tag>` for a [release](https://github.com/LinXunFeng/xcas/releases) with Linux support. Each standalone executable also has a matching `.sha256` file for manual verification.

To build from source on Linux or macOS, run `go -C remote/server build -trimpath -o ../../xcas-server .` from the repository root with Go 1.23+, then run `./xcas-server serve`.

### Team deployment

Use one process, port and credential pair per project. For example, run the standalone server with TLS.

```sh
export XCAS_PROJECT=my-app
# Inject XCAS_READ_TOKEN and XCAS_WRITE_TOKEN from a secret manager.
xcas-server serve --storage /var/lib/xcas --host 0.0.0.0 --port 8443 \
  --cert /etc/xcas/fullchain.pem --key /etc/xcas/key.pem
```

- Use 1–64 ASCII letters, digits, underscores or hyphens for the project. The project defaults to `default`. Set at least one token for authenticated-only external listeners. If using both, generate distinct tokens of at least 32 visible ASCII characters each, excluding spaces. Run `openssl rand -hex 32` separately for each token. Only trusted CI should receive the write token. Readers can retrieve the entire project's cached results and writers can influence other builds. Keep credentials away from untrusted PRs, scripts and dependencies.
- Run as an unprivileged service user with private local storage. The server creates and exclusively locks `xcas-PROJECT` under the storage root. Project names are case-sensitive. On case-insensitive volumes the server rejects a conflicting directory spelling. Restrict access to trusted networks. Except for the isolated LAN mode above, external listeners require TLS and clients must trust the certificate. For local trials omit the host, port and TLS flags to listen at `http://127.0.0.1:45931`.
- Defaults are 10 GiB total and 256 MiB per entry. Adjust with `--max-bytes` and `--max-entry-bytes`. The total counts payloads and a 32-byte checksum header per entry. Reserve additional space for filesystem overhead and four simultaneous temporary uploads. Under pressure the server removes older Xcode indexes first, then other entries by write time. Eviction can cause recompilation. Leave the directory untouched while the service runs.
- Restart to rotate credentials or switch projects. If you suspect untrusted results, stop the service, choose an empty directory and isolate existing client caches.

## 2. Share project settings

Create `.xcas.yaml` in the workspace root. Independent Git repositories in `apps/client` and `packages/shared` inherit it.

```yaml
# Shared cache on a trusted LAN
remote: http://192.168.1.100
```

The string sets only `remote.url`. HTTP defaults to port 45931 and HTTPS to 443. To disable uploads in one repository, put the following in `packages/shared/.xcas.yaml`. It keeps the shared URL and project name.

```yaml
remote:
  push: false
```

The nearest declaration wins per field. A standalone clone needs the parent settings separately. Formats may differ across directories. YAML takes precedence within one directory. See [project settings](cli.md#project-settings). Use shared policies only in trusted directory trees.

Full example

```yaml
remote:
  url: https://cache.example.com:8443
  project: my-app
  push: false
```

- Only `url` is required. Supply an origin with a scheme, hostname and optional port. The project defaults to `default` and must match the server. Omit `push` to query server permissions. Only a read-write response enables automatic uploads. Explicit writes still require permission.
- Override individual fields with `XCAS_REMOTE_URL`, `XCAS_PROJECT` and `XCAS_PUSH` (`true` / `false` or `1` / `0`). Set `XCAS_REMOTE_URL=""` to opt out temporarily. Unsetting variables restores file settings. Top-level `enabled: false` disables this integration.
- Anonymous access defaults to none except with `--lan`. Start the server with `--anonymous read` or `--anonymous read-write` to allow clients without credentials. Server tokens are optional with anonymous access. Supplied credentials determine access independently. Invalid tokens always fail. Anonymous writers can influence any consuming build, so restrict this to isolated trusted networks.
- Run `xcas login` in the project to store a token in macOS Keychain per origin and project. Remove it with `xcas logout`. Environment credentials take precedence. In CI inject `XCAS_TOKEN` only into trusted jobs. The file rejects `token`. Pin `XCAS_REMOTE_URL` in CI to prevent changes to a checked-in endpoint from redirecting credentials. Trusted CI can set `XCAS_PUSH=1` with the write token. The `--ci` flag alone does not enable uploads.
- Inspect the resulting settings with `xcas config --json`. It omits tokens.

### Gradle and Flutter Android

```sh
xcas exec -- ./gradlew assembleDebug
xcas exec -- flutter build apk
xcas exec -- fvm flutter build appbundle
```

On the first configured build xcas writes `xcas-managed.init.gradle` to `${GRADLE_USER_HOME:-$HOME/.gradle}/init.d/`. It activates only under xcas and contains no credentials or endpoint. Delete it to uninstall. Remove any previously installed manual script. Gradle scripts can read tokens, so only use trusted builds.

Caching turns on automatically and preserves an existing remote. Use `--offline`, `--no-build-cache` or `org.gradle.caching=false` to opt out. Lookup starts in `android/` for Flutter Android or `.android/` for modules (the module root before AAR generation) and the working directory or `-p` for native Gradle. xcas resolves policy and upload permissions. Running Gradle directly, even with `-I`, does not activate xcas. Use `xcas exec -- ./gradlew assembleDebug`. Disable the local build cache when verifying remote `FROM-CACHE` hits.

### Xcode and Flutter Apple builds

The proxy requires macOS 15+ and Xcode with compilation cache plugin support. Tested with Xcode 27.1. Building the components from source requires Swift 6.1+, Go and an initial dependency download.

```sh
xcas exec --diagnostics -- xcodebuild -scheme App build
xcas exec --ci -- fvm flutter build ipa --release
```

Apple builds and Pub preflight drop remote credentials. Interactive runs drop them for explicit iOS and macOS selectors so Android can still authenticate. Each supervised build uses a private Unix socket. The proxy snapshots temporary files as bytes before upload. The CLI cleans up temporary data when the build ends. Explicit plugin or socket settings take precedence. Interactive `flutter run`, benchmarks and static IDE configuration do not automatically start a proxy. Missing helpers and invalid configuration report errors. On network failure the proxy stops remote requests for this build and continues locally. Compiler totals combine local and remote hits. Neither integration guarantees faster Dart AOT, signing or end-to-end packaging.

## 3. Check locally

Run from the repository root. Tests use temporary projects, random credentials and loopback servers. Install a JDK and Gradle or specify a Gradle executable via `GRADLE_BIN`.

```sh
bash remote/build.sh debug
go -C remote/server test -race ./...
python3 remote/test_defaults.py .build/debug/xcas 45931
python3 remote/test_gradle.py .build/debug/xcas-server
python3 remote/test_xcode.py
```
