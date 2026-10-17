# Implementation Plan: Protect Client Diagnostic Replies

- **Task**: [008](../tasks/008-protect-client-diagnostic-replies.md)

- **Created At**: 2026-10-16T09:58:43+00:00

- **Status**: Done

## Task Reference

- **Task File**: [Task 008](../tasks/008-protect-client-diagnostic-replies.md)
- **Task Number**: 008
- **Priority**: Medium
- **Planning baseline**: `610aa75132ee01c14bb3631b9175a391b0419863`; [source audit](../evidence/plans/008-planning-source-audit.md). Source inspection only; runtime acceptance remains unexecuted.

## Questions and Recommendations

- **Blocking Questions**: None. Explicit prerequisites below remain gates to implementation.
- **Important Questions**: None; implementation decisions below follow the ticket and current contracts.
- **Nice-to-have Questions**: None.

## Prerequisites

- This is `Packages/middleware` Task 008, not the Python nanos-middleware repository. Preserve the existing manager/runner wire contract.
- An owned managed runtime with at least one real middleware-ready client is required for final acceptance.
- No implementation dependency on Collider 071. Use current correlated manager command completion and retain its raw structured response.

## Context and Implementation Decisions

HandleClientLuaRequest evaluates arbitrary client Lua, then resolves Events.CallRemote again to send its result. Preserve a private function reference at Client/Commands.lua initialization and the reliable reply mode before evaluation. This intentionally protects a narrowly owned response capability; it does not cache the Events namespace or change package remote routing. Use a named internal sender, and retain session/request/player validation and current result bounds.

A synchronous sender exception cannot reach the server over a transport that has actually failed. Protect the send, retain one bounded request/session-tagged local diagnostic, use an existing independent error-forwarding channel only if verified to remain usable, and preserve the server's bounded timeout as failed/unverified. Never report delivery solely because pcall returned true. The primary acceptance path is a successful real response despite the public lookup being shadowed.

## Engine Assumptions

- **VERIFIED (source)**: The result send currently occurs after EvalSnippet via the mutable public lookup; the server rejects stale session/wrong player and bounds output before terminal completion.
- **VERIFIED (API/reference)**: Native client-to-server CallRemote receives event, reliability and arguments; the server receives Player first (`Events.json`, Context.md).
- **UNVERIFIED**: An initialization-captured native callable remains usable after reassignment of the public entry on the execution build. Step 3 begins with a real-client `runner.py exec` probe before relying on this behavior. Retain an exact pre-fix failure and post-fix manager response; mocked sends cannot prove this assumption.

## Implementation Steps

### Step 1: Write the shadowed-send and protocol regressions

**Goal**: Write the shadowed-send and protocol regressions.

**Files**: new `Client/Tests/ClientReplyTransportTests.lua`; `Server/Tests/RequestTests.lua`, `Server/Tests/FailureReportTests.lua`.

**Actions**: Add a testable sender seam limited to the private response path if required. First add a fixture whose evaluated body replaces Events.CallRemote, returns a sentinel, and leaves the replacement active through reply emission; restore the exact original function through guaranteed outer cleanup immediately afterward. Assert one reply with unchanged session, 32-hex request ID, success, bounded output and error-code positions. Cover string/table results, Lua compile/runtime failures, truncation, invalid request, stale session, duplicate reply and wrong player. Capture the pre-fix lost reply without treating intentional timeout as success.

**Verification**: `collider clientfile Packages/middleware/Client/Tests/ClientReplyTransportTests.lua` and `collider testfile Packages/middleware/Server/Tests/RequestTests.lua`; keep the poisoned window synchronous and bounded.

**Evidence**: Retain Step 1 commands, results, source revision, engine build and realm in `008-step-1.log` and copied report JSON under `evidence/tasks/`; Step 1 also retains separate `008-red.log` and `008-green.log` where an actual regression fails then passes. Index every capture and cite its exact link during execution.

### Step 2: Preserve the response function before evaluation

**Goal**: Preserve the response function before evaluation.

