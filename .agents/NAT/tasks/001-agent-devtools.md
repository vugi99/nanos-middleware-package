# Title: Agent WebUI DevTools and independent readiness

## Objective
Provide agent WebUI inspection and screenshots through nanos-middleware with a mandatory, independent middleware runtime package.

## Functional Specifications
- Move client readiness from agent-tools to middleware, including fresh joins and package reloads.
- Expose targeted WebUI listing, DOM inspection, asynchronous JavaScript expression results, and native DevTools open/close.
- Capture scoped Windows client/DevTools windows from Windows or WSL, without audio tooling.
- Use correlated requests, bounded results, explicit errors and deadlines; reject unsolicited client replies.
- Update NAT development rules: middleware mandatory; agent-tools optional and highly recommended for Lua diagnostics.

## Acceptance Criteria
- [x] Client readiness and WebUI requests work with agent-tools absent.
- [x] Light and full clients support inspection; full game and native DevTools screenshots are verified.
- [x] Stale replies, missing targets, malformed results and timeouts cannot report success.
- [x] Production tools include no audio capture.
- [x] Python regressions and nanos-lint pass; independent review addressed.

## Guidance
Write protocol tests first. Preserve spike-agent-observation. Keep server console execution authenticated by existing middleware IPC. Evaluate JavaScript only upon local console requests in development.

## Questions for the Implementer
None.
