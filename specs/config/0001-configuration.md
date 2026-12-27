---
spec: SPEC-CFG-001
title: Configuration Loading and Validation
status: draft
area: CFG
adrs: [ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-CFG-001: Configuration Loading and Validation

## Summary

This specification defines how FoxyCat components discover, load, merge, and validate their TOML configuration. The shared behavior lives in `foxycat-config` (in `foxycat-common`); each component defines its own configuration schema and value constraints.

## Motivation and goals

- Consistent configuration behavior across `foxycat-wm`, `foxycat-shell`, `foxycat-dm`, `foxycat-portal`, and first-party apps.
- Human-friendly TOML files with predictable locations following the XDG Base Directory specification.
- Clear, actionable diagnostics for syntax errors, unknown keys, wrong types, and invalid values.
- Safe behavior with broken configuration: a typo must not brick the login screen or desktop session.

## Non-goals

- Defining the schema (keys, types, value ranges, defaults) of individual components. Those belong to the component specifications (`WM`, `SHELL`, `DM`, etc.); this specification defines only the common loading, merging, validation, and diagnostics framework.
- Live reload triggers and UI for applying configuration changes; component specifications decide whether and how reload works.
- State files (for example `foxycat-dm`'s `state.toml`) and session/runtime data; those follow their own specifications and the XDG State Directory.
- Command-line parsing beyond the optional `--config` override described below.
- Secrets management; configuration files are plain text readable by their owner or all users for system files.

## Scenarios

- **S1 — No config files:** A fresh install has neither system nor user files. Components start with built-in defaults.
- **S2 — User override:** The user sets one key in `~/.config/foxycat/wm.toml`; other keys from `/etc/foxycat/wm.toml` and built-in defaults remain effective.
- **S3 — Nested tables:** System config sets `[bar] height = 32`; user config sets `[bar] position = "top"`. The merged result has both keys.
- **S4 — Replace value:** System config defines an array; the user config defines a different array for the same key. The user array replaces the system array entirely.
- **S5 — Typo in key:** The user writes `[bar] hieght = 40`. The component warns about the unknown key with file and key path, ignores it, and otherwise runs normally.
- **S6 — Invalid value:** The user sets a value with the wrong type (for example `height = "tall"`). The component reports a validation error, starts with built-in defaults for that component's configuration, and does not crash.
- **S7 — Syntax error:** A file is not valid TOML. The component reports an error with the file path and line/column, and falls back to built-in defaults.
- **S8 — Unreadable file:** A config file exists but cannot be read (for example a permissions problem). The component reports an error and falls back to built-in defaults.
- **S9 — Greeter context:** `foxycat-dm` runs as the unprivileged greeter account. Administrators configure it through the system file `/etc/foxycat/dm.toml`; the greeter account's own user config directory is normally empty.

## Requirements

### Functional requirements

- **FR-CFG-001 (MUST)** — All FoxyCat configuration files MUST be TOML encoded as UTF-8. Each component uses the file name `<component>.toml`, where `<component>` is one of the documented component identifiers (initially `wm`, `shell`, `dm`, `portal`, `terminal`, `files`).
- **FR-CFG-002 (MUST)** — Configuration layers MUST be read from:
  1. built-in defaults compiled into the component;
  2. the system file `/etc/foxycat/<component>.toml`;
  3. the user file `$XDG_CONFIG_HOME/foxycat/<component>.toml`, using `~/.config/foxycat/<component>.toml` when `XDG_CONFIG_HOME` is unset or empty.
- **FR-CFG-003 (MUST)** — Layer precedence MUST be built-in defaults < system file < user file. TOML tables MUST be merged recursively across layers; scalar values and arrays in a higher layer MUST replace the entire lower-layer value. A table in one layer conflicting with a non-table value in another layer MUST be reported as a validation error at that key path.
- **FR-CFG-004 (MUST)** — A missing configuration file or missing `/etc/foxycat` directory MUST NOT be an error; that layer simply contributes nothing. A file that exists but cannot be opened or read MUST be reported as an error.
- **FR-CFG-005 (MUST; policy pending confirmation)** — Unknown keys MUST be reported as warnings with the source file and full dotted key path, and MUST NOT be silently ignored. Unknown keys MUST be skipped so that one typo does not discard unrelated valid settings. (See Open questions for the alternative strict policy.)
- **FR-CFG-006 (MUST; policy pending confirmation)** — Syntax errors (invalid TOML/UTF-8), read errors (FR-CFG-004), type errors, range/constraint errors, and merge conflicts MUST be reported as errors. On any such error, the component MUST NOT crash; it MUST continue with its built-in default configuration for that component and MUST emit the diagnostics. Graphically user-facing components SHOULD surface the diagnostic to the user (for example a shell notification/OSD; the greeter SHOULD show a non-blocking error banner), in addition to logging. (See Open questions for the fail-fast alternative.)
- **FR-CFG-007 (MUST)** — Every diagnostic MUST include: severity (`warning` or `error`), component identifier, source file path (except built-in defaults), dotted key path when applicable, a human-readable message, and line/column information for TOML syntax errors when the parser provides it. Key paths and line/column information MUST refer to the layer that introduced the problem, not the merged result. Diagnostics MUST be logged to stderr/journald by the component.
- **FR-CFG-008 (MUST)** — Discovery, layer merging, diagnostic formatting, and generic TOML decoding MUST be provided by a shared crate (`foxycat-config`) in `foxycat-common`, used by every FoxyCat component. Each component MUST define a typed schema with explicit defaults and value constraints and MUST validate the merged result before use.
- **FR-CFG-009 (SHOULD)** — Components that accept configuration from a command line SHOULD support `--config <path>`: when given, only that file is loaded instead of the system and user layers (built-in defaults still apply underneath), and the same merge/validation/diagnostics rules apply.

### Non-functional requirements

- **NFR-CFG-001 (MUST)** — Configuration loading and validation MUST NOT panic on any input, including invalid UTF-8, arbitrary malformed TOML, deeply nested tables, wrong types, or merge conflicts. Such inputs MUST produce diagnostics instead.
- **NFR-CFG-002 (SHOULD)** — Validation of the merged configuration SHOULD complete quickly enough not to delay component startup perceptibly (target: under 50 ms for typical configuration files on Reference Hardware B); no network or external process access is required to load configuration.

## Design details

### Layer resolution

```text
built-in defaults
  < /etc/foxycat/<component>.toml        (absent is fine; read error is a diagnostic)
  < $XDG_CONFIG_HOME/foxycat/<component>.toml   (default ~/.config/foxycat/...)
```

- The greeter account's `$HOME`/`$XDG_CONFIG_HOME` is used when `foxycat-dm` runs as the greeter user; administrators are expected to use `/etc/foxycat/dm.toml`.
- Built-in defaults are authoritative for keys omitted from all files; component specs define every default value.
- `$XDG_CONFIG_HOME` is used only when set to a non-empty value, following the XDG Base Directory specification. Relative-path validation of the XDG variable itself is not required beyond the common convention of ignoring empty values.
- Optional CLI override (`--config <path>`): replaces both file layers, still layered over built-in defaults, still validated.

### Merge semantics

| Lower layer | Higher layer | Result |
| --- | --- | --- |
| table | table | recursively merged key by key |
| scalar or array | scalar or array | higher layer replaces lower layer |
| table | scalar/array | validation error at key path |
| scalar/array | table | validation error at key path |
| absent | any value | higher layer value |

- Array elements are never concatenated.
- Merging happens before typed validation; validation then checks types, required relationships, and value ranges defined by the component schema.

### Diagnostics

Example diagnostic lines (exact wording is illustrative):

```text
warning: foxycat-wm: /home/alice/.config/foxycat/wm.toml: bar.hieght: unknown key (ignored)
error: foxycat-wm: /home/alice/.config/foxycat/wm.toml: bar.height: expected integer, got string
error: foxycat-shell: /etc/foxycat/shell.toml:12:5: invalid TOML: expected `=`
```

- Unknown keys are reported once per occurrence in the layer where they appear (not repeated for lower layers).
- When validation fails under the default policy, diagnostics are logged and the component runs with built-in defaults; diagnostics produced while validating the discarded configuration are still reported.
- Diagnostics MUST NOT contain unrelated keys or secret material; config is not expected to hold secrets, but diagnostics only quote the offending value when useful and bounded in size.

### Shared crate boundary (`foxycat-config`)

- Responsibilities: resolve paths, read layers, parse TOML, merge tables, collect diagnostics, deserialize into the component's typed schema, validate.
- Component crates provide typed configuration structs, `Default` values, and validation rules (for example numeric ranges).
- The crate must be usable with no async runtime, no Qt/GTK, and only MIT-compatible permissive dependencies (for example a TOML parser and serde-style serialization crates).

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-CFG-001, FR-CFG-002, FR-CFG-003, FR-CFG-004 | Unit tests with temporary directories covering all layers, missing files, read errors, deep merge, array/scalar replacement, and table-vs-scalar conflicts |
| FR-CFG-005 | Unit tests with fixture files containing unknown keys at top level and in nested tables; diagnostics include file and full key path |
| FR-CFG-006 | Unit tests for syntax, UTF-8, type, range, and merge errors; component tests confirm fallback to built-in defaults and no crash; UI notification/banner smoke tests |
| FR-CFG-007 | Snapshot tests for diagnostic formatting, including file path, key path, severity, and TOML line/column |
| FR-CFG-008 | Review check that each component uses `foxycat-config`; per-component schema validation tests |
| FR-CFG-009 | Unit tests for `--config` override: only that file loaded over built-in defaults; errors handled identically |
| NFR-CFG-001 | Property/fuzz tests feeding arbitrary/malformed TOML and UTF-8; assert no panics |
| NFR-CFG-002 | Micro-benchmark on Reference Hardware B with representative configuration files |

## Open questions

- [ ] **Error policy:** Proposed default (specified in FR-CFG-005/FR-CFG-006): unknown keys are warnings and skipped; all other validation/syntax errors fall back to built-in defaults for the component with clear diagnostics (so the greeter/desktop never fails to start because of a typo). Alternatives: strict fail-fast on any error and/or treat unknown keys as errors. Confirm the proposed policy or pick an alternative.
- [ ] **System config directory:** Proposed `/etc/foxycat/<component>.toml` for administrator overrides with built-in defaults compiled in (no `/usr/share/foxycat` vendor-defaults layer). Confirm this is acceptable for all target systemd+logind distributions.

## References

- ADR-0007: Use TOML for configuration
- ADR-0006: License FoxyCat under MIT
- `SPEC-SYS-001`: FR-SYS-006 (TOML configuration and clear diagnostics)
- XDG Base Directory Specification
- TOML 1.0.0 specification