**Files**: `Client/Commands.lua`; `Client/Diagnostics.lua` only if diagnostic retention is needed.

**Actions**: Capture only the owned native function and reliability value at initialization, before arbitrary diagnostic code can run. Route the existing response through a named private helper, with the same event and payload ordering. Guard the actual invocation for synchronous errors; retain a bounded local failure diagnostic tied to request/session without recursively using the compromised public lookup. Do not globally replace Events.CallRemote or extend access to arbitrary event names. Keep validation before evaluation and avoid widening accepted payload limits.

**Verification**: Rerun the focused client regressions: the intercepted public function must not receive the result send, while the private seam sees exactly one correctly shaped result. Validate restoration after assertion failure and skip.

**Evidence**: Retain Step 2 commands, results, source revision, engine build and realm in `008-step-2.log` and copied report JSON under `evidence/tasks/`; Step 1 also retains separate `008-red.log` and `008-green.log` where an actual regression fails then passes. Index every capture and cite its exact link during execution.

### Step 3: Prove correlated completion with a real managed client

**Goal**: Prove correlated completion with a real managed client.

**Files**: client regression fixture; existing `Server/Commands.lua` receiver.

**Actions**: First run an owned live captured-function probe to verify the native callable remains usable while the public entry is shadowed. Then submit a manager-correlated client_lua_run that shadows the public entry through handler completion. Use a named fixture-installed wrapper to restore the original in a guaranteed post-handler finally block, or a bounded next-tick cleanup backed by the captured timer function and an owned-session recovery path. Await the exact request result; inspect request/session/player, output and terminal outcome in the raw manager response and server report. Send a follow-up normal request without client restart. Also test stale-session rejection and bounded Lua-error/truncation results. Restore all seams before broader tests.

**Verification**: Use runner.py exec through the owned manager runtime for probes and its structured client_lua_run diagnostic API for acceptance; retain the exact installed-tool invocation and request ID in evidence. A printed sentinel or pcall success alone is insufficient.

**Evidence**: Retain Step 3 commands, results, source revision, engine build and realm in `008-step-3.log` and copied report JSON under `evidence/tasks/`; Step 1 also retains separate `008-red.log` and `008-green.log` where an actual regression fails then passes. Index every capture and cite its exact link during execution.

### Step 4: Document response ownership and validate the existing suite

**Goal**: Document response ownership and validate the existing suite.

**Files**: `README.md`, new `nat-tests.json`, existing command tests.

**Actions**: Declare ptest and each selected client/server file in nat-tests.json, including empty fixture lists, before freezing. Document that diagnostic result sends use an initialization-owned function and that transport failure remains unverified until server correlation completes. Run existing ClientEvalTests, ClientCommandOutputTests, ClientErrorForwardingTests, RequestTests and FailureReportTests, then ordinary ptest with a real client. Keep Python manager protocol changes out of scope unless a reproduced incompatibility requires a separately scoped change.

**Verification**: `collider ptest middleware --session-id middleware-008-full-a`; compare actual normal/error/truncated reply schema with the pre-change contract.

**Evidence**: Retain Step 4 commands, results, source revision, engine build and realm in `008-step-4.log` and copied report JSON under `evidence/tasks/`; Step 1 also retains separate `008-red.log` and `008-green.log` where an actual regression fails then passes. Index every capture and cite its exact link during execution.

## File Changes Summary

The **Files** lists in Steps 1–4 define the scoped changes. Existing files are modified in place. Files explicitly marked new are created only for meaningful regression coverage. Add selected suite declarations to `nat-tests.json` before isolated verification; test tools and fixtures remain outside production requirements. No implementation code is changed by this plan.

## Testing Strategy

