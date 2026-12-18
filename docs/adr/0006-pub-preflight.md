# Let Pub validate dependencies before correcting timestamps

A new worktree can have a newer manifest than its workspace lockfile. Repeated asset transformations can then resolve the same dependencies for every file. Use the selected Flutter SDK to validate the existing lockfile offline before advancing timestamps, because timestamps alone cannot distinguish a checkout from a dependency change.

## Consequences

Automatic repair runs only on stale metadata. If validation fails, leave dependency resolution to the original Flutter command. An explicit `--no-pub` or a preview allows detection only. Never delete generated files or touch a manifest to force resolution.
