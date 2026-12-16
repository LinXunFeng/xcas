# Resolve Flutter targets before cache setup

Dart Code passes the selected device ID to a Flutter-compatible executable, not a stable platform field. Use Flutter's built-in platform selectors and check opaque IDs against a bounded local ADB device listing. Avoid guessing from serial formats, keeping a stale inventory or launching another Flutter process on every debug start.

The IDE wrapper executes the SDK selected by the debugger. Unknown devices get best-effort Apple settings because Flutter only consumes them in Apple builds. Cache setup must not block interactive launches. Explicit native and CI builds still report configuration errors.
