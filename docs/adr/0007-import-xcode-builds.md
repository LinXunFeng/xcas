# Import Xcode builds when querying statistics

Flutter owns interactive sessions, so the wrapper cannot observe every native build. Import completed Xcode builds using the configured cache domain and retain only the same sanitized fields as supervised builds. Keep the wrapper's duration and exit code. Require the same Xcode build ID and time containment. When both legacy records lack workspace scope, keep unique project matches. A newly scoped log cannot identify an older Flutter command’s workspace, so keep it separate unless the command already reported stream counts.

## Supervised Flutter builds

Flutter can hide Xcode summaries. Pass a random invocation ID in the child environment and read matching completed logs when the command reports no lookups. The ID takes precedence over project inference because concurrent builds can share a mapping root and Xcode can report a nested workspace. Keep the UUIDs of logs already included so later imports can add delayed summaries exactly once.

Xcode can omit the environment marker. For a supervised Flutter build, infer at most one untagged log from the exact cache path, the effective prefix mapping root and the app's platform-specific Runner workspace. Persist a digest of those fields for delayed imports. Keep the effective mapping digest alongside it so stream duplicates can still be excluded when workspace metadata is unavailable and the caller overrode the mapping. Close inference after consuming an untagged log or finding multiple candidates. This differs from older records where the scope field is absent. A different or malformed invocation ID never qualifies for inference.

Overlapping xcas builds with the same scope disable inference for each other, including mapped native commands selecting the same Runner with `-workspace`. They share a lock during execution. If the filesystem cannot signal contention, wait for the prior holder before launching. Tagged logs still match by invocation. Leave ambiguous logs independent in history unless they could duplicate observed stream metrics for the same scope and interval. In that case, retain only the stream counts in totals.
