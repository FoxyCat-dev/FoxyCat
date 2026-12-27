# ADR-0004: Use iced as the GUI toolkit

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat needs a GUI toolkit for the shell, greeter, settings UI, and first-party apps. The project wants a design-conscious, lightweight result and does not want to use Qt or GTK4. Candidate Rust toolkits considered included iced and Slint.

## Decision

- Use [iced](https://github.com/iced-rs/iced) (MIT) as the GUI toolkit for FoxyCat's own GUI components.
- Use the wgpu renderer as the primary renderer and the tiny-skia CPU renderer as the fallback for environments without usable GPU acceleration.
- Do not link Qt or GTK into FoxyCat GUI components.
- Slint is not selected: its open-source license is GPLv3 (with commercial/royalty-free alternatives), which is incompatible with FoxyCat's MIT licensing.
- Building a custom widget toolkit from scratch is not selected for v1.
- iced does not natively integrate wlr-layer-shell surfaces needed by panels and the greeter. Keep layer-shell integration isolated behind `foxycat-common` (`foxycat-ui`) and evaluate `iced_exwlshell` (waycrate) or an equivalent thin integration layer in a spike before relying on it. If iced proves unsuitable for layer-shell surfaces, implement a thin FoxyCat integration layer or revisit this ADR.

## Consequences

- Declarative, Rust-native UI with a permissive license and no Qt/GTK runtime dependencies.
- CPU-only fallback is possible via tiny-skia, supporting the low-end hardware goal.
- Layer-shell/event-loop integration is a known technical risk and the first prototype area.
- Widgets, theme tokens, and common visual components are built by FoxyCat on top of iced; theme system details remain deferred.
- Upstream iced API changes may require adapting FoxyCat code.
