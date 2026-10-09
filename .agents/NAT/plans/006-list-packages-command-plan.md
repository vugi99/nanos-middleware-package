# Implementation Plan: Add list_packages Console Command

## Task Reference

- **Task File**: [006-list-packages-command.md](../tasks/006-list-packages-command.md)
- **Task Number**: 006
- **Priority**: Medium
- **Created At**: 2026-10-08

## Ownership and Review Status

- **Package**: middleware
- **Status**: Implemented
- **Original Task**: agent-tools 006 (ID retained; transferred on 2026-10-09).
- **Required Review**: Pending task acceptance review via `review-task middleware 006`. Acceptance checkboxes and historical implementation evidence do not close this review.
- **Review Scope**: Verify the migrated `Middleware.Diagnostics` implementation, server/client regressions, command reporting and compatibility contracts. Historical agent-tools captures remain unchanged and do not establish acceptance of the middleware migration.

Use new, distinct evidence filenames for middleware verification; the original agent-tools captures referenced below are historical and must not be overwritten.

## Questions and Recommendations

### Blocking Questions

None.

### Important Questions

None. Use the following implementation choices within the ticket's allowed helper and injection designs:

- Accept omitted mode, `loaded`, `all`, and `--all`. An unknown mode or additional console argument reports `Usage: list_packages [loaded|all|--all]` through `Middleware.Diagnostics.Error` and returns before querying packages. Keep parsing case-sensitive.
- Keep the formatter pure. Supply installed-package statuses as a name-to-boolean map; resolve engine status in the handler. Preserve an explicit `false` as Unloaded.
- Inject packages through the handler's second parameter and optional query/status providers through its third parameter. This separates ordinary console arguments from deterministic test data and permits assertions on query flags without replacing native Server functions.
- Sort a copied array by the original package name using Lua string ordering. Preserve descriptors and the input array. Omit the title suffix only when the normalized title equals the package name; missing or empty title displays `Unknown`.

### Nice-to-have Questions

None.

## Prerequisites

- [x] `[from task 004 Step 1]` Output layer `Middleware.Diagnostics.Log` and `Middleware.Diagnostics.Error` is implemented in `Shared/Diagnostics.lua`. See the [legacy plan](../../../../agent-tools/docs/plans/004-add-server-client-test-suites-plan.md).
- [x] `[from task 004 Step 2]` Public command handlers and direct output capture are implemented in `Server/Diagnostics.lua` and `Server/Tests/CommandOutputTests.lua`.
- [x] `[from task 004 Step 4]` `Shared/Collider.lua` already discovers `Server/Tests/*.lua`; the new suite needs no manifest edit.
- [x] Package NAT initializer completed with matching `0.2.0-dev`; existing guidance and records were preserved.
- [ ] During execution, load middleware and Collider in a running server and apply the `nanos-middleware` skill before live commands. A ready client is required for the existing client portion of the full package suite.

Task 005's forwarded-error work is independent of package inspection and has no required implementation step for this task. There are no package-specific rules or architecture review findings affecting this command. Apply the active Passage rules and NAT Lua/security defaults; this remains a generic server-console inspection command.

## Engine Assumptions

Local references: [Server API](../../../../../nanos-docs-ai/official/api/StaticClasses/Server.json), [Console API](../../../../../nanos-docs-ai/official/api/StaticClasses/Console.json), [PackageType enum](../../../../../nanos-docs-ai/official/api/Enums.json), [compatibility guide](../../../../../nanos-docs-ai/official/docs/docs/core-concepts/packages/compatibility-versions.mdx), and [verified engine behaviors](../../../../../nanos-docs-ai/verified_engine_behaviors.md).

| Assumption | Status | Documentation and first verification |
| --- | --- | --- |
| `Server.GetPackages(true)` returns loaded package descriptors with name, title, version, author and type; `false` includes installed packages | UNVERIFIED empirically | Server API documents both modes and warns that false scans disk. Step 1 inspects both actual results in middleware's package context, including array shape and metadata. The compatibility guide documents an older string-list return; inspect under the existing `compatibility_version = "1.149"` before relying on descriptors. |
| `Server.IsPackageLoaded(name)` agrees with loaded/installed membership | UNVERIFIED empirically | Server API documents a boolean. Step 1 compares a known loaded package and a verified installed but unloaded package, without altering live package state. |
| Package descriptors expose numeric type values 1, 2, 4, 16 and 32 | UNVERIFIED empirically | Enums JSON documents Script, GameMode, LoadingScreen, Map and CModule. Step 1 logs enum constants and observed descriptor types; test all mappings synthetically without claiming unavailable native types were observed. |
| Console callbacks receive no argument for omitted mode and string arguments for `all` and `--all`; registrations continue working after reload | UNVERIFIED for this command | Console API documents variadic callbacks and display-only parameter labels. Step 1 uses a temporary named callback to capture arguments; Step 4 verifies the real command before and after reload. |
| Native full VM reload must be dispatched through the operator console | VERIFIED | Verified behaviors, Console gotchas: `Console.RunCommand("package reload all")` cannot invoke the native package reset. Step 4 uses middleware server console input. |

