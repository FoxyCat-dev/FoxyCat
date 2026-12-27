---
spec: SPEC-SYS-001
title: FoxyCat Product Scope and Goals
status: draft
area: SYS
adrs: [ADR-0001, ADR-0002, ADR-0003, ADR-0004, ADR-0005, ADR-0006, ADR-0007, ADR-0008, ADR-0009]
supersedes: []
superseded_by: []
---

# SPEC-SYS-001: FoxyCat Product Scope and Goals

## Summary

FoxyCat is a lightweight, design-conscious Linux desktop environment. It consists of a Wayland compositor and window manager, a desktop shell, a display manager greeter built on greetd, shared Rust crates, and first-party apps, distributed under the MIT license. It targets Linux distributions that provide systemd and logind, uses TOML for configuration, and is developed specification-first.

## Motivation and goals

- Provide a complete, pleasant desktop session from login to logout: greeter, window manager/compositor, shell, and first-party apps.
- Stay light on resources: comfortable on a modern PC, and aimed at remaining comfortably usable on a 2 GB RAM machine.
- Care about design: consistent, intentional visuals and interactions, without depending on Qt or GTK.
- Reuse Linux components for OS primitives and write FoxyCat-specific parts in Rust.
- Keep the architecture and repository count manageable for solo or small-team maintenance.

## Non-goals

- X11 sessions, X11 window managers, or X11 display manager greeters (X11 apps are supported through XWayland — ADR-0002).
- Distributions that do not provide systemd and logind (for example systems relying only on elogind or seatd).
- A full suite of desktop apps beyond the terminal and file manager in the initial scope.
- The final theme system. Only theme tokens are designed now; a theme system is added later.
- A standalone FoxyCat login daemon replacing greetd (ADR-0005).
- Multi-seat and remote graphical sessions in the initial scope.

## Target environment

- **Supported systems:** Linux distributions with systemd, logind, and a working Wayland/DRM stack. Arch Linux is the primary development and testing distribution, but base components must not depend on Arch-specific paths, patches, or packages.
- **Reference Hardware A:** the maintainer's current PC (modern, sufficient RAM), used for development.
- **Reference Hardware B:** an older PC with 2 GB RAM and an integrated GPU. Exact specifications are listed under Open Questions.

## System components

| Repository | Responsibility |
| --- | --- |
| `foxycat-dm` | Greeter UI, session picker, greeter configuration, and FoxyCat session entry, built on greetd (ADR-0005) |
| `foxycat-wm` | Wayland compositor and window manager on Smithay (ADR-0003), including XWayland, layer-shell, session-lock support, IPC, and greeter mode |
| `foxycat-shell` | Panel, launcher, notifications, OSD, lock screen UI, logout/power dialog, and initial settings UI |
| `foxycat-common` | Shared crates: configuration, theme tokens, IPC, and UI integration (layer-shell glue) |
| `foxycat-portal` | `xdg-desktop-portal` backend (scope and timing TBD) |
| `foxycat-terminal` | Terminal emulator app, reusing `alacritty_terminal` for the PTY/ANSI core with a FoxyCat UI |
| `foxycat-files` | File manager app using iced |

## Scenarios

- **S1 — Login:** On boot, greetd starts the FoxyCat greeter. The user picks the FoxyCat session, enters credentials, and is authenticated by greetd.
- **S2 — Desktop session:** After authentication, `foxycat-wm` and `foxycat-shell` start and present a usable desktop.
- **S3 — Apps:** The user launches the terminal and file manager from the shell.
- **S4 — X11 app:** The user runs an X11 application, which is displayed and managed through XWayland.
- **S5 — Logout:** The user logs out; the session exits cleanly and the greeter reappears.
- **S6 — Low-end PC:** The user logs in on Reference Hardware B and performs everyday desktop tasks comfortably.

## Requirements

### Functional requirements

- **FR-SYS-001 (MUST)** — FoxyCat MUST provide a graphical login flow in which `foxycat-dm` runs as a greetd greeter, authenticates the user through greetd, and starts the selected Wayland session.
- **FR-SYS-002 (MUST)** — After login, a FoxyCat session MUST start `foxycat-wm` and `foxycat-shell` and present a usable desktop; logging out MUST end the session cleanly and return to the greeter.
- **FR-SYS-003 (MUST)** — FoxyCat MUST install a standard Wayland session desktop entry at `/usr/share/wayland-sessions/foxycat.desktop` (XDG Desktop Entry specification) so the session can be selected from FoxyCat's greeter and other compliant display managers, and the session MUST export `XDG_SESSION_TYPE=wayland` and `XDG_CURRENT_DESKTOP=FoxyCat`.
- **FR-SYS-004 (MUST)** — `foxycat-dm` MUST discover selectable Wayland sessions from the standard XDG session directories (such as `/usr/share/wayland-sessions`) and start the selected session through greetd.
- **FR-SYS-005 (MUST)** — FoxyCat MUST provide `foxycat-terminal` and `foxycat-files` as first-party applications that can be launched from the shell.
- **FR-SYS-006 (MUST)** — All FoxyCat components MUST load their configuration from TOML files through the shared configuration handling in `foxycat-common`, and invalid configuration MUST produce a clear diagnostic rather than being silently ignored.
- **FR-SYS-007 (SHOULD)** — FoxyCat GUI components SHOULD obtain colors, corner radii, typography, spacing, and icon references from theme tokens, so a theme system can be introduced later without rewriting UI code.
- **FR-SYS-008 (MUST)** — Greeter mode and normal mode of `foxycat-wm` MUST share the same compositor implementation; greeter mode MUST NOT start the desktop shell or user applications.
- **FR-SYS-009 (MUST)** — `foxycat-wm` MUST start and manage XWayland when available so X11 applications can run inside a FoxyCat session.