- **Configuration**: Collider persistent regressions with tests first; run relevant existing tests. Lua lint is enabled. Client coverage is enabled and must be reported by actual roster and side.
- **Preflight**: Declare `ptest` and exact `testfile:<path>` / `clientfile:<path>` suites in `nat-tests.json`. Run `python3 nanos-agent-tools/scripts/nat-test-inputs.py --package Packages/middleware --name middleware --server-root . --suite ptest` and focused `--suite testfile --file <package-relative-path>` / `--suite clientfile --file <package-relative-path>` selections before freezing. Save outputs as `evidence/tasks/008-inputs-<selection>.json` and compare runtime package/content/revision provenance.
- **Runtime**: Read nanos-middleware operational instructions before execution. For isolated verification create and own a manager session using a dedicated configuration and the preflight mappings; retain the exact session handle and raw responses. The commands above are game-console payloads sent through that owned runtime. Use `runner.py exec` only against the explicitly owned standalone runtime supported by those instructions; never silently fall back from a managed session to the singleton. Replace only the owned session when its frozen closure changes.
- **TDD**: Preserve actual focused pre-fix failure and post-fix passing output under `evidence/tasks/`, with exact report JSON. If a baseline already passes, record it honestly. No tests or runtime probes were executed as part of planning.
- **Completion**: Until Collider 071 is available, register existing completion waits before dispatch and correlate report IDs through captured output. When it is available use its exact invocation marker. A finish banner alone cannot establish success: inspect report outcome, error/skip details and expected client coverage.
- **Lint**: `python3 nanos-agent-tools/scripts/nat-lint.py --package Packages/middleware --name middleware --session-id <owned-handle> --token-env NANOS_MANAGER_TOKEN --evidence Packages/middleware/.agents/NAT/evidence/tasks/008-lint.json` for managed frozen dependencies. Keep credentials out of records. Standalone verification may omit managed flags as documented.
- **Evidence audit**: `python3 nanos-agent-tools/scripts/nat-evidence-index.py Packages/middleware/.agents/NAT --kind package --rebuild`, then `--check`. Resolve exact evidence links from this plan using `../evidence/tasks/`. Screenshots are unnecessary for these protocol/resource assertions; retain structured logs and reports.

## Risk Assessment

- Shared-state test seams can affect neighboring consumers: register exact restoration before executing assertions and verify unrelated resource identities survive.
- Mocked success cannot establish native behavior: complete each UNVERIFIED live probe before relying on it; missing clients/runtime remain an explicit execution blocker.
- Source or frozen dependency drift can invalidate results: retain provenance and deliberately recreate only the owned runtime when its closure changes.

## Estimated Time

- **Estimated Time**: 3–5 hours, excluding prerequisite resolution and runtime provisioning.

## Implementation Notes

- `Client/Commands.lua` captures the native `Events.CallRemote` callable and `Reliability.Reliable` at module load, before any evaluated body runs, and routes every diagnostic result through the named private helper `Middleware.Diagnostics.SendClientLuaResult`. Replacing the public entry (for example with `rawset(Events, "CallRemote", ...)`, the only write that reaches the engine table) no longer removes the reply. The public namespace is never replaced, and session, request-ID, payload and truncation validation is unchanged.
- The client regressions reach the private path through the `Middleware.Diagnostics.ClientReplySender` seam, which stays nil in production; the captured callable remains the only production sender, and no arbitrary event name gained a protected route.
- A rejected send retains one bounded request/session-tagged record (`Middleware.Diagnostics.GetClientReplyFailure()`), attempts a single `Middleware:ClientError` notice over the same captured transport, and returns `false`; the server's ten-second missing-reply failure remains the operator contract, so an unverified command is never reported as successful.
- `Server/Commands.lua` extracts `Middleware.Diagnostics.AcceptClientLuaReply` so session/request/player correlation, duplicate rejection, error-code mapping and output bounds are directly testable. `HandleClientLuaResult` keeps its wire behavior and now also rejects a report whose ID differs from the request.
- `README.md` documents the owned reply channel and the restoration expectation for probes; `nat-tests.json` declares `ptest` plus the selected server and client files.

## Execution Report