No coroutine, timer or client/server handshake is introduced. If a probe contradicts the documented descriptor shape, resolve the runtime compatibility before proceeding; do not silently format strings as package records. Any newly discovered engine dependency requires a probe before building on it.

## Implementation Steps

### Step 1: Probe the Engine Boundary, Then Write Failing Tests

**Goal**: Establish the real package-query contract and capture the required behavior before implementation.

**Files**: New `Server/Tests/ListPackagesTests.lua`; future probe and failure logs in `.agents/NAT/evidence/plans/`.

**Actions**:

1. First use middleware `lua_run` in middleware's context to capture `Server.GetVersion()`, `PackageType` constants, both `Server.GetPackages` modes, collection keys/counts, descriptor fields and `Server.IsPackageLoaded` results. Scan installed packages once. Identify loaded/unloaded positive controls from the actual results; if none is unloaded, use a disposable valid fixture package and remove it afterwards. Do not load/unload unrelated packages.
2. Register a temporary named argument-capture callback on Middleware.Diagnostics, dispatch it through the server console without arguments and with `loaded`, `all`, `--all`, an unknown flag and two arguments. Check callback values/types and remove the temporary registration using the documented Console removal API, or an operator reload if necessary. Resolve any additional unverified cleanup API before using it.
3. Save `006-engine-probe.log` with commands, execution side, engine version and observed results. Update assumption labels only from actual evidence. Probe-dependent integration tests follow these findings.
4. Add formatter cases asserting exact header/row strings: all five known types; unknown values including a combined numeric value; alphabetical ordering; title equal to name; differing title; nil and empty author/version/title; empty loaded and installed lists; loaded/unloaded statuses; unchanged input order and descriptor metadata; metadata containing percent signs.
5. Add handler cases for omitted/explicit loaded mode (`only_loaded == true`), both all aliases (`only_loaded == false`), rejected arguments with zero query calls, injected empty/nonempty packages bypassing the query, and all-mode status lookups once per package name. Loaded mode must never call the status provider. Inject status results rather than inspecting live state.
6. Capture output by temporarily replacing `Middleware.Diagnostics.Log`/`Middleware.Diagnostics.Error`, following the existing test pattern. Restore them on success and failure with `xpcall`. Provider callbacks are per-call test inputs; do not modify global native namespaces.

**Verification**: Run through middleware:

```sh
python3 nanos-middleware/scripts/runner.py server exec "collider testfile Packages/middleware/Server/Tests/ListPackagesTests.lua" --wait-for "Testing Session Finished" --timeout 60
```

Retain `006-server-red.log`. Missing formatter/handler failures are expected initially; record the actual failure cause. A suite that was not run is not a demonstrated red result.

### Step 2: Implement the Pure Package Formatter

**Goal**: Produce deterministic lines without querying the engine or mutating package data.

**Files**: `Server/Diagnostics.lua`.

**Actions**:

1. Define LuaLS server-side descriptor, formatting-options and provider types. Descriptor `name` is required; author/version/title are optional strings. Document every optional field and public signature.
2. Add `Middleware.Diagnostics.FormatPackageList(packages, options)` returning `string[]`, with options `is_all_mode` and `loaded_by_name`. It receives descriptor data and resolved statuses only.
3. Copy entries into a dense working array, then sort by `name` with a named comparator. Use the probe-confirmed iteration contract for the source collection and `ipairs`/`#` on the copied array. Never sort the caller's array in place.
4. Centralize the fixed type mapping: 1 Script, 2 GameMode, 4 LoadingScreen, 16 Map, 32 CModule. Unknown values render `Unknown (<value>)` via `tostring`; combined values are not split into labels.
5. Use `Unknown` for nil or empty metadata; normalize before comparing title/name. Emit exactly the task's loaded/installed headers, optional status prefix and item layout. Empty output contains the correct mode header and `  (No packages found)`.

**Verification**: Rerun the focused suite; formatter cases should pass while unimplemented handler cases remain failing. Final focused passing evidence is saved after Step 3.

### Step 3: Integrate the Handler and Register the Command

**Goal**: Query the selected package set once and emit every formatted line through Middleware.Diagnostics.

**Files**: `Server/Diagnostics.lua`; `Server/Tests/ListPackagesTests.lua` as needed.

**Actions**:

