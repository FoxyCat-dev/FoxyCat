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
| `foxycat-portal` | portal backend | FoxyCat's own `xdg-desktop-portal` backend; in scope, interfaces and milestones defined by a `PORTAL` spec |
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

## UI conventions

- **Icons are image assets, not text:** icon-style controls (navigation arrows, add/close/minimize/maximize, view/sort toggles, power/session icons, and similar) MUST render from bundled theme icon tokens or component image assets (PNG/SVG handles), never Unicode/ASCII characters or text glyphs standing in for icons. Use text only for actual labels, values, and punctuation.
- New icons are added as antialiased monochrome image assets and checked at their rendered size; prefer theme tokens/bundled icon references where the semantic icon belongs to `foxycat-theme`, otherwise keep a component-local asset such as `assets/plus.png`.

## Compatibility and performance scope

- Target: any Linux distribution providing systemd, logind, and a working Wayland/DRM stack. Arch Linux is the primary development and testing distribution, but no Arch-specific assumptions are allowed in base components.
- Reference hardware and numeric lightweight targets are defined in [`SPEC-SYS-001`](../specs/general/0001-product-scope.md): Reference Hardware B is a 2 GB RAM PC with an early-2010s integrated GPU; targets include at most 300 MiB idle memory (PSS) for `foxycat-wm` + `foxycat-shell` and at most 3 seconds from authentication to a usable desktop.
- First-party apps initially: terminal and file manager. Other apps may follow, each in its own `foxycat-<name>` repository.

## Build and development considerations

- Rust with Smithay and iced/wgpu has a heavy first-time compile and link. Clean builds take several minutes on a 4-core-class machine and can be much slower on weak hardware; on Reference Hardware B (2 GB RAM), building and especially linking FoxyCat may exhaust memory. Reference Hardware B is a runtime target, not a build machine: development happens on Reference Hardware A or CI, and Reference Hardware B runs prebuilt binaries.
- Incremental builds are much faster than clean builds; the full dependency graph is only rebuilt after dependency or profile changes.
- CI and release builds run on GitHub Actions with standard hosted runners (4 vCPU / 16 GB RAM class) and Cargo dependency caching. Release artifacts are attached to GitHub Releases; Reference Hardware B installs prebuilt binaries. Hardware-specific checks that hosted runners cannot perform (real DRM/seat, login on Reference Hardware B, GPU behavior) are run manually on Reference Hardware A/B.
- Keep Cargo `target/` caches (and optionally `sccache`), use debug builds during development, avoid LTO in development/test profiles, and use a fast linker such as `lld` or `mold` when available.
- Gate optional renderers/features (for example iced's wgpu versus tiny-skia renderers, optional Smithay features) so low-end builds do not compile unused functionality.
- The first implementation spike measures clean/incremental build time, build memory, binary size, and idle memory on Reference Hardware A.

## Deferred areas

- Final theme system: only theme tokens are designed for now.
- Software-rendering-only environments (no usable GPU): best-effort fallback, not a hard target.
- Portal interface coverage and delivery milestones: `foxycat-portal` is in scope; its first interfaces are defined by `PORTAL` specs.
- Repositories for additional apps, settings (if split from the shell), theme assets, and website.

New repositories or architectural changes require an ADR update or a new ADR (see [ADR-0008](adr/0008-repository-layout.md)).
