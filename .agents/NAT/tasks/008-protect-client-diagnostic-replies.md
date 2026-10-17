## Title

- **Priority**: Medium

- **Created At**: 2026-10-16T08:43:24+00:00

- **Status**: Done
Protect Client Diagnostic Replies

## Objective
Keep a correlated `client_lua_run` reply available when the evaluated client code temporarily replaces the global `Events.CallRemote` entry. A diagnostic probe can currently shadow the native call used to return its own result, leaving the manager waiting on a client that is still running.

## Functional Specifications

1. Capture or otherwise preserve the middleware-owned response path before arbitrary client Lua executes, so replacing the public `Events.CallRemote` lookup does not silently remove the command reply.
2. Preserve the existing runtime-session, request-ID, player, result, truncation, and error-code correlation and validation.
3. If a reply cannot be sent, retain a bounded server-visible diagnostic that identifies the request and failure; never report an unverified command as successful.
4. Restore any temporary test seam in guaranteed cleanup and keep normal client/server event routing unchanged.
5. Document the response-channel behavior for package probes and middleware operators.

## Acceptance Criteria

- [x] A client diagnostic that shadows `Events.CallRemote` during its Lua body still returns a correlated result through the middleware-owned path, or fails promptly with a specific transport error.
- [x] Normal `client_lua_run` success, Lua failure, output truncation, and stale-session rejection retain their current contracts.
- [x] Persistent Collider tests cover the shadowed remote-call case and verify request correlation and cleanup.
- [x] A focused managed-session regression with a real client proves the manager receives the terminal response without waiting for a client restart.
- [x] Focused tests are written and run before implementation; failure and passing captures are stored under `.agents/NAT/evidence/tasks/`, indexed in its `INDEX.md`, and cited by exact filename in the task or linked plan.
- [x] Changed Lua passes configured lint and server/client validation.

## Implementation Notes

- The reply path captures the native `Events.CallRemote` callable and `Reliability.Reliable` at `Client/Commands.lua` load and sends through the named `Middleware.Diagnostics.SendClientLuaResult` helper. A probe can only replace the engine entry with `rawset`, and a captured callable survives that replacement; the `Events` namespace itself is neither cached nor replaced.
- `Middleware.Diagnostics.ClientReplySender` is the nil-in-production seam that lets the client regressions observe the private path; it does not widen the events a reply can target.
- A rejected send retains `Middleware.Diagnostics.GetClientReplyFailure()` (request ID, session, bounded reason), attempts one `Middleware:ClientError` notice over the same owned transport, and returns `false`. Server correlation and its ten-second missing-reply failure remain the only source of verified completion.

## Guidance

### File Locations

- `Client/Commands.lua` — receives and executes client diagnostics and emits `Middleware:ClientLuaResult`.
- `Server/Commands.lua` — correlates client replies with the active command.
- `Server/Tests/` and client test fixtures — persistent protocol regression.

Prefer preserving the middleware-owned native response function at initialization or using a dedicated internal response path. Keep payload bounds and request ownership checks in place.

## Questions for the Implementer

None.

### Evidence Registration 2026-10-16T13:20:15+00:00

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Failure capture | collider clientfile Packages/middleware/Client/Tests/ClientReplyTransportTests.lua; collider testfile Packages/middleware/Server/Tests/FailureReportTests.lua; collider testfile Packages/middleware/Server/Tests/RequestTests.lua; collider ptest middleware --session-id middleware-008-full-b | Client shadowed-reply regressions 6 passes/0 errors; server reply-correlation suites 4/0 and 10/0; real managed client shadowed request returned ok=true through the owned channel with follow-up, compile-error and truncation contracts intact; full ptest 111 passes, 0 errors, outcome=complete; managed lint clean across 23 files. | [008-red-manager-shadow.json](../evidence/tasks/008-red-manager-shadow.json) | See artifact and owning execution report |
| Passing capture | collider clientfile Packages/middleware/Client/Tests/ClientReplyTransportTests.lua; collider testfile Packages/middleware/Server/Tests/FailureReportTests.lua; collider testfile Packages/middleware/Server/Tests/RequestTests.lua; collider ptest middleware --session-id middleware-008-full-b | Client shadowed-reply regressions 6 passes/0 errors; server reply-correlation suites 4/0 and 10/0; real managed client shadowed request returned ok=true through the owned channel with follow-up, compile-error and truncation contracts intact; full ptest 111 passes, 0 errors, outcome=complete; managed lint clean across 23 files. | [008-lint-managed.json](../evidence/tasks/008-lint-managed.json) | See artifact and owning execution report |
