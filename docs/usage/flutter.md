# Flutter and FVM

[简体中文](flutter-zh.md) · [Usage guides](README.md)

## IDE debugging

1. Run `xcas flutter init` in the app directory containing `pubspec.yaml`.
2. Open that directory in your IDE and select **Flutter (xcas)**.
3. Choose a device. Press **F5** in VS Code or click **Run** / **Debug** in Android Studio.

| Task | Command |
| --- | --- |
| Configure both IDEs | `xcas flutter init` |
| VS Code only | `xcas flutter init --vscode` |
| Android Studio only | `xcas flutter init --android-studio` |
| Remove generated settings | `xcas flutter rollback` |

- **VS Code** gets a new entry in `.vscode/launch.json` pointing to the current xcas executable.
- **Android Studio** uses `.run/Flutter_xcas.run.xml` with local cache settings and `lib/main.dart` as the entry point. Caching applies to native iOS and macOS compilation only.
- **Refresh** by running init again after moving the project or xcas, or switching Xcode. Keep machine-specific paths out of Git.
- **Custom settings** belong outside the generated block. xcas refuses to overwrite a conflicting name or edited generated content. Remove manual entries yourself.

<details>
<summary>Configure VS Code manually</summary>

In your existing Dart launch configuration, set `customTool` and add `XCAS_PASSTHROUGH` to `env`. Keep your original `cwd`, `args` and `toolArgs`. This example assumes the app is the workspace root.

```json
{
  "name": "Flutter (xcas)",
  "type": "dart",
  "request": "launch",
  "customTool": "${env:HOME}/.local/bin/xcas",
  "env": { "XCAS_PASSTHROUGH": "flutter" }
}
```

Select a device and press F5. Leave `customToolReplacesArgs` at its default. The wrapper runs the adapter's `FLUTTER_ROOT/bin/flutter`, falling back to Flutter on PATH.

- Android and web targets bypass Xcode. With a [remote cache](remote.md), xcas configures Gradle for recognized Android devices. Setup failure still launches Flutter. For opaque IDs, xcas waits up to 600 ms for an exact connected ID in `adb devices` without running `flutter devices`. Set ANDROID_HOME or ANDROID_SDK_ROOT to select your SDK.
- iOS, macOS and unresolved targets attempt cache setup. Missing selectors, ID prefixes or unavailable ADB can put Android in this group. Flutter consumes these settings only for Apple builds. If Xcode detection or cache setup fails, Flutter still launches unchanged. A failing Flutter process is never retried.
- Flutter owns the debug session and hot reload. After a native build, run `xcas stats --current-project` to see Xcode cache statistics.

</details>

<details>
<summary>Configure Android Studio manually</summary>

1. From the Flutter app directory, copy all variables to the clipboard.

   ```sh
   xcas exec --dry-run -- flutter run | pbcopy
   ```

2. Open **Run → Edit Configurations**. Duplicate your **Flutter** configuration and name it `Flutter (xcas)`.
3. Click **…** beside **Environment variables**. In the variables table, click **Paste**, then **OK**.
4. Save the configuration, select an iOS simulator or macOS, then click **Run** or **Debug**.

> Keep these machine-specific paths out of version control. Refresh the variables after moving the project or switching Xcode. Use `xcas stats --current-project` to import builds.

</details>

## Terminal

From the Flutter app directory, prefix your command with `xcas exec --`.

| Task | Command |
| --- | --- |
| Run | `xcas exec -- flutter run` |
| Run with FVM | `xcas exec -- fvm flutter run` |
| Build for the iOS Simulator | `xcas exec -- flutter build ios --simulator --debug` |
| Build for macOS with FVM | `xcas exec -- fvm flutter build macos --release` |

- **Check hits** with `xcas stats --current-project` after a native build. No `-v` is required. Dart hot reload alone creates no Xcode build.
- **Monorepos** use automatic `melos.yaml` or Dart workspace discovery. From `apps/mobile`, preview an explicit root as shown below. Remove `--dry-run` to build.

```sh
xcas exec --root ../.. --dry-run -- flutter build ios
```

## Pub preflight

When you run an Apple build or `flutter run` through xcas, a newly checked-out package can trigger repeated dependency resolution during asset conversion. By default xcas checks the app and its Pub workspace before launch. It also checks once before a Flutter benchmark. This works with Flutter, FVM and the VS Code wrapper. Android Studio’s environment-only configuration does not run xcas at launch.

If a manifest or override is newer than `pubspec.lock`, or the lockfile is newer than `.dart_tool/package_config.json`, xcas runs `flutter pub get --offline --enforce-lockfile` with the selected SDK. Pub may regenerate project metadata. After successful validation with unchanged inputs, xcas advances only the stale timestamps. If validation fails, the original command still runs with its normal dependency policy.

Healthy or missing metadata requires no extra Pub command. Run `xcas exec --dry-run -- flutter build ios` to check for a warning on stderr. Previews and `--no-pub` never initiate a repair. Set `pubPreflight: false` to disable the check. Build timings exclude preflight.

## CI and Jenkins

### Wrap the build with exec

Run one command from the app directory. The `--ci` flag disables indexing.

| SDK | Command |
| --- | --- |
| Flutter | `xcas exec --ci -- flutter build ipa --release` |
| FVM | `xcas exec --ci -- fvm flutter build ipa --release` |
| Specific FVM version | `xcas exec --ci -- fvm spawn 3.44.9 build ipa --release` |

Replace `3.44.9` with your Flutter version. No `-v` is required. When Flutter reports no lookups, xcas reads completed logs in standard DerivedData that match the cache path and invocation ID. If the ID is missing, xcas requires a single log within the command interval matching the cache, mapping root and the app’s `ios/Runner.xcworkspace` or `macos/Runner.xcworkspace`. Overlapping xcas builds with the same scope disable this inference. If the summary is missing or incomplete, run `xcas stats` later to check for delayed logs. Restrict access to verbose logs when using `-v`.

### Load settings before an existing script

Run these lines in the same shell. Replace the last line with your build script as needed.

```sh
exports="$(xcas env --flutter --ci)" || exit 1
eval "$exports"
flutter build ipa --release
```

1. `xcas env` generates shell commands. If it fails, `exit 1` stops the script.
2. `eval` applies the settings to the current shell.
3. The build inherits the settings. Repeat the first two lines after changing directories or Xcode versions.

> Environment exports alone leave no xcas history. For concurrent builds, see [Share the cache across jobs](xcode.md#share-the-cache-across-jobs).
