# Share a project-scoped HTTP service across build systems

Gradle already speaks HTTP, while Xcode requires a local compilation cache service that may receive temporary file paths. Keep the gRPC adapter in a separate optional process on the build machine and upload only serialized values and objects, isolating Xcode versions in the lookup key. Separate project credentials and explicit write access let trusted builds populate both caches without adding network dependencies to the local CLI.

## Deployment and access

The standalone Go server uses the standard library for HTTP, TLS and disk storage, so Linux hosts need no Xcode toolchain. A bare launch uses the OS cache directory and a private loopback token to keep anonymous access opt-in. Only an explicitly anonymous, token-free listener on a literal private IPv4 address can serve plain HTTP beyond loopback. This mode trades transport integrity and confidentiality for setup simplicity on an isolated LAN.

Server permissions cap client access. Missing credentials select the anonymous role, valid credentials select their own role and invalid credentials never inherit anonymous permissions. Keep uploads opt-in on clients so a shared URL alone cannot publish build outputs.

## Server distribution

Linux hosts need only the cache server. Publish a standalone executable and a matching checksum per architecture under stable names on the same release as the macOS bundle. A single installer selects the macOS bundle or the Linux executable and embeds the tag and checksums so a change to the latest release cannot mix versions. Linux users can rerun the installer without a Go toolchain. Starting or restarting the server remains an explicit deployment step.
