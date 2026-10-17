# Task Review 001: Agent WebUI DevTools and independent readiness

## Task Reference

- **Task File**: Packages/middleware/.agents/NAT/tasks/001-agent-devtools.md
- **Task Number**: 001
- **Created At**: 2026-09-29
- **Review Date**: 2026-09-29

## Summary

**Overall Status**: PASS
**Acceptance Criteria**: 5/5 passed
**Findings Breakdown**: Critical: 0, Major: 2, Minor: 0, NITs: 0

## Acceptance Criteria Results

| Criterion | Status | Evidence | Notes |
|-----------|--------|----------|-------|
| Readiness and requests without agent-tools | PASS | Client/Index.lua:5; Server/Index.lua:19; validation.md | Fresh join and package reload verified without agent-tools; retained runtime log confirms independent loaded packages and new readiness acknowledgments. |
| Light/full inspection and screenshots | PASS | nanos-middleware/scripts/windows_capture_host.py:65; validation.md | Production light/full inspection, native DevTools screenshots and full 976×679 game screenshot verified. Full screenshot and inspector independently visually inspected. |
| Stale, missing, malformed and timeout handling | PASS | Server/Index.lua:73; nanos-middleware/scripts/webui.py:42 | Correlation, bounds, result schemas and deadlines independently inspected; live missing UI/player, unsupported function and unresolved Promise return errors. |
| No production audio capture | PASS | nanos-middleware/scripts/runner.py; windows_capture_host.py | Implemented actions are WebUI inspection and native windows only. |
| Regressions, nanos-lint and addressed review | PASS | validation.md; Host/middleware-live-results.log | Final complete Python run: 198 tests, no failures or skips. Middleware Collider five passes; agent-tools Collider 48 passes; nanos-lint clean; both findings resolved. |

## Findings

### [MAJOR] R1: Malformed successful results are accepted

- **Location**: `nanos-middleware/scripts/webui.py:42`, `Packages/middleware/Server/Index.lua:82`, `Packages/middleware/Client/Index.lua:69`
- **Category**: Input Validation
- **Description**: Only the Boolean `ok` is checked. A correlated `{ "ok": true }` response, with no result field, reports success. Wrong result types for list/inspect/DevTools also pass. JavaScript functions and symbols naturally produce this malformed envelope because JSON.stringify omits the result property, so this failure does not require a malicious client. Error envelopes likewise accept missing/non-string errors.
- **Remediation**: Require a present, serializable result for success, validate action-specific list/inspection/DevTools shapes and bounded descriptions, and require a bounded string error on failure. Reject unsupported JavaScript result values before sending. Preserve explicit JSON null as a valid eval result. Add regression coverage for missing-result envelopes and wrong action result types.
- **Resolution**: RESOLVED on 2026-09-29. Python rejects missing success results/non-string errors; validates unsigned IDs and complete metadata/inspection fields, including finite nonnegative sizes; JS rejects unsupported function/symbol values; raw serialized JSON retains null through Lua. The 10 focused transport tests pass, including envelope and metadata/inspection regressions. Live eval null returns explicit null; function evaluation returns a serialization error.

### [MAJOR] R2: Readiness remotes permit unlimited log/network amplification

- **Location**: `Packages/middleware/Server/Index.lua:19`
- **Category**: Missing Rate Limits
- **Description**: Each Hello emits a reliable Challenge and each Ready containing the disclosed session emits a log line. Ready logs even for players already marked ready. Any connected client can repeatedly invoke both remotes, consuming network/log resources without a bound.
- **Remediation**: Rate limit Hello per player on the server and log Ready only on the first valid transition for the current session. Remove per-player throttling state on Destroy. Test duplicate readiness and repeated Hello behavior.
- **Resolution**: RESOLVED on 2026-09-29. Server Hello now permits at most one challenge per player every 500 ms, Ready logs only its first valid session transition, and Destroy clears both readiness and throttle state. Independently inspected the final handlers.

## Verification

Existing isolated unittest suites passed: WebUI transport 5 tests, window capture 6 tests, runtime signals 32 tests. Tests exercise hex command encoding, request bounds, matching request IDs, stale log exclusion, transport deadlines, scoped PID descendants, ambiguity, minimized windows, valid PNG channels/CRC, tracked clients and host timeout/error handling.

No server/client processes were launched or stopped during this review. Production runtime validation was performed separately to avoid interference with the shared server. Retained validation.md and Host/middleware-live-results.log were independently inspected, including five Collider passes, fresh light/full readiness, both reload acknowledgments, a new full-client UI ID 2147483650, and rejection of the old ID.

Focused re-review: all 10 updated WebUI transport tests pass. Both originally reported findings are resolved. Live production evidence includes fresh light-client readiness and inspection without agent-tools, null result preservation, function serialization errors, Promise timeout, missing targets, and native DevTools screenshots. Independently viewed the full game and native inspector PNGs: game/UI pattern renders correctly and the native inspector is readable. Its local-file origin warning is documented and does not prevent the inspected page from rendering; the separate canonical-path investigation is outside this task.

Final validation records report 198 Python tests with no failures or skips, 48 agent-tools Collider passes, and clean middleware nanos-lint. The added optional server IPC timeout preserves the existing default and bounds the WebUI send phase; source inspected, with implementation validation reporting 38 server and 29 runner tests passed.

Final hardening independently inspected: reply parsing accepts only plain package markers or timestamped SCRIPT prefixes, rejects non-JSON NaN constants, and checks the transport deadline before reading replies. Server IPC sockets close in finally on both normal and exception paths. The 11 focused WebUI regressions pass after these changes. Empty UI listing was verified as a JSON array. Overall PASS remains valid.

## Recommendations

No remaining findings. Preserve the retained evidence for future regression comparison.
