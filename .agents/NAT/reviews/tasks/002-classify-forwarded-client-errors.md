# Task Review 002: Classify Forwarded Client Errors

- **Issues Left**: 0

- **Issues Found**: 5

- **Task**: [005](../../tasks/005-classify-forwarded-client-errors.md)

- **Created At**: 2026-10-10T09:17:29+00:00

- **Status**: Done

## Task Reference
- **Task File**: [005-classify-forwarded-client-errors.md](../../tasks/005-classify-forwarded-client-errors.md)
- **Task Number**: 005
- **Review Date**: 2026-10-10

## Summary
**Overall Status**: PARTIAL
**Acceptance Criteria**: 4/9 passed; 2 PARTIAL; 3 FAIL
**Findings Breakdown**: Critical: 0, Major: 4, Minor: 1, NITs: 0

Review date: 2026-10-10. Source commit: ae13552 (clean source checkout). Engine 1.158.2 / Unreal 5.7.4; offline Linux server with one ready Windows light client through the host bridge. Initial live captures: [runtime log](../../evidence/reviews/tasks/005-007-runtime.log), [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [lint](../../evidence/reviews/tasks/005-007-lint.log), [context](../../evidence/reviews/tasks/005-007-review-context.json). The initial live Collider run had 87 passes, 1 error, 0 skips (server 74/1/0; client 13/0/0). Lint: 0 problems across 22 files. Historical agent-tools captures establish implementation history only.

## Acceptance Criteria Results
| Criterion | Status | Evidence | Notes |
|---|---|---|---|
| Normal errors use neutral runtime label | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Native errors report source player and runtime label. |
| Buffered timestamp cannot become a later probe's occurrence time | PASS | Client/Diagnostics.lua:68 and the original live runtime capture | Each entry retains capture time/sequence; send time is separate and clock domains are labeled. |
| Expected errors are scoped; unrelated failures still surface | FAIL | F2 and the initial source locations | Expected status was inherited by callbacks without an ownership token. See F2. |
| Load/reload errors remain visible with supported attribution only | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Client/Diagnostics.lua:125 | Native ScriptingError is captured without inferring load origin. Fresh reload and readiness succeeded. Failures before middleware subscribes remain an acknowledged capture limit. |
| Identity, severity, times, source text and visible truncation | PARTIAL | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); F1 | Ordinary records preserve supplied source/trace text; multi-entry truncation can drop the entire batch (F1). |
| Context survives buffering; unknown context is explicit | FAIL | F5 and the initial source locations | Explicit scope fields copy into entries, but unknown context is omitted (F5). |
| Works without and alongside clogs-bridge | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Native probe forwarded with bridge present, then after package unload clogs-bridge. No bridge sources/contracts were edited. |
| Bounds, malformed payloads, rate limits and legacy compatibility | FAIL | F3/F4 and the initial source locations | Aggregate/metadata bounds fail; original AgentTools event is unregistered (F3/F4). Cooldown and basic validation tests pass. |
| Test-first regressions, both suites, Lua standards | PARTIAL | [red server](../../evidence/plans/005-server-red.log), [red client](../../evidence/plans/005-client-red.log), [Collider](../../evidence/reviews/tasks/005-007-collider.json), [lint](../../evidence/reviews/tasks/005-007-lint.log) | Historical red captures retained. Current client suite passes; full suite has the task 007 regression. Relevant boundary cases were missing from persistent tests. |

## Findings
### F1 [MAJOR] A full first entry invalidates and discards the entire error batch
- **Location**: Client/Diagnostics.lua:82–95; Shared/Diagnostics.lua:286.
- **Category**: Data loss.
- **Description**: Queue a 2000-byte error and a second error, then flush. Their text lengths become 2000 and 0. The server rejects empty text, so neither reaches diagnostics. The client already removed both entries, leaving no retry. Longer tracebacks trigger this ordinary multi-error case.
- **Evidence Files**: The regression is now covered by the passing live suite: [Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log), [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json).
- **Remediation**: Allocate nonempty bounded text and visible markers across entries, or retain unsent entries for later envelopes. Validate the outgoing envelope and test client-to-server acceptance at budget boundaries.

### F2 [MAJOR] Expected-error state is inherited by unowned native callbacks
- **Location**: Shared/Diagnostics.lua:253–271; Client/Diagnostics.lua:129.
- **Category**: Attribution.
- **Description**: The native LogEntry handler uses the same entry creator as explicit reports. Every callback while any WithExpectedError scope is active gets expected=true, origin=test and that scope's context, without a correlation token. The server then logs it as an expected diagnostic rather than an error. This contradicts the plan's explicit ownership contract.
- **Evidence Files**: The persistent scope regressions and live suite are recorded in the [Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log) and [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json).
- **Remediation**: Native callbacks must use genuine/unknown context independently of expected state. Apply expected status only to explicitly owned reporting calls/tokens; test both delivery orders.

