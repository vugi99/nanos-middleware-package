# Task 007: Correlated Lua evaluation failure codes

- **Status**: Reviewed
- **Required Review**: Completed; PARTIAL, unresolved findings — [review](../reviews/tasks/004-evaluation-failure-codes.md).
- **Related issue**: [nanos-middleware #25](https://github.com/vugi99/nanos-middleware/issues/25)

## Objective

Expose immediate compile/runtime failures through the middleware-owned command
lifecycle so Python eval/exec callers can stop without waiting for success markers.

## Acceptance criteria

- [x] Failed server evaluations preserve the original error and emit a terminal failed report.
- [x] Compile and runtime failures carry distinct stable codes.
- [x] Client evaluation failures propagate their code and bounded original output.
- [x] Successful later commands restore the prior report scope and remain successful.
- [ ] Server and client runtime regressions and a live correlated round trip are recorded.
- [ ] Acceptance review closes every owning finding before task/plan Done.

## Guidance

Implementation: Shared/Diagnostics.lua, Shared/Commands.lua, Server/Commands.lua,
Client/Commands.lua. Regression: Server/Tests/FailureReportTests.lua.
See the [plan](../plans/007-evaluation-failure-codes-plan.md).
