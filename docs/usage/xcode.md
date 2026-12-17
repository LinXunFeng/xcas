# Xcode and xcodebuild

[简体中文](xcode-zh.md) · [Usage guides](README.md)

## Xcode

1. Open **Project → Info → Configurations**. Find the Debug `.xcconfig` or create `Config/Debug.xcconfig` and assign it to Debug.
2. Run `xcas init` in the same directory to generate `Xcas.xcconfig`.
3. Append this line to the Debug configuration. Repeat for Release if needed.

   ```xcconfig
   #include? "Xcas.xcconfig"
   ```

4. Add `Xcas.xcconfig` to `.gitignore`. It contains local paths. The optional include lets teammates build without it.
5. Press **⌘B** to build or **⌘R** to run.

> Keep existing CocoaPods includes and leave generated Pods files alone. Adjust the include path if the files are in different directories.

### Check or update settings

Check both values in each target’s **Build Settings**.

| Setting | Expected value |
| --- | --- |
| `COMPILATION_CACHE_ENABLE_CACHING` | `YES` |
| `COMPILATION_CACHE_CAS_PATH` | CAS path from `xcas status` |

Run these commands beside `Xcas.xcconfig`.

- **After moving the project or switching Xcode**, run `xcas rollback && xcas init`.
- **To remove the configuration**, delete the include and run `xcas rollback`. Edited files are kept.

## xcodebuild

Prefix your command with `xcas exec --`. Replace `App` with your project and scheme names.

```sh
xcas exec -- xcodebuild \
  -project App.xcodeproj -scheme App -configuration Debug \
  -destination 'generic/platform=iOS Simulator' build
```

| Use case | Change |
| --- | --- |
| Workspace | Replace `-project App.xcodeproj` with `-workspace App.xcworkspace` |
| macOS | Use `-destination 'platform=macOS'` |
| Preview settings | Add `--dry-run` after `exec` |
| Cache diagnostics | Add `--diagnostics` after `exec` |

## CI and Jenkins

1. In the Jenkins shell step, prefix the archive command with `xcas exec --ci --`. The `--ci` flag disables indexing.
2. Keep signing, export and upload steps unchanged. Outside Jenkins, replace `$WORKSPACE` with the job directory.

```sh
set -e
export PATH="$HOME/.local/bin:$PATH"
xcas doctor
xcas exec --ci -- xcodebuild \
  -workspace App.xcworkspace -scheme App -configuration Release \
  -archivePath "$WORKSPACE/build/App.xcarchive" archive
```

### Share the cache across jobs

- **Share the cache** on one Mac by keeping `~/Library/Caches/xcas/<Xcode build>/CAS` between jobs.
- **Separate outputs** by giving each job its own checkout, DerivedData, Pods, Flutter outputs and archive path.
- **Separate trust levels** with distinct absolute `XCAS_HOME` paths outside the checkout.
- **Check path mapping** on Xcode 27+ with `xcas status`. A containing `WORKSPACE` takes priority by default. If checkout depths differ, run `xcas exec --ci --root . -- xcodebuild …` from each project root.