### F3 [MAJOR] Remote schema does not enforce the promised aggregate and metadata bounds
- **Location**: Shared/Diagnostics.lua:294–317,361–377; Server/Diagnostics.lua:444.
- **Category**: Input validation.
- **Description**: Five individually valid 2000-byte entries are accepted (10000 text bytes versus the 2000-byte aggregate contract). Positive infinity passes capture/send/sequence integer checks. Nonboolean truncated fields and unknown/nested envelope keys are accepted. The legacy handler also coerces nonstring payloads instead of enforcing its string-only contract. Throttling does not restore these schema guarantees.
- **Evidence Files**: Strict schema and aggregate-budget regressions pass in the [Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log) and [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json).
- **Remediation**: Validate finite numeric fields and both boolean flags, exact envelope/array keys, total text bytes, and legacy string type/length before consuming the shared throttle. Add negative boundary tests.

### F4 [MAJOR] Migration drops the original AgentTools:ClientLoadError route
- **Location**: Server/Diagnostics.lua:455–456; Packages/agent-tools/Server/Index.lua:1.
- **Category**: Compatibility.
- **Description**: Only Middleware:ClientLoadError is registered. The agent-tools compatibility package supplies an API alias but no adapter for the original AgentTools:ClientLoadError string event. Existing producers/consumers on that route lose delivery. No server-first compatibility strategy for that original event is documented.
- **Evidence**: Source-only: original contract in Packages/agent-tools/.agents/NAT/tasks/003-surface-client-load-errors.md:63; current subscriptions at the locations above. The task explicitly requires checking the original route.
- **Remediation**: Preserve the original string event through a validated shared-throttle adapter and document the migration/consumer policy. Add a real original-route regression.

### F5 [MINOR] Missing context is omitted rather than explicitly unknown
- **Location**: Shared/Diagnostics.lua:267–271,409–421.
- **Category**: Diagnostic context.
- **Description**: A contextless record has no Context line. The entry creator only reads expected scope context; it does not snapshot otherwise available command/report context. Live native callbacks may arrive after the command, so later context must never be guessed.
- **Evidence Files**: Unknown-context formatter coverage and the passing live suite are recorded in the [Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log) and [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json).
- **Remediation**: Render missing fields as unknown. Snapshot reliable explicit command context at owned report time, independently of expectation, and preserve unknown for uncorrelated native logs.

## Recommendations
Address F1–F5 and add meaningful persistent queue/transport/schema/legacy-route regressions. Keep task and plan Reviewed until all findings are resolved and required checks pass.

## Fixes Applied & Resolution

All five findings have been addressed in the middleware package. The original review evidence above is preserved; the verification below supersedes its pre-fix results.

| Finding | Fix |
|---|---|
| F1 | Client batching divides the aggregate byte allowance across selected entries, keeps each entry nonempty with a visible truncation marker, validates the outgoing envelope, and retains queued entries unless transport succeeds. Remaining entries drain after the shared cooldown. |
| F2 | Native `LogEntry` callbacks create unowned runtime entries. Expected status is set only by an explicit report created inside its owning scope; nested scopes restore their parent and package unload clears stale scope state. |
| F3 | Structured envelopes now enforce exact keys, dense bounded arrays, finite safe integer timestamps/sequences, boolean flags, bounded context and a 2000-byte aggregate text limit. Legacy payloads must be nonempty bounded strings before consuming the shared throttle. |
| F4 | A shared route registrar subscribes the original `AgentTools:ClientLoadError` event and the Middleware legacy alias to the bounded adapter, while preserving the structured route. A persistent Collider regression asserts all three route-to-handler registrations. |
| F5 | Contextless records render `Context: unknown`. Command/report context is copied only from an explicit owned snapshot, independently of expected status. |

The full live suite passed on a real Nanos World server with one connected and middleware-ready Windows light client: **99 passes, 0 errors, 0 skips** (server 82/0/0; client 17/0/0). `nanos-lint` reported no problems across 22 files. Captures: [live Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log), [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json), [lint](../../evidence/reviews/tasks/002-004-live-lint.log). The test-first loader fixture correction is documented in [the live red capture](../../evidence/reviews/tasks/002-004-live-loader-seam-red.log).

**Resolution**: Fixed, verification pending independent review. No author-side manual verification remains; run `review-resolutions` in an independent session before closing the owning task and plan.

## Resolution Verification

- **Verified At**: 2026-10-10
- **Implementation inspected**: `5b9144d`, including fix commit `aeac2d2`; clean source before verification.
- **Reviewer independence**: Fresh session; verifier did not author the fixes.
- **Current review state**: Done
- **Execution context**: Real Nanos World 1.158.2 / Unreal 5.7.4, offline Linux server and one middleware-ready Windows light client. Fresh reload readiness was required before tests. [002-004-resolution-context.json](../../evidence/reviews/tasks/002-004-resolution-context.json) records revision, exact Collider session, command IDs, CLI exit codes and probe limits.
- **Checks**: `collider ptest middleware`: 99 passes, 0 errors, 0 skips (server 82; client 17). [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json); [002-004-resolution-ptest.log](../../evidence/reviews/tasks/002-004-resolution-ptest.log). `npx nanos-lint check .` from the package root: no problems across 22 files. [002-004-resolution-lint.log](../../evidence/reviews/tasks/002-004-resolution-lint.log).

