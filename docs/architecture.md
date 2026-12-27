# FoxyCat Architecture Overview

This document is an orientation map, not a specification. Requirements and detailed behaviour are defined in [`specs/`](../specs/). If this document conflicts with an accepted spec or ADR, the spec or ADR wins.

## Session overview

FoxyCat is Wayland-only. X11 applications run through XWayland inside a FoxyCat session; there is no X11 session or X11 window manager.

```text
boot
  │
  ▼
greetd (system daemon: PAM authentication, logind session launch)
  │  runs as unprivileged greeter user
  ▼
foxycat-wm --greeter  +  foxycat-dm greeter UI
  │  user selects a session, enters credentials
  ▼
greetd starts the selected Wayland session (.desktop entry)
  │
  ▼
foxycat-wm  ── IPC (foxycat-common) ──  foxycat-shell
  │                                       panel / launcher / notifications / OSD / lock UI / settings
  ├── XWayland (X11 apps)
  ├── first-party apps: foxycat-terminal, foxycat-files
  └── xdg-desktop-portal + backend (foxycat-portal, later)
```

## Technology decisions

| Concern | Choice | Record |
| --- | --- | --- |
| Implementation language | Rust, reusing Linux system components for OS primitives | ADR-0001 |
| Display server | Wayland only; XWayland for X11 apps | ADR-0002 |
| Compositor / WM foundation | Smithay (pixman software renderer available for GPU-less fallback) | ADR-0003 |
| GUI toolkit | iced (wgpu renderer; tiny-skia CPU renderer as fallback) | ADR-0004 |
| Display manager | greetd as backend + FoxyCat greeter | ADR-0005 |
| Configuration format | TOML | ADR-0007 |
| License | MIT | ADR-0006 |

## Components and repositories

All repositories live under the `foxycat-dev` GitHub organization.

| Repository | Components | Responsibility |
| --- | --- | --- |
| `foxycat` (meta) | — | Specs, ADRs, cross-component docs, packaging, integration tests, release tooling |
| `foxycat-wm` | compositor, WM | Wayland compositor and window management: outputs, inputs, toplevels, focus, decorations, XWayland, layer-shell, session lock support, greeter mode, IPC server |
| `foxycat-dm` | greeter | Login UI and session picker for greetd, greeter configuration, FoxyCat session entry |
| `foxycat-shell` | desktop shell | Panel, launcher, notifications, OSD, lock screen UI, logout/power dialog, settings UI (initially) |
| `foxycat-common` | shared crates | Configuration loading/validation, theme tokens, WM↔shell IPC, shared UI integration (layer-shell/iced glue) |
| `foxycat-portal` | portal backend | `xdg-desktop-portal` backend (timing TBD; see open questions) |
| `foxycat-terminal` | terminal | Terminal emulator app; PTY/ANSI core via `alacritty_terminal`, FoxyCat UI and integration |
| `foxycat-files` | file manager | File manager app built with iced |

### Shared crates in `foxycat-common`

Working names only; details are defined by specifications.

- `foxycat-config` — TOML loading, schema validation, XDG base-directory resolution
- `foxycat-theme` — theme tokens (colors, radii, typography, spacing, icon references); theme system itself is deferred
- `foxycat-ipc` — messages and transport between `foxycat-wm` and `foxycat-shell` (and later apps)
- `foxycat-ui` — iced integration helpers and layer-shell/session-lock glue so other components do not each reinvent it

## System integration boundaries

FoxyCat uses existing Linux components instead of reimplementing them:

- **Authentication and sessions:** greetd (PAM, logind, VT handling); FoxyCat provides the greeter and session entry.
- **Compositor backends:** Smithay consumes libinput, udev, DRM/GBM/EGL, XWayland, and standard Wayland protocols.
- **Desktop integration:** D-Bus (notifications, polkit agent, portal, logind), PipeWire (screen capture, audio where relevant), XDG Base Directory and Desktop Entry specifications, systemd user units.
- **Wayland protocols:** xdg-shell, wlr-layer-shell, ext-session-lock-v1, and related standard protocols as required by specs.

FoxyCat's own GUI components use iced and do not link Qt or GTK.

## Compatibility and performance scope

- Target: any Linux distribution providing systemd, logind, and a working Wayland/DRM stack. Arch Linux is the primary development and testing distribution, but no Arch-specific assumptions are allowed in base components.
- Reference hardware and numeric lightweight targets are defined in [`SPEC-SYS-001`](../specs/general/0001-product-scope.md) and are still being finalized.
- First-party apps initially: terminal and file manager. Other apps may follow, each in its own `foxycat-<name>` repository.

## Deferred areas

- Final theme system: only theme tokens are designed for now.
- xdg-desktop-portal backend: scope and timing depend on whether a GTK-based fallback portal is acceptable in the interim.
- Exact software-rendering support expectations for machines without a usable GPU.
- Repositories for additional apps, settings (if split from the shell), theme assets, and website.

New repositories or architectural changes require an ADR update or a new ADR (see [ADR-0008](adr/0008-repository-layout.md)).
