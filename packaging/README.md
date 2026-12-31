# FoxyCat Packaging Guide

This document defines the packaging contract for FoxyCat components
(`SPEC-SYS-001`, `SPEC-DM-001`, `SPEC-SHELL-001`, `SPEC-PORTAL-001`,
`SPEC-FILES-001`, `SPEC-TERM-001`, `SPEC-WM-001`). Each component repository
owns its `Makefile` and source `packaging/` files; distribution packages should
install from those targets with `DESTDIR=<staging>` and `PREFIX=/usr` rather
than copying source files by hand.

## Package and file ownership

| Repository | Installed artifacts (default paths) |
| --- | --- |
| `foxycat-wm` | `/usr/bin/foxycat-wm` |
| `foxycat-shell` | `/usr/bin/foxycat-shell`, `/etc/pam.d/foxycat-lock`, `/usr/share/glib-2.0/schemas/90_foxycat.gschema.override` |
| `foxycat-dm` | `/usr/bin/foxycat-dm`, `/usr/share/wayland-sessions/foxycat.desktop`, `/usr/share/polkit-1/rules.d/50-foxycat-dm.rules`, `/usr/share/doc/foxycat-dm/greetd-config.toml` |
| `foxycat-portal` | `/usr/libexec/foxycat-portal`, `/usr/share/xdg-desktop-portal/portals/foxycat.portal`, `/usr/share/xdg-desktop-portal/foxycat-portals.conf`, `/usr/lib/systemd/user/foxycat-portal.service`, `/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.foxycat.service` |
| `foxycat-terminal` | `/usr/bin/foxycat-terminal` |
| `foxycat-files` | `/usr/bin/foxycat-files` |
| `foxycat-common` | Shared Rust crates consumed via pinned git revisions (`FR-COMMON-023`); not installed at runtime |

`foxycat-shell` also owns the GSettings schema override
`/usr/share/glib-2.0/schemas/90_foxycat.gschema.override`
(`FR-SHELL-021`), which sets the default GTK/Chrome CSD button layout to
`icon:minimize,maximize,close` without overriding per-user values. After
installing/uninstalling it, distribution packaging or the install hook must
recompile schemas with `glib-compile-schemas /usr/share/glib-2.0/schemas`
(for example the Arch `glib-compile-schemas.hook`); manual tarball installs
must run the command explicitly.

`foxycat-dm` owns the Wayland session entry as allowed by
`SPEC-SYS-001`. Other display managers can launch the same entry
(`Exec=foxycat-wm`).

All Makefiles honour `DESTDIR`, `PREFIX`, and `BINDIR`; the portal Makefile
also supports `LIBEXECDIR`, `DATADIR`, `LIBDIR`, `SYSTEMD_USER_UNIT_DIR`, and
`DBUS_SERVICE_DIR`. `make uninstall` removes the same files from `DESTDIR`.

## Runtime dependencies

- Required by the base desktop: Wayland/EGL/DRM/libinput/libseat/pixman
  libraries used by `foxycat-wm`, `xkbcommon`, `systemd`/`logind`, D-Bus,
  `greetd`, and PAM (`libpam` plus `libunix_chkpwd`/`pam_unix` via the
  distribution PAM stack).
- Required for portals and desktop features: `xdg-desktop-portal` (the
  frontend), a running user systemd instance for `foxycat-portal.service`,
  and the distribution D-Bus session bus.
- Optional desktop service integration: NetworkManager (system D-Bus Wi-Fi),
  BlueZ (system D-Bus Bluetooth), PipeWire with WirePlumber providing `wpctl`
  (audio volume), and systemd-logind `Session.SetBrightness` (screen
  brightness). `foxycat-shell` shows localized unavailable states and stays
  usable when a service is absent; `nmcli`, `bluetoothctl`, and
  `brightnessctl` are not required.
- Optional: `Xwayland` (enables X11 applications; `foxycat-wm` continues
  without it when unavailable), `xdg-open` (or another XDG handler for
  `foxycat-files`/`foxycat-portal`) and `foxycat-files` (directories opened
  from desktop icons).
- FoxyCat itself is MIT-licensed and links no Qt/GTK.

## Build and staged install

Build each component in dependency order (all components pin
`foxycat-common`; apps do not need to be installed to build the desktop):

```sh
cd foxycat-wm && make install DESTDIR="$PKG" PREFIX=/usr
cd foxycat-dm && make install DESTDIR="$PKG" PREFIX=/usr
cd foxycat-shell && make install DESTDIR="$PKG" PREFIX=/usr
cd foxycat-portal && make install DESTDIR="$PKG" PREFIX=/usr
cd foxycat-terminal && make install DESTDIR="$PKG" PREFIX=/usr
cd foxycat-files && make install DESTDIR="$PKG" PREFIX=/usr
```

