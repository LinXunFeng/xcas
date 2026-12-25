# Inherit project policy across repositories

A checkout can contain independent applications and packages. Merge ancestor
`.xcas.json` files across Git boundaries. The nearest value of each field wins,
including explicit false. Expand a string remote to its URL before merging.
Resolve a mapping root relative to the file declaring it. Environment overrides
for individual remote fields and explicit CLI options take precedence.

This supersedes the client upload default in ADR 0009. Configuring a remote
opts into sharing. When push is absent, query the project's permissions with
the active credentials and enable uploads only on a read-write response.
A failed lookup cannot enable uploads. Keep credentials out of policy files.
Developers can sign in per origin and project. CI should pin the origin and
inject credentials only into trusted jobs.

Ship the server, proxy and Gradle script together. Flutter launches Gradle
internally, so install a guarded init script on the first configured Android
build. Keep the script inert outside managed builds. Preserve explicit cache
disables and existing Gradle remotes. This avoids edits to every repository
while leaving a removable script in Gradle User Home.
