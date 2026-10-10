# Task Review 002: Classify Forwarded Client Errors

- **Issues Left**: 5

- **Issues Found**: 5

- **Task**: [005](../../tasks/005-classify-forwarded-client-errors.md)

- **Created At**: 2026-10-10T09:17:29+00:00

- **Status**: Pending

## Task Reference
- **Task File**: [005-classify-forwarded-client-errors.md](../../tasks/005-classify-forwarded-client-errors.md)
- **Task Number**: 005
- **Review Date**: 2026-10-10

## Summary
**Overall Status**: PARTIAL
**Acceptance Criteria**: 4/9 passed; 2 PARTIAL; 3 FAIL
**Findings Breakdown**: Critical: 0, Major: 4, Minor: 1, NITs: 0

Review date: 2026-10-10. Source commit: ae13552 (clean source checkout). Engine 1.158.2 / Unreal 5.7.4; offline Linux server with one ready Windows light client through the host bridge. Fresh captures: [runtime log](../../evidence/reviews/tasks/005-007-runtime.log), [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [Lua 5.4 harness](../../evidence/reviews/tasks/005-007-no-engine.log), [lint](../../evidence/reviews/tasks/005-007-lint.log), [context](../../evidence/reviews/tasks/005-007-review-context.json). All 88 simulated diagnostic cases pass; live Collider has 87 passes, 1 error, 0 skips (server 74/1/0; client 13/0/0). Lint: 0 problems across 22 files. Historical agent-tools captures establish implementation history only.

## Acceptance Criteria Results
| Criterion | Status | Evidence | Notes |
|---|---|---|---|
| Normal errors use neutral runtime label | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Native errors report source player and runtime label. |
| Buffered timestamp cannot become a later probe's occurrence time | PASS | [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log); Client/Diagnostics.lua:68 | Each entry retains capture time/sequence; send time is separate and clock domains are labeled. |
| Expected errors are scoped; unrelated failures still surface | FAIL | [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log); Shared/Diagnostics.lua:253; Client/Diagnostics.lua:129 | Simulated native callback inside a scope inherits expected status. See F2. |
| Load/reload errors remain visible with supported attribution only | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Client/Diagnostics.lua:125 | Native ScriptingError is captured without inferring load origin. Fresh reload and readiness succeeded. Failures before middleware subscribes remain an acknowledged capture limit. |
| Identity, severity, times, source text and visible truncation | PARTIAL | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log) | Ordinary records preserve supplied source/trace text; multi-entry truncation can drop the entire batch (F1). |
| Context survives buffering; unknown context is explicit | FAIL | [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log); Shared/Diagnostics.lua:267,409 | Explicit scope fields copy into entries, but unknown context is omitted (F5). |
| Works without and alongside clogs-bridge | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Native probe forwarded with bridge present, then after package unload clogs-bridge. No bridge sources/contracts were edited. |
| Bounds, malformed payloads, rate limits and legacy compatibility | FAIL | [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log); Server/Diagnostics.lua:455 | Aggregate/metadata bounds fail; original AgentTools event is unregistered (F3/F4). Cooldown and basic validation tests pass. |
| Test-first regressions, both suites, Lua standards | PARTIAL | [red server](../../evidence/plans/005-server-red.log), [red client](../../evidence/plans/005-client-red.log), [Collider](../../evidence/reviews/tasks/005-007-collider.json), [lint](../../evidence/reviews/tasks/005-007-lint.log) | Historical red captures retained. Current client suite passes; full suite has the task 007 regression. Relevant boundary cases were missing from persistent tests. |

## Findings
### F1 [MAJOR] A full first entry invalidates and discards the entire error batch
- **Location**: Client/Diagnostics.lua:82–95; Shared/Diagnostics.lua:286.
- **Category**: Data loss.
- **Description**: Queue a 2000-byte error and a second error, then flush. Their text lengths become 2000 and 0. The server rejects empty text, so neither reaches diagnostics. The client already removed both entries, leaving no retry. Longer tracebacks trigger this ordinary multi-error case.
- **Evidence Files**: [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log), [reproducer](../../evidence/reviews/tasks/005-007-boundary-probes.py). Lua 5.4 harness, simulated player/time/transport; invokes the production queue, flush and validator.
- **Remediation**: Allocate nonempty bounded text and visible markers across entries, or retain unsent entries for later envelopes. Validate the outgoing envelope and test client-to-server acceptance at budget boundaries.

