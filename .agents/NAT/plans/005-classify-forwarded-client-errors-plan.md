# Implementation Plan: Classify Forwarded Client Errors

## Task Reference
- **Task File**: [005-classify-forwarded-client-errors.md](../tasks/005-classify-forwarded-client-errors.md)
- **Task Number**: 005
- **Priority**: Medium

## Ownership and Review Status

- **Package**: middleware
- **Status**: Done
- **Original Task**: agent-tools 005 (ID retained; transferred on 2026-10-09).
- **Required Review**: Completed; all owning findings independently verified — [review](../reviews/tasks/002-classify-forwarded-client-errors.md).
- **Review Scope**: Verify the migrated `Middleware.Diagnostics` implementation, server/client regressions, command reporting and compatibility contracts. Historical agent-tools captures remain unchanged and do not establish acceptance of the middleware migration.

Use new, distinct evidence filenames for middleware verification; the original agent-tools captures referenced below are historical and must not be overwritten.

## Questions and Recommendations

### Blocking Questions
None. Runtime probes below are implementation gates, not requests for approval.

### Important Questions
None. Adopt the bounded schema, explicit expected-error ownership and compatibility policy below.

### Nice-to-have Questions
None.

## Prerequisites
- [x] Existing error selection, forwarding and formatting [from task 003 Steps 1–3] — implemented; see [legacy plan](../../../../agent-tools/docs/plans/003-surface-client-load-errors-plan.md).
- [x] Server/client regression suites [from task 004] — implemented; `Shared/Collider.lua` discovers both sides via wildcard patterns.
- [x] For runtime verification, a ready client, Collider and nanos-middleware must be available. Use the nanos-middleware skill before executing probes; do not manipulate game processes directly. Unavailable clients block live verification, not deterministic regression work.
- No dependency on clogs-bridge. Its presence is required only for the coexistence check.

## Ownership and Diagnostic Contract

middleware owns a narrow development error surface: error-level native logs and explicit command/test/probe diagnostics. clogs-bridge owns general logging, filtering, stacking, file persistence and log sessions. Do not change clogs-bridge source, manifests, remote contracts, settings or capture state; do not call its private helpers. Both packages may observe the same native entry. This task does not promise global deduplication or a shared logger.

Proposed new remote route: `Middleware:ClientError`, carrying one versioned envelope:

```lua
{ version = 1, sent_at_ms = ..., entries = {
    { text = ..., severity = "ScriptingError", captured_at_ms = ...,
      sequence = ..., origin = "runtime", expected = false,
      execution_id = ..., command = ..., scope_id = ..., package_name = ...,
      truncated = false }
} }
```

- Required fields: bounded text, canonical error severity, finite nonnegative integer capture time and sequence, origin from `runtime`, `load`, `reload`, `command`, `test` or `probe`, and boolean flags. Optional context fields are short bounded strings. Missing context displays as unknown, rather than using the current server probe. Capture an immutable context snapshot with each entry.
- `captured_at_ms` is the client LogEntry callback/report time, not a proven engine occurrence timestamp. Preserve a timestamp already present in original text, but do not invent one. `sent_at_ms` is client send time; server adds `received_at_ms`. Label the client/server clock domains. Client/server clock skew prevents interpreting receipt minus capture as an authoritative delay.
- Preserve the original error text, including source file/line and traceback when provided. Native LogEntry exposes no separate package, location or stack fields. Do not label a callback stack captured in the forwarder as the original error stack. Middleware-owned evaluation already returns `debug.traceback`; retain it.
- Unknown native origin uses the neutral `Client runtime error` label. Load/reload labels require positively correlated, verified evidence. Being near a reload or containing an arbitrary error phrase is insufficient.
- Identity comes only from the server remote `player`: name and ID. Client metadata, including expected status, is reported diagnostic context, never authoritative proof of a passing test or successful reload.
- Preserve cooldown 5000 ms, maximum 5 entries per envelope and queue maximum 20 entries. Keep the **aggregate envelope text budget at 2000 bytes**, matching the current server text cap; distribute that budget across entries and retain each entry's metadata. Add a visible truncation suffix within this budget. Bound context fields to 128 bytes each, at most four optional context fields per entry, and reject unknown keys/non-flat values. Retain no full evaluated code string in metadata.
- Retain `Middleware:ClientLoadError` as a legacy **string-only** input, routed through the same validation/throttle and neutral formatter. Preserve `FormatClientLoadError(player_name, message)` as a deprecated callable wrapper, with intentionally corrected wording. Legacy strings have unknown capture/send/context, never fabricated metadata. New clients send only the new event; no double-send. Upgrade server before clients (normal package reload), and document that new clients paired with an older server are unsupported. External legacy string consumers keep their original event contract; consumers needing new records must subscribe to the new route.