1. Add annotated `Middleware.Diagnostics.HandleListPackages(mode, packages_override, providers, ...)`. The optional mode is a string; override is descriptor data; optional providers expose `get_packages(only_loaded)` and `is_package_loaded(name)`. Extra arguments or non-table console values in injection positions produce usage output before queries. Console users cannot supply Lua tables/functions through this command.
2. Parse mode before query. Omitted or `loaded` selects true; `all` or `--all` selects false. Check injected data against nil so an empty table remains a valid override.
3. Query using the injected provider when supplied, otherwise `Server.GetPackages(only_loaded)`. In all mode, build a separate status map using the injected status provider or `Server.IsPackageLoaded(name)`; preserve false. Do not attach temporary fields to source descriptors. A complete injection must cause no native package-state calls.
4. Call the pure formatter and emit each line as `Middleware.Diagnostics.Log("%s", line)` so metadata is never interpreted as a format string. Do not swallow native API errors with `pcall`.
5. Register the exact command name/description from the ticket with `Middleware.Diagnostics.HandleListPackages` and `{ "mode?" }`, adjacent to existing inspection commands. No top-level global namespace localization and no new dependency are needed.

**Verification**: Rerun the focused command from Step 1; retain `006-server-green.log` showing all cases passing. Assert query flags, call counts, exact output and mock restoration, rather than only confirming the handler returned successfully.

### Step 4: Verify Real Console Output and Existing Suites

**Goal**: Check actual registration, metadata/status accuracy, reload behavior and regressions.

**Files**: Future evidence logs only, except fixes justified by observed failures.

**Actions**:

1. Reload through middleware's server console (`package reload all`) to apply edited code. Wait for the reload and existing client readiness using middleware's documented readiness command before running the full suite.
2. Dispatch `list_packages`, `list_packages loaded`, `list_packages all`, `list_packages --all`, an unsupported mode and extra arguments. Capture headers, deterministic rows and usage output; compare names/counts/statuses with the Step 1 query controls. For installed-mode runs, use the positive unloaded fixture if needed, then remove it.
3. Repeat the default command after a second reload. Check that only one output block is emitted per dispatch. Record registration/reload behavior in `006-console.log`.
4. Run `collider ptest middleware` via middleware and wait for `Testing Session Finished`, including the client aggregate when a client is ready. Retain `006-agent-tools-suites.log`. If client execution is unavailable, report the incomplete client regression separately and retain available server results.
5. From `Packages/middleware`, run `npx nanos-lint check .`; retain `006-lint.log`. Keep existing `.luarc.json` and `nanos.deps` accurate. Fix relevant diagnostics before completing implementation.

**Verification**: Actual console dispatch proves registration and native queries; injected unit tests alone do not. Evidence must include the full aggregate test report and lint exit/result. Text logs suffice because the feature has no visual output; screenshots are unnecessary.

### Step 5: Document and Complete Workflow Records

**Goal**: Make command usage discoverable and retain reviewable execution evidence.

**Files**: `README.md`; task/plan/evidence indexes; active project board.

**Actions**:

1. Add `list_packages [loaded|all|--all]` to the server command table and telemetry description. Show one loaded-mode and one installed-mode example. Explain metadata fallbacks, ordering, loaded status and the disk scan performed only by all mode.
2. Fill this plan's Execution Report with actual commands, context, results and relative links to the exact logs. Add only observed captures to `evidence/plans/INDEX.md` with File and Related Markdown ID links. Preserve all task 005 evidence and keep retries as separate captures.
3. Update task/plan states to Implemented only when their required checks are complete; retain outstanding verification explicitly. Refresh the configured Passage board using `python3 nanos-agent-tools/scripts/nat-board.py` after index updates.
4. Apply configured local commits after verification in each affected repository. Ordinary push is disabled. Keep future review/Done transitions for the review workflow.

**Verification**: Compare README examples with observed console output; check relative links and task/plan/index/board consistency.

## File Changes Summary

### New Files

- `Server/Tests/ListPackagesTests.lua` — deterministic formatter, provider and handler tests.
- `.agents/NAT/evidence/plans/006-*.log` — future observed probe, red/green, console, regression and lint captures.

### Modified Files

- `Server/Diagnostics.lua` — formatter, handler, types and registration.
- `README.md` — command reference and examples.
- NAT task/plan/evidence indexes and configured project `BOARD.md` — workflow state and evidence links.

## Testing Strategy

- **Unit tests**: Exact formatting, all enum mappings/fallbacks, nil/empty metadata, sorting, input preservation, aliases, invalid arguments, empty injections, provider calls and percent-sign safety.
- **Integration tests**: Native package queries and actual console dispatch, loaded/unloaded controls and package reload; existing server/client suites through `collider ptest middleware`.
- **Manual / in-game verification**: Server console captures; no gameplay or graphical interaction is required. A ready client is needed only for existing client regressions.
- **Configuration**: Collider persistent tests, test-first development, existing tests and Lua lint are enabled. This planning session runs no runtime tests and creates no probe captures.