### Non-functional requirements

- **NFR-SYS-001 (MUST)** — FoxyCat-authored GUI components MUST NOT link or require Qt or GTK; GUI components use iced (ADR-0004).
- **NFR-SYS-002 (SHOULD; target pending confirmation)** — On Reference Hardware B, at idle after login, the combined memory (proportional set size) of `foxycat-wm` and `foxycat-shell` SHOULD be at most 300 MiB.
- **NFR-SYS-003 (SHOULD; target pending confirmation)** — On Reference Hardware B, the time from successful authentication to a usable desktop SHOULD be at most 3 seconds.
- **NFR-SYS-004 (MUST)** — FoxyCat MUST support hardware-accelerated rendering on GPUs supported by the Linux DRM/Mesa stack, including integrated GPUs.
- **NFR-SYS-005 (SHOULD)** — FoxyCat SHOULD remain usable without GPU acceleration through CPU-based software rendering, accepting reduced visual effects.
- **NFR-SYS-006 (MUST)** — Base components MUST NOT rely on distribution-specific paths, patches, or dependencies and MUST run on any Linux distribution providing systemd, logind, and the required standard Linux/Wayland libraries.
- **NFR-SYS-007 (MUST)** — FoxyCat MUST be distributable under the MIT license and link only dependencies compatible with MIT distribution (ADR-0006).

## Design details

- **Session entry:** The FoxyCat session entry lives at `/usr/share/wayland-sessions/foxycat.desktop` and is owned by the packaging of `foxycat-wm` or `foxycat-dm` (final package ownership is defined in the packaging docs). Other display managers may start the same entry.
- **Greeter rendering:** `foxycat-dm`'s greeter UI is hosted by `foxycat-wm` in greeter mode, using the shared iced UI stack and theme tokens, so the greeter and desktop share the same visual foundation.
- **Configuration:** TOML, handled by `foxycat-common`. Paths, precedence, and schema are defined by future `CFG` specifications.
- **Theming:** Theme tokens cover colors, radii, typography, spacing, and icon references. The token layer is an implementation concern of `foxycat-common`; the theme system itself is deferred.
- **Apps:** `foxycat-terminal` reuses `alacritty_terminal` for PTY and ANSI handling and implements its own UI and integration. `foxycat-files` is built with iced.
- **Portals:** The base session does not require `foxycat-portal` for login, window management, shell, or the first-party apps' own file dialogs. Portal-dependent features (sandboxed app file access dialogs, screenshots, screen sharing) are defined by a future `PORTAL` specification. Whether a temporary external backend is acceptable is an open question.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-SYS-001, FR-SYS-004, FR-SYS-008 | Integration test with greetd and the greeter compositor; manual check on a real seat |
| FR-SYS-002, FR-SYS-003 | Integration test: log in, verify session processes and environment variables, log out and verify greeter returns |
| FR-SYS-005 | Smoke tests launching both apps from the shell; UI tests |
| FR-SYS-006 | Unit tests in `foxycat-config` plus integration test with invalid TOML |
| FR-SYS-007 | Review checklist and visual smoke test; token usage check once tooling exists |
| FR-SYS-009 | Integration test launching an X11 test client under XWayland |
| NFR-SYS-001 | Dependency audit (no Qt/GTK crates linked into FoxyCat GUI binaries) |
| NFR-SYS-002, NFR-SYS-003 | Benchmark on Reference Hardware B; measurement procedure defined in a verification doc |
| NFR-SYS-004, NFR-SYS-005 | GPU smoke tests on reference hardware; software-rendering smoke test in a GPU-less environment (for example a VM or DRM-less test setup) |
| NFR-SYS-006 | CI on Arch Linux and at least one other systemd+logind distribution once CI exists; audit for distro-specific paths |
| NFR-SYS-007 | License audit in CI once tooling exists |

## Open questions

- [ ] **Portal:** Should `foxycat-portal` be implemented before the first usable release, and is using `xdg-desktop-portal-gtk` as a temporary external fallback acceptable? This determines whether GTK-based packages would be recommended in the interim.
- [ ] **Reference Hardware B:** What are the exact specs (CPU, integrated GPU, RAM) of the 2 GB target machine, and is software rendering without any usable GPU a required target or best-effort?
- [ ] **Numeric lightweight targets:** Confirm the proposed 300 MiB idle memory (PSS) and 3-second login-to-usable-desktop targets, or provide different numbers.
- [ ] **Theme system:** Deferred by decision; no acceptance blocker for this spec. Theme tokens remain in scope.

## References

- ADR-0001: Implement FoxyCat in Rust on Linux system components
- ADR-0002: Target Wayland only, with XWayland for X11 apps
- ADR-0003: Build the compositor and WM on Smithay
- ADR-0004: Use iced as the GUI toolkit
- ADR-0005: Use greetd as the display manager backend
- ADR-0006: License FoxyCat under MIT
- ADR-0007: Use TOML for configuration
- ADR-0008: Repository layout and naming
- ADR-0009: Specification-driven development
- `docs/architecture.md`
- `docs/development-process.md`