Expected errors use an explicit callback/report scope, such as `Middleware.Diagnostics.WithExpectedError(context, callback, ...)`, and a directly callable reporting helper. Mark only the error captured from that supplied callback or explicitly reported under its token. Ordinary engine LogEntry callbacks always default to genuine/unknown; do not inherit a process-wide expected flag, infer expectation from text, or suppress all logs during tests. Restore prior scoped state on success/failure and clear tokens on unload/session completion; nested scopes restore their parent. Start with synchronous scopes; asynchronous callbacks need explicit ownership tokens and completion/invalidation, not inferred timer order. No changes to Collider internals are required: probes/test callers opt into this API. Expected reports remain visible as expected diagnostics; unrelated errors retain normal error output.

## Engine Assumptions

Local sources: [verified behaviors](../../../../../nanos-docs-ai/verified_engine_behaviors.md), [Console API](../../../../../nanos-docs-ai/official/api/StaticClasses/Console.json), [Client API](../../../../../nanos-docs-ai/official/api/StaticClasses/Client.json), [Package API](../../../../../nanos-docs-ai/official/api/StaticClasses/Package.json), and [logging guide](../../../../../nanos-docs-ai/official/docs/docs/core-concepts/scripting/debugging-and-logging.mdx).

| Assumption | Status | Evidence / first verification |
| --- | --- | --- |
| Console class subscription receives LogEntry; custom Events.Subscribe is unsuitable | VERIFIED | verified behaviors §3 |
| First-join local player is nil; reload has an existing local player; defer remote sending until readiness | VERIFIED | verified behaviors §4 |
| Connected clients need reload to receive edits; remote handler receives sending Player | VERIFIED | verified behaviors §3–4 and local communication references |
| Timer callbacks expiring in the same tick have no guaranteed order | VERIFIED | verified behaviors, same-tick timer ordering |
| Client.GetTime provides epoch milliseconds, not the monotonic clock described by current comments | UNVERIFIED empirically | API documents epoch milliseconds. Step 1 probe logs client/server values against host UTC; no claim of synchronized clocks |
| Native runtime, console and syntax errors deliver original text/source/traceback, potentially after their producer returns | UNVERIFIED for metadata/timing | Step 1 probe records callback arguments and ordering. Legacy task 003 reports load-error capture, but does not establish metadata/timing in the verified-behavior file |
| Native logs expose reliable load/reload origin or execution ownership beyond text/type | UNVERIFIED | Step 1 probe. Default to unknown context/runtime classification unless reliable correlation is demonstrated |
| Structured records survive a real remote round trip, with readiness and reload cleanup as designed | UNVERIFIED for this schema | Step 1 transport probe and Step 5 lifecycle verification |

## Implementation Steps