### F2 [MAJOR] Expected-error state is inherited by unowned native callbacks
- **Location**: Shared/Diagnostics.lua:253–271; Client/Diagnostics.lua:129.
- **Category**: Attribution.
- **Description**: The native LogEntry handler uses the same entry creator as explicit reports. Every callback while any WithExpectedError scope is active gets expected=true, origin=test and that scope's context, without a correlation token. The server then logs it as an expected diagnostic rather than an error. This contradicts the plan's explicit ownership contract.
- **Evidence Files**: [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log), [reproducer](../../evidence/reviews/tasks/005-007-boundary-probes.py). The harness invokes the actual subscribed handler inside a scope. This is a simulated scheduling boundary, not proof that this engine delivers logs synchronously. The live Console.Error probe arrived after scope restoration and retained runtime classification: [runtime log](../../evidence/reviews/tasks/005-007-runtime.log).
- **Remediation**: Native callbacks must use genuine/unknown context independently of expected state. Apply expected status only to explicitly owned reporting calls/tokens; test both delivery orders.

### F3 [MAJOR] Remote schema does not enforce the promised aggregate and metadata bounds
- **Location**: Shared/Diagnostics.lua:294–317,361–377; Server/Diagnostics.lua:444.
- **Category**: Input validation.
- **Description**: Five individually valid 2000-byte entries are accepted (10000 text bytes versus the 2000-byte aggregate contract). Positive infinity passes capture/send/sequence integer checks. Nonboolean truncated fields and unknown/nested envelope keys are accepted. The legacy handler also coerces nonstring payloads instead of enforcing its string-only contract. Throttling does not restore these schema guarantees.
- **Evidence Files**: [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log), [reproducer](../../evidence/reviews/tasks/005-007-boundary-probes.py).
- **Remediation**: Validate finite numeric fields and both boolean flags, exact envelope/array keys, total text bytes, and legacy string type/length before consuming the shared throttle. Add negative boundary tests.

### F4 [MAJOR] Migration drops the original AgentTools:ClientLoadError route
- **Location**: Server/Diagnostics.lua:455–456; Packages/agent-tools/Server/Index.lua:1.
- **Category**: Compatibility.
- **Description**: Only Middleware:ClientLoadError is registered. The agent-tools compatibility package supplies an API alias but no adapter for the original AgentTools:ClientLoadError string event. Existing producers/consumers on that route lose delivery. No server-first compatibility strategy for that original event is documented.
- **Evidence**: Source-only: original contract in Packages/agent-tools/docs/tasks/003-surface-client-load-errors.md:63; current subscriptions at the locations above. The task explicitly requires checking the original route.
- **Remediation**: Preserve the original string event through a validated shared-throttle adapter and document the migration/consumer policy. Add a real original-route regression.

### F5 [MINOR] Missing context is omitted rather than explicitly unknown
- **Location**: Shared/Diagnostics.lua:267–271,409–421.
- **Category**: Diagnostic context.
- **Description**: A contextless record has no Context line. The entry creator only reads expected scope context; it does not snapshot otherwise available command/report context. Live native callbacks may arrive after the command, so later context must never be guessed.
- **Evidence Files**: [boundary probes](../../evidence/reviews/tasks/005-007-boundary-probes.log), [runtime log](../../evidence/reviews/tasks/005-007-runtime.log).
- **Remediation**: Render missing fields as unknown. Snapshot reliable explicit command context at owned report time, independently of expectation, and preserve unknown for uncorrelated native logs.

## Recommendations
Address F1–F5 and add meaningful persistent queue/transport/schema/legacy-route regressions. Keep task and plan Reviewed until all findings are resolved and required checks pass.

