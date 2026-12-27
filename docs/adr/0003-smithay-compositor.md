# ADR-0003: Build the compositor and WM on Smithay

- Status: Accepted
- Date: 2026-12-27

## Context

A Wayland compositor is the foundation of FoxyCat's window manager and greeter. Writing a Wayland compositor from scratch is not realistic for this project. The realistic Rust options were Smithay (Rust-native) or wlroots (C) used from Rust.

## Decision

- Build `foxycat-wm` on [Smithay](https://github.com/Smithay/smithay) (MIT).
- Use existing Linux backends and libraries through Smithay: libinput, udev, DRM/GBM/EGL, XWayland, and Wayland protocols.
- GPU-accelerated rendering is the primary path. Smithay's pixman software renderer is the candidate fallback for systems without usable GPU acceleration; exact requirements and performance targets are defined by specs.
- Do not write the compositor from scratch. Do not use wlroots from Rust, to keep a single language and avoid Rust/C binding friction.

## Consequences

- The compositor is Rust-native and memory-safe, with shared crates and tooling across the project. COSMIC demonstrates that a full desktop compositor on Smithay is feasible.
- Smithay is a toolkit rather than a complete compositor: `foxycat-wm` must implement window-management policy, shell integration, protocols not provided by Smithay, input policy, and greeter mode itself.
- Smithay's API evolves; pin versions, keep up with upgrades, and isolate Smithay types behind FoxyCat's own modules where practical.
- Software-rendering support and its limits must be verified by prototypes and measured against lightweight targets.
