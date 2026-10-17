# Implementation plan: Correlated Lua evaluation failure codes

- **Task**: [007](../tasks/007-evaluation-failure-codes.md)
- **Status**: Done
- **Required Review**: Completed; all owning findings independently verified — [review](../reviews/tasks/004-evaluation-failure-codes.md).

## Approach

Reuse the existing `middleware_command` request ID and terminal `COMMAND_END`
protocol. Mark compile failure at `load` and runtime failure at `xpcall`; propagate
client failure codes with the existing readiness/session/cohort checks. Do not
infer success from dispatch, nearby logs, or other command IDs. Python's
standalone eval/diagnostic exec must await the exact terminal report and return
failure before optional success waits. Generic native compile diagnostics are
observed evidence, with echoed commands and nested diagnostic scopes excluded.

## Engine assumptions

- Existing load/xpcall evaluation and client diagnostic events are already exercised
  by the package's eval/command suites; this change adds report fields.
- A missing middleware command handler cannot emit its terminal report; retain an
  explicit timeout instead of inventing success.
- On engine 1.158.2, failed Package.Require/LoadFile can return a C loader placeholder
  without throwing. Evaluation uses a local Package proxy to validate Lua loads,
  leaving the engine global API and require cache intact. Native compiler details
  remain in the command log; the terminal report carries LUA_COMPILE_ERROR and the path.
- Background/asynchronous engine errors are not proven to belong to the current command.

## Validation

- Run Lua lint using a frozen Collider dependency.
- Run server/client middleware Collider suites in private manager-owned WSL roots.
- Verify bad server/client chunks fail quickly, valid quoted/multiline code succeeds,
  fresh reloads preserve behavior, and complete owned client trees close.
- Retain command/lint/live evidence; keep acceptance review pending.

## Execution report

Lua lint passed across 22 files using a frozen Collider dependency: [lint log](../evidence/plans/007-lint.log).
The final real engine 1.158.2 Linux/WSL + Windows-client run passed: [live report](../evidence/plans/007-wsl-live.json).
Each server ran 85 Collider tests (72 server and 13 client), with 0 errors and 0 skips.
Quoted/multiline Lua, valid imports, direct compile/runtime failures, and required-file
failures on both sides returned correlated terminal verdicts. Failure probes skipped
an impossible success wait within 5 seconds. Fresh reload/client round trips passed.
Both private sessions closed completely and shared source/config digests stayed unchanged.
The source worktrees used for the run are recorded in the report; integration maps them
back to retained canonical branches. Earlier WSL attempts 1–9 exposed fixture/engine
and failure-detection problems; passing run 11 includes their fixes. Native Windows
servers and cgroup delegation were not exercised; WSL used the RSS fallback.
Acceptance review remains pending; this implementation evidence does not close it.

## Resolution Closure (2026-10-10)

All applicable acceptance criteria and owning findings are independently verified in [review 004](../reviews/tasks/004-evaluation-failure-codes.md#resolution-verification). Current real-engine suite: 99 passes, 0 errors, 0 skips; lint clean across 22 files. Task and linked plan are Done. Earlier assessments and execution reports remain historical.