### Step 1: Probe Runtime Metadata, Then Write Failing Regressions
**Goal**: Establish the engine boundary and reproduce wrong classification, lost context and unsafe payload handling before implementation.
**Files**: `Server/Tests/ClientLoadErrorTests.lua`; new `Client/Tests/ClientErrorForwardingTests.lua`; probe artifacts under `evidence/plans/`.
**Actions**:
1. First use `client_lua_run` and `lua_run` through middleware to install named temporary Console callbacks and a bounded temporary remote receiver. Capture actual callback argument count/type, text, timestamps and ordering around a Console.Error, caught evaluation failure, native callback failure and delayed timer error. Send one representative record envelope and inspect the server result. Remove subscriptions/timers after each probe.
2. Use a disposable fixture package for compile/load failure and first-join/reload observations; do not inject a syntax error into clogs-bridge or another production package. Restore/remove the fixture and verify a clean reload. Record whether metadata proves origin; retain the neutral fallback if it does not.
3. Record `005-metadata-probe.log` and `005-transport-probe.log`, actual engine version, execution sides and commands. Update the assumptions from observed evidence only. Newly verified facts may be recorded under the enabled verified-behavior workflow.
4. Add regressions for neutral formatting; severity, identity and distinct clock labels; old buffered context during a later probe; source/traceback retention and visible truncation; legacy strings; malformed records and shared route throttling.
5. Add deterministic client cases for nil player, queue identity, 5-entry batches, 20-entry overflow, per-entry metadata, 2000-byte aggregate budget, empty flush, multiple consecutive batches, quiet-period drainage and unload cleanup. Assert that a failed/deferred send does not collapse distinct entries into a joined string.
6. Add expected-scope cases: nested scopes, callback failure, completion/unload invalidation and an unrelated delayed engine error with identical text. Ensure only explicitly owned reports can be expected.
**Verification**: `collider testfile Packages/middleware/Server/Tests/ClientLoadErrorTests.lua` and `collider clientfile Packages/middleware/Client/Tests/ClientErrorForwardingTests.lua`. Record expected assertion failures separately from missing-symbol failures. If exposing existing local handlers is needed, make the minimal behavior-preserving extraction first, then capture failing behavioral assertions. Save `005-server-red.log` and `005-client-red.log`.

### Step 2: Define Bounded Records and Neutral Formatting
**Goal**: Preserve useful diagnostics and make unknown information explicit.
**Files**: `Shared/Diagnostics.lua`.
**Actions**:
- Add LuaLS record/envelope types, error configuration bounds and named directly testable normalize/validate/format helpers on Middleware.Diagnostics.
- Add `Middleware.Diagnostics.FormatClientError(identity, entry, sent_at_ms, received_at_ms)` and retain the legacy formatter wrapper. Format with constant format strings so percent signs in error text are data.
- Keep original text/traceback within the aggregate budget. Mark truncation clearly; render record metadata separately so truncation never erases identity, capture time or expectation status.
- Validate fixed enums, finite/ranged numbers, dense bounded arrays and bounded flat metadata; do not traverse arbitrarily nested client tables or stringify arbitrary values.
**Verification**: focused server regressions pass; capture `005-server-green.log` after Steps 2–4 complete. Tests cover unknown legacy times, unsupported versions, NaN/infinity, holes, oversized arrays/strings and adversarial metadata.

### Step 3: Preserve Client Context and Explicit Scope Ownership
**Goal**: Queue stable diagnostic records and prevent later scopes from relabeling old or unrelated errors.
**Files**: `Client/Diagnostics.lua`; `Shared/Diagnostics.lua` where side-independent scope helpers belong.
**Actions**:
- Expose named capture/flush/unload functions through Middleware.Diagnostics. Keep the Console subscription early and error-only.
- Snapshot capture time, canonical severity and sequence when queued. Add command/execution metadata only in Middleware-owned execution paths; native logs lacking reliable correlation remain unknown.
- Implement explicit expected callback/report scopes with guaranteed restoration using the existing testing/evaluation xpcall pattern. Do not monkey-patch Console or intercept another package's logger. Never treat a raw delayed log as expected merely because a scope was active when delivered.
- Keep structured entries intact until a player is ready; no concatenate-and-reinsert behavior. Set cooldown only on a nonempty successful send. Drain remaining batches by a single maintained cooldown timer, including after the producer goes quiet; flush on SpawnLocalPlayer readiness. Clear timer handles on expiry and teardown.
- Enforce queue/text/context budgets before network submission. Track bounded overflow counts and include a compact loss indication without replacing retained entry context.
- Send only `Middleware:ClientError`. Cleanup removes only Middleware-owned callbacks/timers/tokens; repeated teardown is safe.
**Verification**: focused client tests pass, including continuing drainage and unrelated errors. Capture `005-client-green.log`. Native timing assertions must use Step 1 findings rather than assuming synchronous LogEntry delivery.

