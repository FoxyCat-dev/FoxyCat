# ADR-0001: Implement FoxyCat in Rust on Linux system components

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat is a new lightweight desktop environment for Linux. Both C++ and Rust were considered as the implementation language. FoxyCat should avoid depending on heavy desktop frameworks and should not reimplement operating-system primitives that Linux already provides.

## Decision

- All FoxyCat-authored code is written in Rust.
- Reuse existing Linux/system components for OS primitives: systemd/logind for sessions, PAM through greetd, D-Bus, PipeWire where needed, standard Wayland protocols, XWayland, and libinput/DRM/EGL through Smithay.
- Keep the dependency tree deliberate. FoxyCat's own GUI components do not link Qt or GTK (see ADR-0004).
- C/C++ is not used for FoxyCat's own code; third-party C libraries used by upstream crates are acceptable.

## Consequences

- Single language and toolchain (Cargo) across the compositor, shell, display manager greeter, shared crates, and apps; shared code is distributed as crates.
- Memory safety for most of the codebase, with `unsafe` confined to thin FFI/system-integration layers where necessary.
- Less code to maintain because authentication, session management, graphics backends, and protocols are delegated to existing components.
- Rust alone does not guarantee low memory use; lightweight targets must be defined and measured (see `SPEC-SYS-001`).
- Rust ecosystem and library licensing must be checked for MIT compatibility (ADR-0006).
