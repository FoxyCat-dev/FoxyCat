# ADR-0006: License FoxyCat under MIT

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat is a permissive open-source project. The maintainer prefers MIT, and dependency licensing should stay simple and compatible.

## Decision

- All FoxyCat repositories are licensed under the MIT License (`LICENSE` in each repository, copyright "FoxyCat contributors").
- Dependencies linked into FoxyCat binaries must be distributable under licenses compatible with MIT distribution (for example MIT, Apache-2.0, BSD, ISC). GPL-family libraries must not be linked into FoxyCat code without a superseding ADR.
- Standalone GPL-licensed programs invoked as separate processes over IPC or command line (such as greetd) are allowed.

## Consequences

- FoxyCat code can be reused widely and is compatible with permissive Rust crates.
- Selected core dependencies are compatible: Smithay (MIT), iced (MIT), tiny-skia (BSD-3-Clause), and most Rust crates (MIT/Apache-2.0).
- GPL-only crates cannot be linked; alternatives must be found or approved by ADR.
- Third-party license notices must be preserved where required.