### Step 4: Validate and Format on the Server
**Goal**: Show trusted source identity with bounded client diagnostic data and shared rate limiting.
**Files**: `Server/Diagnostics.lua`; server regression file.
**Actions**:
- Add named `Middleware.Diagnostics.HandleClientError(player, envelope)` and legacy `Middleware.Diagnostics.HandleClientLoadError(player, message)` adapters to one internal acceptance/output path.
- Validate player and payload before formatting. Apply one shared per-player cooldown across both routes, using server time only; neither client timestamp nor expected status bypasses throttling. Bound malformed-input warnings.
- Print neutral runtime errors or explicitly expected diagnostics, preserving source text; never classify load/reload from severity alone. Derive name/ID from the player; append server receipt time locally.
- Clean throttle state on disconnect and unload; weak-key entity associations avoid stale player-ID reuse. Use named directly callable lifecycle handlers.
**Verification**: focused handler tests demonstrate spoofed identity ignored/rejected, malformed payloads safely dropped and alternating legacy/new routes unable to double the permitted output. Save the final server green capture.

### Step 5: Run Regression and Coexistence Verification
**Goal**: Verify real transport, reload/readiness behavior and the clogs-bridge boundary.
**Files**: tests and evidence only; no clogs-bridge source changes.
**Actions**:
- Run `collider ptest middleware` with ready clients and wait for final server/client aggregate results, not just dispatch acknowledgement.
- Live positive controls: ordinary runtime error, explicit expected probe plus unrelated delayed failure, buffered entry created before a later command, burst larger than one batch followed by silence, fresh join, disconnect/reconnect and package reload. Record exact capture/send/receipt times and scope IDs.
- Run once with clogs-bridge absent using an isolated fixture/server configuration, then with both packages enabled. Verify middleware still surfaces errors independently and clogs-bridge keeps its configured capture/storage behavior. Duplicate observations of the same native error are allowed; verify there is no amplification, dependency, suppression or change to bridge payloads/settings.
- Run `collider ptest clogs-bridge` for existing coexistence regressions. Run `npx nanos-lint check .` from `Packages/middleware` after synchronizing the existing LuaLS configuration; WebUI lint does not apply because there is no WebUI change.
**Verification**: retain `005-agent-tools-suites.log`, `005-lifecycle.log`, `005-bridge-coexistence.log`, `005-clogs-bridge-suites.log` and `005-lint.log`. Any missing client/probe is recorded as unexecuted, not PASS.

### Step 6: Document the Public Diagnostic Contract
**Goal**: Explain error labels, timestamps, scope opt-in and compatibility to consumers.
**Files**: `README.md`; task/plan records and indexes.
**Actions**:
- Document one ordinary runtime record and one expected scoped probe, timestamp meanings, unknown native origin/context, byte limits/truncation, startup subscription gaps and dropped-overflow indication.
- Document legacy receiver/wrapper support and new event migration, including server-first upgrades. Explain the clogs-bridge ownership boundary and permitted duplicate observations.
- Fill this plan's Execution Report with actual commands/results and exact relative artifact links; maintain `evidence/plans/INDEX.md`. Update task/plan statuses only when implemented; synchronize the project board before the configured commit.
**Verification**: review README against observed output and check Markdown links and source/index consistency.

## File Changes Summary

### New Files
- `Client/Tests/ClientErrorForwardingTests.lua` — forwarding lifecycle, stable metadata and explicit expected-scope regressions.
- `evidence/plans/005-*.log` — actual future probe, TDD and integration results; no fabricated captures.

### Modified Files
- `Shared/Diagnostics.lua` — bounded schema/config, validation/formatting and legacy wrapper.
- `Client/Diagnostics.lua` — structured queue, explicit context/scopes and lifecycle cleanup.
- `Server/Diagnostics.lua` — validated new/legacy routes and unified throttling.
- `Server/Tests/ClientLoadErrorTests.lua` — corrected formatting contract, metadata and handler regressions.
- `README.md` — diagnostic API, timestamp interpretation, compatibility and ownership boundary.
- NAT task/plan/evidence indexes and selected project board — workflow records only.

`Shared/Collider.lua` already discovers new tests. Package.toml requires no new dependency. No clogs-bridge files are modified.