`make install-files` in `foxycat-dm`, `foxycat-shell`, and `foxycat-portal`
installs only data/config files and is used by their packaging tests.

## Session startup flow

1. `greetd` runs `foxycat-wm --greeter` as the `greeter` user. Merge the
   example from `foxycat-dm/packaging/greetd-config.toml` into
   `/etc/greetd/config.toml` (`[default_session] command = "foxycat-wm --greeter"`,
   `user = "greeter"`).
2. `foxycat-wm --greeter` starts the IPC server and spawns
   `foxycat-dm greeter`, inheriting `GREETD_SOCK`. The greeter discovers
   `foxycat.desktop` from `/usr/share/wayland-sessions/` and asks `greetd` to
   start the selected session.
3. In normal mode `foxycat-wm` starts XWayland when available, sets
   `WAYLAND_DISPLAY`, clears inherited `DISPLAY` until XWayland is ready,
   launches `foxycat-shell`, and exports
   `XDG_SESSION_TYPE=wayland` and `XDG_CURRENT_DESKTOP=FoxyCat` to all normal
   session children (`FR-SYS-003`).
4. `foxycat-shell` draws the background, desktop icon grid, panel, and
   auto-hiding dock on layer-shell surfaces, owns `org.foxycat.Shell1`
   (`ToggleLauncher`, `Lock`, `VolumeUp/Down/Mute`, `BrightnessUp/Down`) and
   `org.freedesktop.Notifications`, and handles the launcher, Wi-Fi/Bluetooth/
   volume quick-settings panels, session/power menu, lock screen
   (`/etc/pam.d/foxycat-lock`), and settings window (`wm.toml`/`shell.toml`).
5. Portal requests route through `xdg-desktop-portal` using
   `foxycat-portals.conf` (`[preferred] default=foxycat`) and the
   `foxycat.portal` descriptor to `org.freedesktop.impl.portal.desktop.foxycat`.
   The D-Bus service file and the `foxycat-portal.service` user unit
   (`Type=dbus`, matching `BusName`) make the backend D-Bus-activatable for
   sessions with `XDG_CURRENT_DESKTOP=FoxyCat`.
6. Logout from the shell session menu ends the user session; `foxycat-wm`
   terminates tracked children and `greetd` returns to the greeter.

## Configuration and state locations

- System config: `/etc/foxycat/{wm,shell,dm,terminal,files,portal}.toml`
  (system-only for `dm.toml`).
- User config: `$XDG_CONFIG_HOME/foxycat/{wm,shell,terminal,files,portal}.toml`.
- User state: `$XDG_STATE_HOME/foxycat-dm/state.toml`,
  `$XDG_STATE_HOME/foxycat-portal/state.toml`.
- Session runtime: `$XDG_RUNTIME_DIR/foxycat/wm.sock` and
  `$XDG_RUNTIME_DIR/wayland-*`.

## Verification

- Per component: `make test` (fmt, clippy, and tests, including packaging
  contract tests where present).
- Portal: `tests/packaging.rs` validates the descriptor/config/systemd/D-Bus
  activation files and, when `xdg-desktop-portal` is available, routes through
  a private D-Bus session.
- Nested greeter login smoke testing (`integration/nested-greeter.py`) uses
  a private mock greetd socket and the real greeter under nested
  `foxycat-wm --greeter --winit` on a host X11 display (XTEST input) to verify
  the manual-user/secret-prompt flow, `create_session`/`post_auth_message_response`/
  `start_session` requests, the FoxyCat session environment (`XDG_SESSION_TYPE=wayland`,
  `XDG_CURRENT_DESKTOP=FoxyCat`, session desktop names), and successful greeter
  compositor exit (`FR-SYS-001`, `FR-SYS-004`, `FR-DM-001`, `FR-DM-009..014`,
  `FR-WM-007`). Requires `python-xlib` and an X11 display with XTEST.
- Nested session smoke testing (`integration/nested-session.sh`) uses a
  private `XDG_RUNTIME_DIR`, private D-Bus session, isolated config/state/data
  directories, and the nested winit compositor to verify session environment
  export, shell D-Bus ownership, D-Bus-activated portal backend routing, public
  `xdg-desktop-portal` frontend routing through `foxycat-portals.conf` when the
  frontend is installed, app toplevel registration, an XWayland client toplevel
  when `python-xlib` is available, and clean shutdown. Shell component tests
  additionally cover NetworkManager/BlueZ/logind private mock system-bus
  integration, fake-`wpctl` audio commands, and nested visual/interaction
  checks for the dock, desktop icons, panel status buttons, and quick panels. Real-seat checks for PAM,
  DRM/udev, physical input, physical-seat IME popups, clipboard, and external
  Wayland clients
  remain manual release QA on hardware.
