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

With optional `collider` loaded:

```sh
python3 nanos-middleware/scripts/runner.py exec 'collider ptest middleware' --wait-for 'Summary:'
nanos-lint check Packages/middleware
```

JavaScript inspection/evaluation is restricted to pages the engine considers local. Listing and native DevTools access remain available for other pages; the CLI reports the engine error when evaluation is disallowed.

The runtime also sends a heartbeat every two seconds and logs server-measured
heartbeat ages for Python middleware hang detection (over eight seconds without
a tick). Heartbeats are session-scoped, begin after readiness, reset on reload,
and are removed on disconnect. Update `nanos-middleware` alongside this package.