## Testing Strategy
- **Unit tests**: deterministic injected time/player/transport/output boundaries; strict schema and truncation; shared throttling; legacy adapter; queue progression; scope restoration. Restore mocks/listeners after failures.
- **Integration tests**: full manifest suites on both sides and real record transport, native-error capture, startup and reload lifecycle.
- **Manual / in-game verification**: textual runtime captures suffice; this task changes no visual interface. Probe raw native source/traceback availability instead of claiming formatting tests prove it.
- Effective configuration: Collider, test-first implementation, existing suites and Lua lint enabled. No code or runtime tests run in this planning session.

## Risk Assessment
- **Delayed LogEntry misattribution**: retain unknown native context and mark only explicit owned reports; do not use a global mode or arbitrary text matching.
- **Metadata obscures original diagnostics**: separate header/text budgets and visible truncation. The existing 2000-byte cap limits traceback retention; do not promise complete long traces.
- **Clock skew or wall-clock adjustment**: display clock domains; probe epoch semantics and clamp negative elapsed cooldown calculations conservatively. Do not assert monotonicity or timer FIFO order.
- **Partial load window**: early subscription reduces missed errors but cannot recover logs emitted before it exists. Do not promise capture for failures loading middleware itself.
- **Protocol migration**: keep legacy string input/wrapper and shared throttle; new clients require an upgraded server, with no automatic double-send.
- **Bridge overlap**: coexistence tests preserve independent ownership; cross-package log deduplication/storage integration is outside scope.

## Estimated Time
- **Estimated Time**: 6–9 hours, including runtime probes and both-side lifecycle tests.

## Implementation Notes
- **Test Summary**: End-of-session tests passed with 59 passes, 0 errors (Server: 46/0/0 - Client: 13/0/0).
- **Runtime Metadata Probe**: Demonstrated that runtime errors were previously forwarded and mislabeled as "Client load error". Live probes confirmed `Client.GetTime()` and `Server.GetTime()` report epoch milliseconds.
- **Envelope Delivery & Scopes**: Structured envelopes version 1 reliably transmit client error entries with individual capture timestamps, sequences, origins, and optional diagnostic context. `WithExpectedError` cleanly tags expected errors without altering normal LogEntry processing.

## Execution Report

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Step 1: Probe runtime metadata | Middleware `client_lua_run` LogEntry probe | Observed runtime error reported as load error | [`005-metadata-probe.log`](../evidence/plans/005-metadata-probe.log) | None |
| Step 1: Server red regressions | `collider testfile Packages/agent-tools/Server/Tests/ClientLoadErrorTests.lua` | 6 passed, 8 errors (missing envelope/format APIs) | [`005-server-red.log`](../evidence/plans/005-server-red.log) | None |
| Step 1: Client red regressions | `collider clientfile Packages/agent-tools/Client/Tests/ClientErrorForwardingTests.lua` | 0 passed, 5 errors (missing queue/scope APIs) | [`005-client-red.log`](../evidence/plans/005-client-red.log) | None |
| Steps 2–4: Server green | `collider testfile Packages/agent-tools/Server/Tests/ClientLoadErrorTests.lua` | 14 passed, 0 errors | [`005-server-green.log`](../evidence/plans/005-server-green.log) | None |
| Steps 2–4: Client green | `collider clientfile Packages/agent-tools/Client/Tests/ClientErrorForwardingTests.lua` | 5 passed, 0 errors | [`005-client-green.log`](../evidence/plans/005-client-green.log) | None |
| Step 5: Full package suite | `collider ptest agent-tools` | 59 passed, 0 errors (Server: 46, Client: 13) | [`005-agent-tools-suites.log`](../evidence/plans/005-agent-tools-suites.log) | None |

## Next Steps
- [x] Implement through `code-task agent-tools 005`, starting with runtime probes and failing regressions.
- [x] Review implementation and observed evidence against every acceptance criterion.

- [x] Complete task acceptance review for `middleware 005`; close all owning review findings before marking the task and plan Done.

## Resolution Closure (2026-10-10)

All applicable acceptance criteria and owning findings are independently verified in [review 002](../reviews/tasks/002-classify-forwarded-client-errors.md#resolution-verification). Current real-engine suite: 99 passes, 0 errors, 0 skips; lint clean across 22 files. Task and linked plan are Done. Earlier assessments and execution reports remain historical.