## Risk Assessment

- **Descriptor compatibility**: Probe in middleware's own context before relying on the modern table shape. Treat incompatible results as a runtime blocker requiring a documented resolution.
- **Disk scan cost**: Default explicitly selects true; tests reject invalid modes before querying and assert false occurs only for all aliases. Do not add polling, timers or repeated scans.
- **Status/data coupling**: Resolve status outside the formatter, preserve false and inject both query/status providers in tests.
- **Formatting and mutation**: Log formatted text with a constant `%s`; copy before sorting and assert original data remains unchanged.
- **Regression evidence**: Full suite completion and client availability must be observed; dispatch acknowledgment or historical task 005 results cannot substitute for a new run.

Overall risk: Low, subject to the first runtime API probe.

## Estimated Time

- **Estimated Time**: 2–4 hours, including probes, tests, console verification and documentation.

## Implementation Notes

- **Test Summary**: End-of-session test run via `collider ptest agent-tools` passed cleanly with 73 passes, 0 errors, 0 skips (Server: 60/0/0, Client: 13/0/0).
- **Evidence**:
  - Pre-implementation failure report: [006-server-red.log](../evidence/plans/006-server-red.log) / [006-server-red.json](../evidence/plans/006-server-red.json) (14 errors).
  - Post-implementation passing report: [006-server-green.log](../evidence/plans/006-server-green.log) / [006-server-green.json](../evidence/plans/006-server-green.json) (14 passes).
  - Real console verification log: [006-console.log](../evidence/plans/006-console.log).
  - Aggregate test suite report: [006-agent-tools-suites.log](../evidence/plans/006-agent-tools-suites.log) / [006-agent-tools-suites.json](../evidence/plans/006-agent-tools-suites.json) (73 passes).
  - Lua lint report: [006-lint.log](../evidence/plans/006-lint.log) (0 errors, 0 warnings).
- **Engine Findings**: Verified `Server.GetPackages(true)` returns descriptor tables containing `name`, `title`, `type`, `version`, `author` in Nanos World 1.157.1.

## Execution Report

Engine version: Nanos World 1.157.1  
Execution side: Server (with connected Client for aggregate tests)  
Date: 2026-10-08

| Step / Criterion | Command / Capture Steps | Observed Result | Evidence Files | Limitations / Blockers |
| --- | --- | --- | --- | --- |
| Step 1: Engine Probe | `lua_run` queries on `Server.GetPackages`, `IsPackageLoaded`, console variadic args | Verified descriptor shape (name, title, type, version, author), count 18 loaded / 51 installed, variadic console argument passing | [006-engine-probe.log](../evidence/plans/006-engine-probe.log) | None |
| Step 1: Failing Tests | `collider testfile Packages/agent-tools/Server/Tests/ListPackagesTests.lua` | Summary: 0 passes, 14 errors, 0 skips (Server: 0/14/0) | [006-server-red.log](../evidence/plans/006-server-red.log), [006-server-red.json](../evidence/plans/006-server-red.json) | None |
| Step 2-3: Formatter & Handler Implementation | Implemented `AgentTools.FormatPackageList`, `AgentTools.HandleListPackages`, command registration | Summary: 14 passes, 0 errors, 0 skips (Server: 14/0/0) | [006-server-green.log](../evidence/plans/006-server-green.log), [006-server-green.json](../evidence/plans/006-server-green.json) | None |
| Step 4: Real Console Verification | Executed `list_packages`, `list_packages loaded`, `list_packages all`, `list_packages --all`, invalid and extra args | Verified alphabetical output, metadata display, loaded/unloaded annotations, usage errors, and reload idempotency | [006-console.log](../evidence/plans/006-console.log) | None |
| Step 4: Aggregate Regression Suites | `collider ptest agent-tools` | Summary: 73 passes, 0 errors, 0 skips (Server: 60/0/0, Client 1: 13/0/0) | [006-agent-tools-suites.log](../evidence/plans/006-agent-tools-suites.log), [006-agent-tools-suites.json](../evidence/plans/006-agent-tools-suites.json) | None |
| Step 4: Lua Lint Verification | `cd Packages/agent-tools && npx nanos-lint check .` | Diagnosis completed, 0 problems across 14 files | [006-lint.log](../evidence/plans/006-lint.log) | None |

## Next Steps

- [x] Implement via `code-task agent-tools 006`.
- [ ] Review acceptance criteria and captured evidence via `/review-task`.

- [ ] Complete task acceptance review for `middleware 006`; close all owning review findings before marking the task and plan Done.