- **Source reports / resolution scope**: [This original report](002-classify-forwarded-client-errors.md), F1–F5.
- **Issues Found**: 5, unchanged
- **Issues Left**: 0

| Original report + finding ID | Verdict | Fix / current source | Verification evidence | Remaining work / accepted exception |
| --- | --- | --- | --- | --- |
| `002-classify-forwarded-client-errors.md` F1 | Verified | Shared/Diagnostics.lua `BuildClientErrorBatch`; Client/Diagnostics.lua `FlushErrorBuffer` | [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json): long-entry and aggregate regressions pass. [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): actual client transport delivered the 2000-byte first input with a visible marker and the nonempty second input; queue cleared after send. [002-004-resolution-client-probe.lua](../../evidence/reviews/tasks/002-004-resolution-client-probe.lua) records the corrected reproduction. | None. Initial probe length assertion was incorrect before enqueue; corrected attempt and both outcomes are retained. |
| `002-classify-forwarded-client-errors.md` F2 | Verified | Native callback uses `CreateClientRuntimeErrorEntry`; only explicit expected reports read the scope. | [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json): inside/after delivery, nested scope and failure restoration pass. [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): buffered owned report renders Expected with its captured scope; native error raised inside that scope renders runtime and Context unknown after the callback completes. Fresh reload clears scopes. | None. Asynchronous native ownership is not inferred. |
| `002-classify-forwarded-client-errors.md` F3 | Verified | Exact schema, safe integers, boolean flags, dense arrays, aggregate budget and legacy string validation before shared throttle | [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json): infinity, unknown/nested fields, flags, sparse/keyed arrays, exact/oversized budget and legacy shared-throttle regressions pass. [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): valid bounded envelope accepted by actual server. | None. |
| `002-classify-forwarded-client-errors.md` F4 | Verified | Server/Diagnostics.lua `SubscribeClientErrorRoutes`; README migration policy | [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json): original route registration and common throttle pass. [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): real client sent `AgentTools:ClientLoadError` string; server emitted neutral diagnostic with server-derived identity and unknown legacy metadata. | None. Upgrade server before clients; old servers do not accept the new structured route. |
| `002-classify-forwarded-client-errors.md` F5 | Verified | Context snapshots on explicit reporting; unknown formatter for unowned native logs | [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json): explicit command context independent of expectation passes. [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): original command/execution snapshot survives batching; native context stays unknown; delayed expected report retains original capture time/scope. | None. |

### Task Acceptance and Closure

| Task / criterion | Current verdict | Evidence / exception decision | Needed verification |
| --- | --- | --- | --- |
| 005: Normal errors use neutral runtime label | PASS | [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): native errors with bridge present and absent render Client runtime error. | None |
| 005: Buffered timestamp cannot become a later probe's occurrence time | PASS | [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): expected and native entries captured at 16:08:30 and sent at 16:08:35 retain distinct capture/send/receipt times. | None |
| 005: Expected errors are scoped; unrelated failures surface | PASS | F2 evidence above; [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json); [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log). | None |
| 005: Load/reload errors visible with supported attribution only | PASS | [Original native capture](../../evidence/reviews/tasks/005-007-runtime.log), fresh reload and native capture in [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log); source never guesses native load origin. | None; pre-subscription capture limit remains documented |
| 005: Identity, severity, times, source text and visible truncation | PASS | [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): server-derived player identity, labeled clock domains, native source/traceback and budget marker. | None |
| 005: Context survives buffering; unknown explicit | PASS | F5 evidence above; [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log); [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json). | None |
| 005: Works without and alongside clogs-bridge | PASS | [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log): bridge receives native probe independently; after its unload middleware still forwards native text/traceback; final reload restores configured packages. | None |
| 005: Bounds, malformed payloads, rate limits and legacy compatibility | PASS | F1/F3/F4 evidence above; [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json); [002-004-resolution-runtime.log](../../evidence/reviews/tasks/002-004-resolution-runtime.log). | None |
| 005: Failing regressions first, both suites, Lua standards | PASS | Retained [server red](../../evidence/plans/005-server-red.log) and [client red](../../evidence/plans/005-client-red.log) establish original implementation history; [002-004-resolution-collider.json](../../evidence/reviews/tasks/002-004-resolution-collider.json) and [002-004-resolution-lint.log](../../evidence/reviews/tasks/002-004-resolution-lint.log) establish current migrated implementation. [Loader red](../../evidence/reviews/tasks/002-004-live-loader-seam-red.log) preserves corrective regression history. | None |

### Reconciled Records

Review 002: Done, 0 issues left; all five original findings independently Verified. Explicitly owning task [005](../../tasks/005-classify-forwarded-client-errors.md) and its [existing plan](../../plans/005-classify-forwarded-client-errors-plan.md): Done. No other open review owns task 005 in the package review index. Original assessments and author captures remain historical. Evidence indexes audited and configured project board refreshed.
