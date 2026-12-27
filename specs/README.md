# Specifications

Specifications for FoxyCat live here. Requirements in an accepted spec are binding: no implementation work starts before the spec PR has been merged. See [`docs/development-process.md`](../docs/development-process.md) for the workflow, requirement ID rules, and traceability conventions.

## Layout

```text
specs/<area>/<NNNN>-<slug>.md
```

| Area directory | Code | Scope |
| --- | --- | --- |
| `general` | `SYS` | Product scope, session flow, cross-component constraints |
| `config` | `CFG` | Configuration loading, schema, validation |
| `wm` | `WM` | `foxycat-wm` |
| `shell` | `SHELL` | `foxycat-shell` |
| `dm` | `DM` | `foxycat-dm` |
| `common` | `COMMON` | `foxycat-common` shared crates |
| `portal` | `PORTAL` | `foxycat-portal` |
| `terminal` | `TERM` | `foxycat-terminal` |
| `files` | `FILES` | `foxycat-files` |

Spec numbers are sequential within each area and are never reused. Spec document IDs are `SPEC-<AREA>-<NNN>` (three digits).

## Status

Front matter `status` is one of `draft`, `accepted`, `implemented`, `superseded` (see the development process).

## Authoring checklist

- [ ] Copy [`TEMPLATE.md`](TEMPLATE.md) into the right area directory and assign the next free spec number.
- [ ] Keep one spec focused on one coherent feature or problem.
- [ ] Write every requirement as a single testable statement with an ID and RFC 2119 priority.
- [ ] Never renumber or reuse requirement IDs.
- [ ] Describe how each requirement will be verified.
- [ ] Link related ADRs.
- [ ] Resolve open questions, or mark them explicitly as deferred with a decision, before setting `status: accepted`.

## Index

| Spec | Title | Status |
| --- | --- | --- |
| [SPEC-SYS-001](general/0001-product-scope.md) | FoxyCat Product Scope and Goals | accepted |
| [SPEC-DM-001](dm/0001-display-manager-greeter.md) | Display Manager Greeter | accepted |
| [SPEC-CFG-001](config/0001-configuration.md) | Configuration Loading and Validation | accepted |
| [SPEC-COMMON-001](common/0001-common-crates.md) | Shared Common Crates | accepted |
| [SPEC-WM-001](wm/0001-compositor-window-manager.md) | Wayland Compositor and Window Manager | accepted |
| [SPEC-SHELL-001](shell/0001-desktop-shell.md) | Desktop Shell | accepted |
| [SPEC-TERM-001](terminal/0001-terminal.md) | Terminal Emulator | accepted |
| [SPEC-FILES-001](files/0001-file-manager.md) | File Manager | accepted |
| [SPEC-PORTAL-001](portal/0001-portal-backend.md) | Desktop Portals Backend | accepted |
