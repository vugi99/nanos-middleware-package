# Task 005: Classify Forwarded Client Errors

## Ownership and Review Status

- **Package**: middleware
- **Status**: Done
- **Original Task**: agent-tools 005 (ID retained; transferred on 2026-10-09).
- **Required Review**: Completed; all owning findings independently verified — [review](../reviews/tasks/002-classify-forwarded-client-errors.md).
- **Legacy Compatibility Review**: Check the original `AgentTools:ClientLoadError` string-consumer requirement against the middleware event routes and compatibility shim; document any unmet contract in the owning review.
- **Review Scope**: Verify the migrated `Middleware.Diagnostics` implementation, server/client regressions, command reporting and compatibility contracts. Historical agent-tools captures remain unchanged and do not establish acceptance of the middleware migration.

## Title
Classify Forwarded Client Errors

## Objective
Stop labeling every error-level client runtime log as a package load failure. Preserve useful diagnostics while making origin and event time clear during tests, reloads and probes.

## Functional Specifications
- Use a neutral client-error label unless load/reload origin is positively known. Forwarding an arbitrary error log is insufficient evidence of a load failure.
- Include server-derived source client name/ID, severity, client capture timestamp, client send timestamp and server receipt timestamp. Preserve available original error text, source file/line and traceback within explicit payload limits, with a visible truncation marker. Distinguish engine occurrence time (when available) from capture time and forwarding time for buffered messages.
- Snapshot available command, execution/request ID, test/probe scope and explicitly supplied package context at capture/report time; show unknown context honestly and do not attach a later probe’s context to an older buffered error.
- Keep middleware diagnostics focused on development error diagnostics. General log capture, filtering, stacking, persistence and log-file/session management remain clogs-bridge responsibilities. Do not add a clogs-bridge dependency or modify its events, settings, buffers, storage or capture subscriptions.
- Keep batching, cooldown, bounded payloads and server validation/rate limiting. Define a compatibility strategy for the existing `AgentTools:ClientLoadError` event and string payload consumers.
- Provide an explicit, scoped mechanism to mark expected test/probe errors without globally suppressing genuine errors or matching arbitrary error text. Restore the prior mode after failure, reload and session completion.
- Do not invent load/reload attribution if the engine does not expose it; document that limit and use the neutral label.

## Acceptance Criteria
- [x] A normal runtime error appears as a client runtime error, rather than “Client load error”.
- [x] A buffered message retains its original timestamp and cannot be mistaken for an error raised by a later probe.
- [x] Expected conformance errors can be marked within a scope; unrelated failures still surface.
- [x] Genuine load/reload errors remain visible, with attribution only where supported.
- [x] Diagnostics identify the source client and severity, separate capture/send/receipt times, preserve available source/traceback text, and identify truncated output.
- [x] Captured execution/scope context survives buffering; unknown context is explicit.
- [x] middleware works with clogs-bridge absent and alongside it without changing its contracts or suppressing its logs.
- [x] Existing batching, length limits, malformed-payload handling and rate limits remain covered, including strict validation for new metadata and compatibility with legacy strings.
- [x] Write failing regressions first, then verify server and client suites and Lua standards.

## Guidance
### File Locations
- `Client/Diagnostics.lua`: engine error subscription and `FlushErrorBuffer`.
- `Server/Diagnostics.lua`: remote validation and formatting.
- Shared error helpers and `Server/Tests/ClientLoadErrorTests.lua`: current string-label contract.

Evidence: the passing events review-017 session on 2026-10-05 deliberately raised conformance errors and `TestError`, which were forwarded as “Client load error”. Buffered messages also appeared during later probes. Final Collider results were 303 passed, 0 errors; these forwarded lines did not demonstrate package-loading failure.

## Questions for the Implementer
Investigate engine metadata availability before choosing the attribution implementation. Use explicit reporting ownership for expected errors; arbitrary engine logs remain visible unless a live probe establishes reliable correlation. See the implementation plan for the proposed diagnostic schema and compatibility strategy.

## Resolution Closure (2026-10-10)

All applicable acceptance criteria and owning findings are independently verified in [review 002](../reviews/tasks/002-classify-forwarded-client-errors.md#resolution-verification). Current real-engine suite: 99 passes, 0 errors, 0 skips; lint clean across 22 files. Task and linked plan are Done. Earlier assessments and execution reports remain historical.
