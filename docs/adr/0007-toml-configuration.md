# ADR-0007: Use TOML for configuration

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat components need a human-editable configuration format that is easy to parse and validate in Rust and familiar to Linux desktop users.

## Decision

- All FoxyCat configuration files use TOML (UTF-8).
- Configuration parsing, schema validation, and XDG path resolution are provided by a shared crate in `foxycat-common` (`foxycat-config`).
- Exact file locations, precedence, schema, and error-handling behaviour are defined in `CFG` specifications, following the XDG Base Directory specification.
- Invalid configuration must produce a clear diagnostic rather than being silently ignored.

## Consequences

- Rust has mature TOML parsing and schema/deserialization crates with permissive licenses.
- Configuration is consistent across WM, shell, DM, and apps.
- Shared config tooling creates a dependency on `foxycat-common` for every component.
- TOML cannot express some structures as compactly as other formats; schemas should stay simple and well documented.
