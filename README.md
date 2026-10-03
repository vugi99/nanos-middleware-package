# nanos-middleware-package

Development companion package for [nanos-middleware](https://github.com/vugi99/nanos-middleware). Required for NAT runtime readiness and agent WebUI inspection. `agent-tools` is optional and highly recommended for Lua evaluation and diagnostics.

## Setup

Add `middleware` to `Config.toml` `[game].packages`. It has no package or asset requirements. Use it on development servers: JavaScript evaluation is initiated through the local server console and executes in the selected client's WebUI.

```toml
[game]
packages = ["middleware", "agent-tools"]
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

Player IDs come from server connection diagnostics; UI IDs come from `webui list` and can change after reload. Native window handles come from `windows list`; use the tracked launcher PID from `client status` for `--pid`, rather than the window-owner PID. A full client is required for a game render screenshot; light clients still support CEF inspection and native DevTools windows. Windows screenshots require Windows Python; WSL can select it with `NAT_WINDOWS_PYTHON`.

## Readiness and requests

A session challenge/acknowledgment produces `[middleware] Player ready: <name> (ID: <id>)`. Package reload resets readiness and creates a new session; wait again before sending client work. Readiness confirms package code and a local player, while each WebUI has its own ready state.

`middleware_webui <hex-json>` is the server console transport for the Python CLI. Requests select one player and UI and use unique IDs; replies must match the player, request and package session. JavaScript expressions await promises, return JSON values, and report serialization errors explicitly. Expression limit: 8192 UTF-8 bytes, console payload: 9000 decoded bytes, reply: 16384 UTF-8 bytes. Client JavaScript requests expire after 8 seconds and server requests after 10 seconds; CLI defaults to 15 seconds. DOM inspection returns at most 6000 HTML characters; listings return at most 128 instances.

## Tests

With optional `collider` loaded:

```sh
python3 nanos-middleware/scripts/runner.py exec 'collider ptest middleware' --wait-for 'Summary:'
nanos-lint check Packages/middleware
```

JavaScript inspection/evaluation is restricted to pages the engine considers local. Listing and native DevTools access remain available for other pages; the CLI reports the engine error when evaluation is disallowed.

## Managed package build verification

`nanos-session-manager` stages a generated `Shared/ManagerBuild.lua` in every
selected package and issues `middleware_verify_builds <hex-json>` after a fresh
client-ready checkpoint. The JSON request contains a 32-character nonce `id` and
`builds` mapping canonical package names to 64-character content hashes.

The client loads each downloaded marker through `Package.LoadFile` and replies
with its actual manifest. The server accepts each response only from a requested
player in the current readiness run, compares every selected hash, and logs
`Builds verified: <nonce> (ID: <id>)` once per successful player. Unknown/stale
responses cannot create requests or execute server code. Pending requests expire
after ten seconds. A mismatch produces an explicit error; the manager never
substitutes an older ready/build line for this verification.

These checks diagnose trusted development clients and shared-cache behavior.
They do not attest against modified clients. Ordinary standalone readiness and
WebUI tools do not require generated markers.
