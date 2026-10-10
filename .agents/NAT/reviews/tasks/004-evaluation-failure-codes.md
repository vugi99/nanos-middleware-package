# Task Review 004: Correlated Lua evaluation failure codes

- **Issues Left**: 1

- **Issues Found**: 1

- **Task**: [007](../../tasks/007-evaluation-failure-codes.md)

- **Created At**: 2026-10-10T09:17:30+00:00

- **Status**: Awaiting Resolution

## Task Reference
- **Task File**: [007-evaluation-failure-codes.md](../../tasks/007-evaluation-failure-codes.md)
- **Task Number**: 007
- **Review Date**: 2026-10-10

## Summary
**Overall Status**: PARTIAL
**Acceptance Criteria**: 4/6 passed; 2 PARTIAL
**Findings Breakdown**: Critical: 0, Major: 0, Minor: 1, NITs: 0

Review date: 2026-10-10. Source commit: ae13552 (clean source checkout). Engine 1.158.2 / Unreal 5.7.4; offline Linux server with one ready Windows light client through the host bridge. Initial live captures: [runtime log](../../evidence/reviews/tasks/005-007-runtime.log), [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [lint](../../evidence/reviews/tasks/005-007-lint.log), [context](../../evidence/reviews/tasks/005-007-review-context.json). The initial live Collider run had 87 passes, 1 error, 0 skips (server 74/1/0; client 13/0/0). Lint: 0 problems across 22 files. Historical agent-tools captures establish implementation history only.

## Acceptance Criteria Results
| Criterion | Status | Evidence | Notes |
|---|---|---|---|
| Failed server evaluation preserves original error and terminal failure | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Shared/Diagnostics.lua:514–540 | Direct syntax and error('review-owned-runtime') return exact correlated failed records and original diagnostic text. Output limits apply. |
| Compile/runtime codes distinct and stable | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Server/Tests/FailureReportTests.lua | LUA_COMPILE_ERROR and LUA_RUNTIME_ERROR observed on fresh independent IDs; impossible success wait bypassed. |
| Client failures propagate code and bounded output | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Client/Commands.lua:10–18; Server/Commands.lua:121 | Both failure kinds return client records, bounded original error text, failed terminal code and Python exit 1. |
| Later successful commands restore scope | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Later server/client commands succeed after failures and fresh reload. The passing live regression also verifies report scope restoration. |
| Server/client regressions and live round trip recorded | PARTIAL | [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Client 13/0/0; server 74/1/0. Loader regression fails (F1). Historical plan report alone cannot establish current revision-specific success. |
| Acceptance review closes owning findings before Done | PARTIAL | This review F1 | Review complete; unresolved regression prevents task/plan Done. Keep Reviewed. |

## Findings
### F1 [MINOR] Loader compatibility regression fails in the real Collider suite
- **Location**: Server/Tests/EvalTests.lua:66–72; Shared/Diagnostics.lua:483–500.
- **Category**: Verification.
- **Description**: Live `collider ptest middleware` fails the raw-load and handled-loader regression at line 72: expected false and true to be equal. The test modifies the engine `Package` proxy with `rawset` while the production evaluator retains its package environment; differing proxy ownership is a possible cause, not an established diagnosis. This capture does not prove ordinary valid native imports fail.
- **Evidence Files**: [005-007-collider.json](../../evidence/reviews/tasks/005-007-collider.json), [005-007-runtime.log](../../evidence/reviews/tasks/005-007-runtime.log). Real server 1.158.2 and ready Windows client; fresh source commit ae13552.
- **Remediation**: Correct the test seam or evaluator behavior based on an isolated real-engine reproduction. Ensure raw loads, valid requires, caught compile failures and a subsequent genuine runtime failure remain meaningfully asserted. Rerun the full real server/client suite.

## Recommendations
Resolve F1 before closing task/plan. Preserve exact request-ID, cohort and reload-session matching. Successful transport and direct failure probes do not replace the failed regression.

## Fixes Applied & Resolution

F1 is addressed. The test no longer mutates the engine `Package` proxy with `rawset`; `EvalSnippet` accepts an optional loader API for an isolated regression seam, while production calls continue to use the native package API. The live Collider regression covers raw chunk execution, valid `Require`, a caught loader failure, direct compile-failure classification and a subsequent genuine runtime failure. Its native failure marker uses `math.sin`, which the real server confirms is a C function; the initial live failure and correction are preserved in [the red capture](../../evidence/reviews/tasks/002-004-live-loader-seam-red.log).

The full suite passed on a real Nanos World server with one connected and middleware-ready Windows light client: **99 passes, 0 errors, 0 skips** (server 82/0/0; client 17/0/0). `nanos-lint` reported no problems across 22 files. Captures: [live Collider run](../../evidence/reviews/tasks/002-004-live-ptest.log), [Collider JSON](../../evidence/reviews/tasks/002-004-live-collider.json), [lint](../../evidence/reviews/tasks/002-004-live-lint.log).

**Resolution**: Fixed, verification pending independent review. No author-side manual verification remains; run `review-resolutions` in an independent session before closing the owning task and plan.

