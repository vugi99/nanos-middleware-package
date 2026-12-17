# Managed Package Build Verification and Heartbeats

`nanos-session-manager` stages a generated `Shared/ManagerBuild.lua` in every
selected package and issues `middleware_verify_builds <hex-json>` after a fresh
client-ready checkpoint. The JSON request contains a 32-character nonce `id` and
`builds` mapping canonical package names to 64-character content hashes, plus
an optional exact `players` array of 1–16 unique player IDs. Requests support up
to 64 packages with 128-character names, subject to the overall 9000 decoded
byte console payload limit; those maxima cannot necessarily be combined.

The client challenge carries only package names, never the expected hashes.
The client validates each marker as a 64-character hexadecimal hash before
serialization and caps the complete reply at 16000 bytes. The exported marker
helper validates canonical package names independently of the remote handler.

The server binds replies to the requested player, nonce and readiness run.
It emits one terminal `Builds verified: <nonce> (player IDs: <id>,<id>)` only
after every challenged player replies successfully. Unknown players, stale
sessions and duplicate replies cannot substitute for missing evidence, and one
mismatch prevents aggregate success. An exact cohort mismatch, zero ready
players, duplicate nonce, pending-request overflow and ten-second expiry produce
nonce-specific diagnostics. Completed requests retain bounded nonce tombstones
until expiry; at most 32 requests/tombstones exist simultaneously.

A player verdict does not link a game player to a Windows process. The current
manager therefore reports managed-client `build_verification="unattributed"`
with `process_attribution="unavailable"`, even after this cohort succeeds.
A native process-to-player identity bridge is required before it can claim
managed-client verification.

These checks diagnose trusted development clients and shared-cache behavior.
They do not attest against modified clients. Ordinary standalone readiness and
WebUI tools do not require generated markers.

The runtime also sends a heartbeat every two seconds and logs server-measured
heartbeat ages for Python middleware hang detection (over eight seconds without
a tick). Heartbeats are session-scoped, begin after readiness, reset on reload,
and are removed on disconnect. Update `nanos-middleware` alongside this package.
