# Import Xcode builds when querying statistics

Flutter owns interactive sessions, so the wrapper cannot observe every native build. Import completed Xcode builds using the configured cache domain and retain only the same sanitized fields as supervised builds. Keep the wrapper's duration and exit code. Require the same Xcode build ID and time containment. For logs without an invocation ID, match by project only when a single command qualifies.

## Supervised Flutter builds

Flutter can hide Xcode summaries. Pass a random invocation ID in the child environment and read matching completed logs when the command reports no lookups. The ID takes precedence over project inference because concurrent builds can share a mapping root and Xcode can report a nested workspace. Keep the UUIDs of logs already included so later imports can add delayed summaries exactly once.
