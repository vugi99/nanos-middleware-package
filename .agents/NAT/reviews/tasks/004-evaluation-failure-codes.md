# Task Review 004: Correlated Lua evaluation failure codes

- **Issues Left**: 1

- **Issues Found**: 1

- **Task**: [007](../../tasks/007-evaluation-failure-codes.md)

- **Created At**: 2026-10-10T09:17:30+00:00

- **Status**: Pending

## Task Reference
- **Task File**: [007-evaluation-failure-codes.md](../../tasks/007-evaluation-failure-codes.md)
- **Task Number**: 007
- **Review Date**: 2026-10-10

## Summary
**Overall Status**: PARTIAL
**Acceptance Criteria**: 4/6 passed; 2 PARTIAL
**Findings Breakdown**: Critical: 0, Major: 0, Minor: 1, NITs: 0

Review date: 2026-10-10. Source commit: ae13552 (clean source checkout). Engine 1.158.2 / Unreal 5.7.4; offline Linux server with one ready Windows light client through the host bridge. Fresh captures: [runtime log](../../evidence/reviews/tasks/005-007-runtime.log), [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [Lua 5.4 harness](../../evidence/reviews/tasks/005-007-no-engine.log), [lint](../../evidence/reviews/tasks/005-007-lint.log), [context](../../evidence/reviews/tasks/005-007-review-context.json). All 88 simulated diagnostic cases pass; live Collider has 87 passes, 1 error, 0 skips (server 74/1/0; client 13/0/0). Lint: 0 problems across 22 files. Historical agent-tools captures establish implementation history only.

## Acceptance Criteria Results
| Criterion | Status | Evidence | Notes |
|---|---|---|---|
| Failed server evaluation preserves original error and terminal failure | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Shared/Diagnostics.lua:514–540 | Direct syntax and error('review-owned-runtime') return exact correlated failed records and original diagnostic text. Output limits apply. |
| Compile/runtime codes distinct and stable | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Server/Tests/FailureReportTests.lua | LUA_COMPILE_ERROR and LUA_RUNTIME_ERROR observed on fresh independent IDs; impossible success wait bypassed. |
| Client failures propagate code and bounded output | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log); Client/Commands.lua:10–18; Server/Commands.lua:121 | Both failure kinds return client records, bounded original error text, failed terminal code and Python exit 1. |
| Later successful commands restore scope | PASS | [runtime log](../../evidence/reviews/tasks/005-007-runtime.log), [harness](../../evidence/reviews/tasks/005-007-no-engine.log) | Later server/client commands succeed after failures and fresh reload. Unit regression verifies active report restored to nil. |
| Server/client regressions and live round trip recorded | PARTIAL | [Collider report](../../evidence/reviews/tasks/005-007-collider.json), [runtime log](../../evidence/reviews/tasks/005-007-runtime.log) | Client 13/0/0; server 74/1/0. Loader regression fails (F1). Historical plan report alone cannot establish current revision-specific success. |
| Acceptance review closes owning findings before Done | PARTIAL | This review F1 | Review complete; unresolved regression prevents task/plan Done. Keep Reviewed. |

## Findings
### F1 [MINOR] Loader compatibility regression fails in the real Collider suite
- **Location**: Server/Tests/EvalTests.lua:66–72; Shared/Diagnostics.lua:483–500.
- **Category**: Verification.
- **Description**: Live collider ptest middleware fails accepts raw chunks and preserves handled loader failures at line 72: expected false and true to be equal. Thus the raw loader/preflight compatibility regression recorded as passing by the no-engine harness is not verified in the actual supported test environment. The test rawsets its Package proxy while the production evaluator retains its package environment; differing proxy ownership is a possible cause, not an established diagnosis. This capture does not prove ordinary valid native imports fail.
- **Evidence Files**: [005-007-collider.json](../../evidence/reviews/tasks/005-007-collider.json), [005-007-runtime.log](../../evidence/reviews/tasks/005-007-runtime.log), [005-007-no-engine.log](../../evidence/reviews/tasks/005-007-no-engine.log). Real server 1.158.2 and ready Windows client; fresh source commit ae13552.
- **Remediation**: Correct the test seam or evaluator behavior based on an isolated real-engine reproduction. Ensure raw loads, valid requires, caught compile failures and a subsequent genuine runtime failure remain meaningfully asserted. Rerun the full real server/client suite.

## Recommendations
Resolve F1 before closing task/plan. Preserve exact request-ID, cohort and reload-session matching. Successful transport and direct failure probes do not replace the failed regression.

