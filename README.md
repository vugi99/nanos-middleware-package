# nanos-middleware-package

Development companion package for [nanos-middleware](https://github.com/vugi99/nanos-middleware). Provides runtime readiness, WebUI inspection, Lua evaluation, diagnostics, camera placement helpers, and client error forwarding.

## Setup

Add `middleware` to `Config.toml` (`[world].packages` on Nanos 1.158+, `[game].packages` on earlier versions). It has no package or asset requirements. Use it on development servers only: Lua and JavaScript evaluation are initiated through the local server console.

```toml
[world]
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

## Camera Placement Commands

For automated visual inspections and screenshot capture, `middleware` provides server console commands and a Lua API to position client cameras in free-cam mode (automatically unpossessing controlled characters if needed):

### Console Commands

- `camera_set <player_id> <x> <y> <z> [pitch] [yaw] [roll] [fov]`: Positions the specified player's camera at world coordinates `(x, y, z)` with orientation `(pitch, yaw, roll)` and optional FOV.
- `camera_lookat <player_id> <cam_x> <cam_y> <cam_z> <target_x> <target_y> <target_z> [fov]`: Positions camera at `(cam_x, cam_y, cam_z)` and automatically calculates the rotation to face `(target_x, target_y, target_z)` and optional FOV.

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

## Documentation

| Guide | Topics |
| --- | --- |
| [Readiness, Requests & WebUI](docs/readiness-and-webui.md) | Session challenge/readiness, `middleware_webui` limits, and local-page JS restrictions |
| [Build Verification & Heartbeats](docs/build-verification.md) | `middleware_verify_builds` protocol, cohort validation, and client heartbeat intervals |
| [Lua Diagnostics & Command Reports](docs/lua-diagnostics.md) | `middleware_command`, `client_lua_run`, protected reply transport, package-scoped eval, and `Middleware:ClientError` |