- **Execution Context**: Implemented on 2026-10-16 in worktree `nat/w4-middleware/008-tasks` with an owned managed session (editable `middleware` source, one light client). Planning source inspection remains the baseline above; the rows below record the executed work.

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Planning source inspection | Read ticket, applicable rules, selected code and local engine references | Current implementation and scope recorded | [008-planning-source-audit.md](../evidence/plans/008-planning-source-audit.md) | Static inspection only; not an acceptance result |
| Focused shadowed-reply and protocol regressions (RED) | collider clientfile Packages/middleware/Client/Tests/ClientReplyTransportTests.lua; collider testfile Packages/middleware/Server/Tests/FailureReportTests.lua | Pre-fix: client suite 1 pass/5 errors; the shadowed body's replacement received the result send and the correlated reply was lost. Server suite 1 pass/3 errors because the correlation helper did not exist. | [008-red-clientfile-reply-transport.json](../evidence/tasks/008-red-clientfile-reply-transport.json), [008-red-testfile-client-replies.json](../evidence/tasks/008-red-testfile-client-replies.json) | Collider clientfile has no correlated session marker; reports were diffed and read from the owned session root. |
| Owned reply transport and server reply correlation (GREEN) | collider clientfile Packages/middleware/Client/Tests/ClientReplyTransportTests.lua; collider testfile Packages/middleware/Server/Tests/FailureReportTests.lua; collider testfile Packages/middleware/Server/Tests/RequestTests.lua | Client 6 passes/0 errors; FailureReportTests 4 passes/0 errors; RequestTests 10 passes/0 errors. The shadowed public entry never carried the reply and exactly one correctly shaped reply reached the private seam. | [008-green-clientfile-reply-transport.json](../evidence/tasks/008-green-clientfile-reply-transport.json), [008-green-testfile-client-replies.json](../evidence/tasks/008-green-testfile-client-replies.json), [008-green-testfile-request-tests.json](../evidence/tasks/008-green-testfile-request-tests.json) | None |
| Real managed client regression with a shadowed public reply path | manager execute_command client_lua_run 'local native = Events.CallRemote; rawset(Events, "CallRemote", function() end); Timer.SetTimeout(function() rawset(Events, "CallRemote", native) end, 400); return ...' | Pre-fix the request ended COMMAND_END ok=false with 'Client diagnostic timed out; missing replies remain unverified'; post-fix the same shadowed request ended ok=true with the sentinel output, the follow-up request needed no client restart, and compile-error and truncation contracts stayed intact. | [008-red-manager-shadow.json](../evidence/tasks/008-red-manager-shadow.json), [008-red-manager-shadow-followup.json](../evidence/tasks/008-red-manager-shadow-followup.json), [008-green-manager-shadow.json](../evidence/tasks/008-green-manager-shadow.json), [008-green-manager-after-shadow.json](../evidence/tasks/008-green-manager-after-shadow.json), [008-green-manager-compile-error.json](../evidence/tasks/008-green-manager-compile-error.json), [008-green-manager-truncated.json](../evidence/tasks/008-green-manager-truncated.json) | Session-scoped stale-session rejection cannot be issued by the manager; it is covered by the client and server regressions. |
| Documentation and full suite | collider ptest middleware --session-id middleware-008-full-b | 111 passes, 0 errors, 0 skips (server 88/0/0, client 23/0/0); PTEST_SESSION_FINISH outcome=complete. README documents the initialization-owned reply channel for probes and operators. | [008-green-ptest-full-b.json](../evidence/tasks/008-green-ptest-full-b.json) | Local nanos-lint reports only the known unresolved-Collider undefined-global warnings; no warning remains in changed files. |
| Managed lint with frozen dependency provenance | nat-lint.py --package <worktree> --name middleware --session-id <owned-handle> --token-env NANOS_MANAGER_TOKEN | Diagnosis completed with no problems found across 23 files. | [008-lint-managed.json](../evidence/tasks/008-lint-managed.json) | Local npx nanos-lint still reports only the known unresolved-Collider undefined-global warnings because the dependency closure is not resolved locally. |

## Next Steps

- [x] Satisfy prerequisites and begin implementation via `code-task`.
- [x] Run focused regressions first, implement the scoped changes, and retain actual results.
- [x] Complete existing-suite, native and lint verification; update this report and indexes.
