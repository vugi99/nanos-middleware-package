# nanos-middleware-package

Development companion package for [nanos-middleware](https://github.com/vugi99/nanos-middleware). Required for NAT runtime readiness and agent WebUI inspection. `middleware` also owns Lua evaluation, diagnostics, and client error forwarding. `agent-tools` is a compatibility shim for existing package APIs.

## Setup

Add `middleware` to `Config.toml` `[game].packages`. It has no package or asset requirements. Use it on development servers: JavaScript evaluation is initiated through the local server console and executes in the selected client's WebUI.

```toml
[game]
packages = ["middleware"]
```

```sh
python3 nanos-middleware/scripts/runner.py signals wait --client-ready
python3 nanos-middleware/scripts/runner.py webui list --player 1
python3 nanos-middleware/scripts/runner.py webui inspect --player 1 --ui 2147483648
python3 nanos-middleware/scripts/runner.py webui eval --player 1 --ui 2147483648 --expression 'document.title'
python3 nanos-middleware/scripts/runner.py webui open-devtools --player 1 --ui 2147483648
python3 nanos-middleware/scripts/runner.py windows list
python3 nanos-middleware/scripts/runner.py windows screenshot --kind devtools --output /tmp/devtools.png
```

Player IDs come from server connection diagnostics; UI IDs come from `webui list` and can change after reload. Native window handles come from `windows list`; use the tracked client PID (Shipping process when available) from `client status` for `--pid`, rather than the window-owner PID. A full client is required for a game render screenshot; light clients still support CEF inspection and native DevTools windows. Windows screenshots require Windows Python; WSL can select it with `NAT_WINDOWS_PYTHON`.

## Readiness and requests

A session challenge/acknowledgment produces `[middleware] Player ready: <name> (ID: <id>)`. Package reload resets readiness and creates a new session; wait again before sending client work. Readiness confirms package code and a local player, while each WebUI has its own ready state.

`middleware_webui <hex-json>` is the server console transport for the Python CLI. Requests select one player and UI and use unique IDs; replies must match the player, request and package session. JavaScript expressions await promises, return JSON values, and report serialization errors explicitly. Expression limit: 8192 UTF-8 bytes, console payload: 9000 decoded bytes, reply: 16384 UTF-8 bytes. Client JavaScript requests expire after 8 seconds and server requests after 10 seconds; CLI defaults to 15 seconds. DOM inspection returns at most 6000 HTML characters; listings return at most 128 instances.

## Camera Placement Commands

For automated visual inspections and screenshot capture, `middleware` provides server console commands and a Lua API to position client cameras in free-cam mode (automatically unpossessing controlled characters if needed):

### Console Commands
- `camera_set <player_id> <x> <y> <z> [pitch] [yaw] [roll] [fov]`: Positions the specified player's camera at world coordinates `(x, y, z)` with orientation `(pitch, yaw, roll)` and optional FOV.
- `camera_lookat <player_id> <cam_x> <cam_y> <cam_z> <target_x> <target_y> <target_z> [fov]`: Positions camera at `(cam_x, cam_y, cam_z)` and automatically calculates the rotation to face `(target_x, target_y, target_z)` with optional FOV.

```sh
# Example: position Player 1's camera looking down at scene center
camera_lookat 1 500 0 350 200 0 100 85

# Example: set camera coordinates directly
camera_set 1 300 -250 150 0 90 0 90
```

### Lua Server API
- `Middleware.SetPlayerCamera(player, loc, rot, fov)`: Unpossesses any character and sets location, rotation, and FOV on `player`.
- `Middleware.LookAtTarget(player, cam_loc, target_loc, fov)`: Calculates look-at rotator from `cam_loc` to `target_loc` and applies it to `player`.

## Tests

Run these checks against a real Nanos World server with `middleware` loaded and a connected client. Wait for the fresh `client-ready` signal before running Collider so both server and client suites execute:

```sh
python3 nanos-middleware/scripts/runner.py exec 'collider ptest middleware' --wait-for 'Testing Session Finished'
nanos-lint check Packages/middleware
```

JavaScript inspection/evaluation is restricted to pages the engine considers local. Listing and native DevTools access remain available for other pages; the CLI reports the engine error when evaluation is disallowed.

## Managed package build verification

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

## Lua diagnostics and command reports

Middleware owns `lua_run`, `client_lua_run`, `dump_table`, `dump_special`, `list_packages`, `list_players`, `list_entities`, `server_stats`, client-side dumps/stats, and client error forwarding. The `Middleware.Diagnostics` API replaces `AgentTools`; the optional agent-tools shim preserves existing API names.

`middleware_command <hex-json>` accepts `{id, command, args}` with a 32-character lowercase hex ID. Requests are limited to 32 string arguments and 8192 UTF-8 argument bytes. Each emits `COMMAND_BEGIN <id> <command>` and one `COMMAND_END <id> <json>` result with `ok`, `status`, bounded output and truncation. Errors are failed results. Unknown commands fail explicitly. Python `Runtime.execute_report()` constructs and awaits these requests for diagnostic commands.

`client_lua_run [player_id|all] <code>` captures the exact middleware-ready player cohort. Replies must match request ID, player and middleware reload session; duplicates and stale replies do not count. A missing reply fails after 10 seconds. Reports include each player's result; these player IDs do not establish Windows process attribution. At most 16 players and 32 requests are retained. Native engine commands return dispatch evidence; an optional fresh log wait provides observed evidence.

Client diagnostic results travel over the native client-to-server call captured when the client module loads, not through a fresh `Events.CallRemote` lookup after the snippet runs. A probe whose body replaces the public entry with `rawset(Events, "CallRemote", ...)` therefore no longer removes its own correlated reply: the result still reaches `Middleware:ClientLuaResult` with the same session, request ID, payload bounds, truncation flag and error codes. When the owned transport itself rejects a send, the client retains one bounded request/session-tagged failure readable through `Middleware.Diagnostics.GetClientReplyFailure()`, attempts a single `Middleware:ClientError` notice over the same transport, and keeps the ten-second missing-reply failure as the operator contract; a send is never reported as verified success. Probes that shadow the public entry should restore the exact original function afterwards, for example with a bounded `Timer.SetTimeout` cleanup, because unrelated client traffic such as readiness, heartbeats and error forwarding still resolves through that public lookup.

Lua snippets execute in middleware's package environment by default. Scoped diagnostic probes require the target package's explicit `Package.Export("_" .. Package.GetName() .. "_ENV", _ENV)` and current loaded state; packages without a valid export return `PACKAGE_NOT_LOADED`. This works under default Nanos 1.159.0 restrictions without registry access. The agent-tools shim adds no duplicate subscriptions.

Client runtime errors use the `Middleware:ClientError` versioned envelope. Missing context is printed as unknown; client capture and send times are identified as client clock values, and the server adds its own receipt time. Context for middleware-owned commands is captured when the command reports its failure. Expected test or probe errors are marked only when the owner explicitly calls `ReportExpectedClientError` inside `WithExpectedError`; native engine log callbacks remain ordinary runtime errors.

The server also accepts the original string-only `AgentTools:ClientLoadError` event and the `Middleware:ClientLoadError` alias. Both routes validate bounded strings, use the same per-player throttle as structured records, and retain neutral runtime wording. Keep the server upgraded before clients during rollout. New clients sending `Middleware:ClientError` to an older server are unsupported. Existing consumers of the original AgentTools event keep their string payload contract; consumers that need structured records should subscribe to `Middleware:ClientError`.

Failed `COMMAND_END` reports include `code="LUA_COMPILE_ERROR"` or
`code="LUA_RUNTIME_ERROR"` for evaluated snippets, and preserve the bounded original
error text. Client failures carry the same distinction. Python eval and diagnostic
exec wait for this correlated terminal report before waiting for success output.

During Lua evaluation, direct `Package.LoadFile` and `.lua` `Package.Require` calls use a local checked API. Engine loader errors and C loader placeholders return `LUA_COMPILE_ERROR`; the original native compiler details remain in the command log. Engine APIs outside evaluation retain their normal behavior. Direct `.lua` require calls in snippets preflight through `LoadFile` before the native require cache is consulted: cached imports require the source file to remain compilable, and relative paths resolve in the middleware evaluation environment. Use explicit package paths for these probes. This follows the [Package loading API](https://docs.nanos-world.com/docs/scripting-reference/static-classes/package).

Historical `007-wsl-live.json` does not record source revisions or digests. It cannot establish revision-specific validation. Current live capture records source commits/content digests; live engine and Windows follow-up is tracked in [issue #2](https://github.com/vugi99/nanos-middleware-package/issues/2).
