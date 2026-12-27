# ADR-0005: Use greetd as the display manager backend

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat includes a display manager. Writing a login daemon that handles PAM authentication, logind sessions, and VT management is security-sensitive and easy to get wrong. greetd is a minimal existing daemon that delegates authentication to PAM and session launch to logind, and supports custom graphical greeters over a simple IPC protocol.

## Decision

- Use [greetd](https://git.sr.ht/~kennylevinsen/greetd) (GPL-3.0-only, separate system daemon) for authentication, session launching, and VT handling.
- `foxycat-dm` provides the FoxyCat display-manager experience: the graphical greeter, session picker, greeter configuration, and FoxyCat session entry. The greeter communicates with greetd over greetd's JSON IPC protocol on a Unix socket, running as the unprivileged greeter user.
- The greeter UI is hosted by `foxycat-wm` in a minimal greeter mode that reuses the same compositor implementation but does not start the desktop shell or user apps.
- FoxyCat code does not link greetd code. greetd is a runtime/package dependency invoked as a separate process, so FoxyCat's MIT license is unaffected. Packaging documents the greetd dependency.
- Implementing a full FoxyCat-owned login daemon is deferred. If it is ever needed, supersede this ADR.

## Consequences

- Smaller security surface and less code; PAM, logind, and VT edge cases remain greetd's responsibility.
- The "display manager" delivered by FoxyCat is a greeter layered on greetd, not a standalone daemon. Target systems must have greetd installed.
- The greeter needs a Wayland compositor; greeter mode in `foxycat-wm` keeps rendering and design consistent and avoids depending on another compositor such as cage.
- Session discovery and the exact greetd IPC integration are specified in the `DM` specification.
