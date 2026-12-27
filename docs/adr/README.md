# Architecture Decision Records

ADRs capture architectural decisions that are expensive to reverse or that constrain multiple components. The format is adapted from Michael Nygard's ADR template.

- Accepted ADRs are binding on specs and implementation.
- To change a decision, add a new ADR that supersedes the old one; do not rewrite history.
- File naming: `NNNN-short-title.md`. Statuses: `Proposed`, `Accepted`, `Superseded by ADR-XXXX`, `Deprecated`.

| ADR | Title | Status |
| --- | --- | --- |
| [ADR-0001](0001-rust-and-linux-components.md) | Implement FoxyCat in Rust on Linux system components | Accepted |
| [ADR-0002](0002-wayland-only.md) | Target Wayland only, with XWayland for X11 apps | Accepted |
| [ADR-0003](0003-smithay-compositor.md) | Build the compositor and WM on Smithay | Accepted |
| [ADR-0004](0004-iced-ui-toolkit.md) | Use iced as the GUI toolkit | Accepted |
| [ADR-0005](0005-greetd-display-manager.md) | Use greetd as the display manager backend | Accepted |
| [ADR-0006](0006-mit-license.md) | License FoxyCat under MIT | Accepted |
| [ADR-0007](0007-toml-configuration.md) | Use TOML for configuration | Accepted |
| [ADR-0008](0008-repository-layout.md) | Repository layout and naming | Accepted |
| [ADR-0009](0009-spec-driven-development.md) | Specification-driven development | Accepted |
| [ADR-0010](0010-iced-exwlshell-integration.md) | Use iced_exwlshell for iced Wayland shell integration | Accepted |
