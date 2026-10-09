# Task 006: Add list_packages Console Command

## Ownership and Review Status

- **Package**: middleware
- **Status**: Implemented
- **Original Task**: agent-tools 006 (ID retained; transferred on 2026-10-09).
- **Required Review**: Pending task acceptance review via `review-task middleware 006`. Acceptance checkboxes and historical implementation evidence do not close this review.
- **Review Scope**: Verify the migrated `Middleware.Diagnostics` implementation, server/client regressions, command reporting and compatibility contracts. Historical agent-tools captures remain unchanged and do not establish acceptance of the middleware migration.

## Title
Add list_packages Console Command

## Objective
Introduce a `list_packages` server console command in `middleware` to query and inspect loaded (and optionally all installed) packages, their version, author, and package type, improving runtime state visibility for developers and autonomous agents.

## Functional Specifications

### 1. Console Command Registration
- Register the console command `list_packages` in `Packages/middleware/Server/Diagnostics.lua`:
  ```lua
  Middleware.Diagnostics.RegisterCommand(
      "list_packages",
      Middleware.Diagnostics.HandleListPackages,
      "Lists loaded (or all installed) packages and metadata",
      { "mode?" }
  )
  ```

### 2. Command Arguments and Data Query
- Support an optional mode argument (`"loaded"` vs `"all"` / `"--all"`):
  - **Default / `"loaded"`**: Query only active, loaded packages using `Server.GetPackages(true)` to avoid expensive disk scanning during live gameplay or test sessions.
  - **`"all"` / `"--all"`**: Query all installed packages on disk using `Server.GetPackages(false)`.
- When querying all installed packages, annotate each package with its active status using `Server.IsPackageLoaded(pkg.name)` (e.g. `[Loaded]` vs `[Unloaded]`).

### 3. PackageType Enum Mapping
- Map numeric `PackageType` values from the Nanos World engine to human-readable labels:
  - `1` -> `Script`
  - `2` -> `GameMode`
  - `4` -> `LoadingScreen`
  - `16` -> `Map`
  - `32` -> `CModule`
  - Any unmapped or novel type value -> `Unknown (<type>)`

### 4. Output Formatting & Determinism
- Extract formatting logic into a testable helper, e.g.:
  - `Middleware.Diagnostics.FormatPackageList(packages, options)`
- Output lines MUST be emitted via `Middleware.Diagnostics.Log` (the existing logging abstraction used by `list_players`, `list_entities`, etc.).
- Sort package entries alphabetically by `name` to ensure deterministic output in logs and test assertions.
- Header format:
  - Default / loaded: `=== Loaded Packages (<count>) ===`
  - All installed: `=== Installed Packages (<count>) ===`
- Item line format:
  - For default loaded mode:
    `  - [<type>] <name> (v<version>) by <author> - <title>`
    (or `  - [<type>] <name> (v<version>) by <author>` if title equals name)
  - For `"all"` mode:
    `  - [<status>] [<type>] <name> (v<version>) by <author> - <title>`
- Edge Cases:
  - Empty package list: emit `=== Loaded Packages (0) ===` followed by `  (No packages found)`.
  - Missing metadata: fallback gracefully if `author`, `version`, or `title` is nil or empty string (`"Unknown"`).

### 5. Dependency Injection for Testing
- `Middleware.Diagnostics.HandleListPackages` MUST support injectable packages data (e.g. `Middleware.Diagnostics.HandleListPackages(packages_override, ...)` or a mockable provider) so tests in `Server/Tests/` can run deterministically without mutating the server package state.

## Acceptance Criteria
- [x] Happy path (default): Executing `list_packages` without arguments lists all currently loaded packages via `Middleware.Diagnostics.Log` with their type, name, version, author, and title.
- [x] Argument parsing (`all`): Executing `list_packages all` or `list_packages --all` queries installed packages (`Server.GetPackages(false)`) and marks loaded vs unloaded status.
- [x] Enum mapping: Known `PackageType` numeric constants (`1`, `2`, `4`, `16`, `32`) format into readable strings (`Script`, `GameMode`, `LoadingScreen`, `Map`, `CModule`), and unrecognized values display a clean fallback (`Unknown (<value>)`).
- [x] Deterministic sorting: Output rows are sorted alphabetically by package name.
- [x] Graceful fallback: Missing metadata (nil version, author, title) and empty package collections do not error and format safely.
- [x] Modular handler: `Middleware.Diagnostics.HandleListPackages` accepts optional injected packages data for testing.
- [x] Test coverage: Comprehensive unit tests in `Packages/middleware/Server/Tests/ListPackagesTests.lua` verifying output formatting, flag handling, sorting, and edge cases.
- [x] Test-first (when applicable): Test suite is written and verified before finalizing the handler implementation.
- [x] Evidence retained (when applicable): Pre-implementation failure and post-implementation passing results are saved under `.agents/NAT/evidence/` and indexed in `INDEX.md`.
- [x] Standards compliance: Code conforms to Nanos World Lua scripting rules (no localization of global namespace, explicit typing annotations) and passes `npx nanos-lint check .`.

## Guidance
### File Locations
- `Packages/middleware/Server/Diagnostics.lua`: Command registration and handler implementation (`Middleware.Diagnostics.HandleListPackages`, `Middleware.Diagnostics.FormatPackageList`).
- `Packages/middleware/Server/Tests/ListPackagesTests.lua`: Test suite verifying output formatting and argument behavior.

### Code Pattern
```lua
---🟦 Server
---Formats a list of package descriptor tables into log output lines.
---@param packages table[] List of package tables from Server.GetPackages()
---@param is_all_mode? boolean Whether all installed packages are being displayed
---@return string[] lines Formatted log lines
function Middleware.Diagnostics.FormatPackageList(packages, is_all_mode)
    -- ...
end

---🟦 Server
---list_packages console command handler.
---@param ... any Command arguments (optional "all" flag, or injected packages table for testing)
function Middleware.Diagnostics.HandleListPackages(...)
    -- ...
end

Middleware.Diagnostics.RegisterCommand(
    "list_packages",
    Middleware.Diagnostics.HandleListPackages,
    "Lists loaded (or all installed) packages and metadata",
    { "mode?" }
)
```

## Questions for the Implementer
None
