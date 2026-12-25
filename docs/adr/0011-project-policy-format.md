# Resolve project policy once in xcas

Use `.xcas.yaml` so teams can comment on shared settings. The CLI uses XcasCore
to select one file per directory before applying ADR 0010. Choose YAML when
present, otherwise read the legacy `.xcas.json`. A YAML error must surface
instead of silently restoring an old policy that may allow uploads.

Gradle consumes the resolved environment only under `xcas exec`. This removes a
second implementation of inheritance, defaults and permission discovery. Direct
Gradle launches stay independent of project policy. Reports keep their versioned
JSON format.
