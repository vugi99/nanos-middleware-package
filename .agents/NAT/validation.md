# Agent DevTools validation — 2026-09-29

## Environment

Windows 11 client launched from WSL Debian, nanos world client/server 1.157.1, Chromium 151, Windows Python 3.14. Production runner and new middleware package were exercised. The retained observation fixture's agent-tools dependency was removed before the independent session; the server log confirms only middleware, collider, observation fixture and default map were loaded.

## Results

| Check | Result |
|---|---|
| Fresh client readiness without agent-tools | PASS — middleware challenge/ack logged player ID 1 |
| Package reload readiness without agent-tools | PASS — reset then new acknowledgment, same player ID |
| Light list, DOM inspect, Promise eval | PASS — UI ID 2147483648; document complete; awaited result 42 |
| Null result and unsupported function value | PASS — JSON null preserved; function explicitly rejected |
| Nonresolving Promise | PASS — explicit JavaScript timeout after eight seconds |
| Missing player/UI and stale UI after reload | PASS — error envelopes and nonzero CLI exits |
| Light native DevTools screenshot | PASS — 640×650; no game render window correctly reported |
| Full native game screenshot | PASS — 976×679 with borders, rendered 960×640 UI and color/canvas pattern |
| Full native DevTools screenshot and close | PASS — 640×650; close request completed |
| Full reload | PASS — UI ID changed to 2147483650; old ID rejected |
| Middleware collider tests | PASS — 5 passes, 0 errors, 0 skips |
| Python regressions | PASS — final complete run: 198 tests, no failures or skips, including all six IPC lifecycle tests |
| Existing agent-tools collider tests | PASS — 48 passes, 0 errors (40 server, 8 client); empty WebUI list returns [] |
| nanos-lint 3.2.0 / LuaLS 3.19.1 | PASS — no problems in middleware |

The first full Python run inside the filesystem sandbox failed four IPC lifecycle checks because local sockets were restricted. Rechecking outside the sandbox passed. Existing subprocess ResourceWarnings are emitted by the test harness but did not fail assertions.

## Retained evidence

- `Packages/spike-agent-observation/Host/middleware-live-results.log`: independent light/full runtime session, requests, timeout, reload and collider results.
- `Packages/spike-agent-observation/Host/middleware-light-devtools.png`
- `Packages/spike-agent-observation/Host/middleware-full-game.png`
- `Packages/spike-agent-observation/Host/middleware-full-devtools.png`

## Origin investigation

The native inspector reported a local-file unique-origin warning while the page still rendered. Computed red CSS was `rgb(255, 0, 0)` and clicking through the JS bridge changed the counter to `Clicks: 1`. Separate fetch requests for Index.html and Index.css failed. An isolated lowercase canonical-path probe is retained separately under `Packages/spike-webui-origin`.

The final middleware lint check also passed using default LuaLS selection, without --luals-version. The existing agent-tools package reports 13 pre-existing LuaLS warnings; removing readiness introduced no new warnings. Authored canonical-path UI sources passed shared NAT ESLint.

Ruff 0.16.9 (the exact middleware CI pin) passed across scripts after import ordering and first-party module configuration were updated. Runtime processes were stopped and the original server configuration restored with middleware added; retained fixtures remain on disk.
