# ADR-0002: Target Wayland only, with XWayland for X11 apps

- Status: Accepted
- Date: 2026-12-27

## Context

FoxyCat needs to choose a display server model before designing its compositor, window manager, display manager greeter, and shell. Supporting both X11 and Wayland natively would multiply the scope of every component.

## Decision

- FoxyCat targets Wayland only.
- X11 applications are supported through XWayland inside a FoxyCat session.
- There is no X11 session, no X11 window manager, and no X11 display manager greeter.
- The `foxycat-dm` greeter runs under a Wayland compositor (`foxycat-wm` greeter mode, see ADR-0005).

## Consequences

- Window management, decorations, input, output configuration, locking, and shell protocols are designed around Wayland protocols such as xdg-shell, wlr-layer-shell, and ext-session-lock-v1.
- Compatibility with legacy X11-only applications, tools, and drivers is limited to what XWayland provides.
- The compositor must manage XWayland's lifecycle and window integration.
- Testing requires a Wayland-capable DRM/GPU stack or a software-rendering fallback.
