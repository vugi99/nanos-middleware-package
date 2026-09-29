# NAT Directory Guide

This guide is copied to `.agents/NAT/AGENTS.md` by the NAT structure initializer. It explains where NAT-managed records belong in a package or project.

Before NAT work, read `nanos-agent-tools/Config.md` and run `python3 nanos-agent-tools/scripts/nat-config.py --package Packages/<package-name> --project Projects/<project-name> --sources` with applicable targets. Optional `.agents/NAT/Config.json` contains only local overrides. Effective settings control which records are written and whether Git, `gh`, client testing, lint, and tests are used.

## Directory Layout

The `.agents/NAT/` directory is the root for all NAT-managed documentation and workflow records.

Every initialized NAT directory contains:

- `AGENTS.md`: this guide, copied from the installed NAT version. The initializer preserves an existing file so local instructions are not overwritten.
- `NAT-VERSION`: the version of `nanos-agent-tools` used to initialize or explicitly accept the directory structure.
- `issues/`: imported GitHub issues and their index when enabled.
- `reviews/`: enabled review reports and indexes.

Package NAT directories may also contain:

- `Specification.md`, `rules.md`, `limitations.md`, and `workarounds.md` when enabled.
- `tasks/`, `plans/`, and `wiki/` when enabled.
- `reviews/bugs/`, `reviews/code/`, `reviews/perf/`, `reviews/security/`, `reviews/architecture/`, and `reviews/tasks/`.

Project NAT directories may also contain:

- `Idea.md`, `Project.md`, `Specification.md`, and `rules.md`.
- `packages/` for package specifications and the project package index.
- `dependencies/` for the project dependency index and `development-order.md` for development phases.
- `reviews/architecture/` for project-wide architecture reviews.

Use the package's own `.agents/NAT/` for package-specific work. Use the project root's `.agents/NAT/` for multi-package project records. Keep source code and human-facing package documentation in their normal package locations.

## Deliver the Requested Result

Write repository artifacts for their future readers, using the original requirement and final state. Treat corrections as constraints on the result, not text to repeat: remove what the user asked to remove from the requested location; do not relocate it or add notes that it was removed. Do not add chat references, draft history, apologies, or AI self-reference to comments, docstrings, names, test descriptions, documentation, commit messages, or PR text. Add comments only for durable rationale, invariants, constraints, or behavior that future maintainers need. Keep the final handoff concise and focused on the result, validation, and material caveats.

## Initialize Before Writing

From the Nanos server workspace root, run the initializer before creating or changing NAT-managed files:

```sh
python3 nanos-agent-tools/scripts/ensure-docs-structure.py \
  Packages/<package-name>/.agents/NAT --kind package

python3 nanos-agent-tools/scripts/ensure-docs-structure.py \
  Projects/<project-name>/.agents/NAT --kind project
```

When `files.enabled` is false, the initializer leaves the target unchanged. Otherwise it creates a missing target directory, creates enabled structure folders and package templates, and copies this guide to `AGENTS.md` when that file is absent. It preserves existing documentation, local `AGENTS.md`, and local `Config.json` instructions.

If `NAT-VERSION` differs from the installed `nanos-agent-tools/VERSION`, the initializer makes no changes and reports that the directory needs migration. Use `/nat-migration` to inspect the versioned migration guides, migrate the package or project, and then rerun the initializer. `--force` / `-f` only accepts the current version marker; it does not migrate files and is allowed only when the installed NAT version contains `-dev`.
