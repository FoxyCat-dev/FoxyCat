# FoxyCat

FoxyCat is a lightweight, design-conscious Wayland desktop environment for Linux, implemented primarily in Rust.

> **Status:** implementation in progress. Specifications are accepted first; components are built in separate repositories as work starts.

## Goals

- A complete, pleasant Wayland desktop session: display manager greeter, window manager/compositor, shell, and first-party apps.
- Light on resources: comfortable on a modern machine and aimed at staying usable on a 2 GB RAM machine.
- Intentional design: consistent visuals and interactions without relying on Qt or GTK.
- Reuse Linux system components; write FoxyCat-specific parts in Rust.
- Specification-driven development: every non-trivial change is preceded by an accepted specification.

## Documentation

| Document | Purpose |
| --- | --- |
| [docs/architecture.md](docs/architecture.md) | System overview, components, and planned repositories |
| [docs/development-process.md](docs/development-process.md) | Spec-driven workflow, review, and traceability rules |
| [packaging/README.md](packaging/README.md) | Package/file ownership, runtime dependencies, install layout, and session startup flow |
| [docs/verification.md](docs/verification.md) | Verification procedure, reference-hardware measurements, and remaining manual QA |
| [docs/adr/](docs/adr/) | Architecture Decision Records |
| [specs/](specs/) | Product and component specifications |

## Repositories (GitHub org `foxycat-dev`)

Core:

- `foxycat` — this meta repository: specs, ADRs, packaging and integration
- `foxycat-common` — shared config, theme tokens/icons, IPC, and iced/tiny-skia UI integration (implemented)
- `foxycat-wm` — Wayland compositor and window manager on Smithay, including nested/headless modes, XWayland, screencopy, cursor-shape, and IME text-input/input-method protocol support (implemented)
- `foxycat-portal` — FoxyCat's own xdg-desktop-portal backend with FileChooser, Access, Screenshot, Settings, OpenURI, Notification, packaging, and D-Bus activation (v1 implemented; manual seat/hardware checks remain)
- `foxycat-shell` — desktop shell with `shell.toml`, localized layer-shell background/desktop icons/auto-hiding dock/panel status, WM IPC client with reconnect, XDG launcher search/launch, NetworkManager/BlueZ/`wpctl` quick-settings panels, `org.freedesktop.Notifications` toast daemon, session/power menu with logind actions, `ext-session-lock-v1` lock screen/PAM authentication, simple settings window with live config apply, volume/brightness media controls, and single-instance `org.foxycat.Shell1` control/CLI (v1 implemented; manual PAM/physical-seat checks remain)
- `foxycat-dm` — display manager greeter for greetd with session/account discovery, greetd IPC, localized iced login UI, logind power actions and packaging (v1 implemented; manual PAM/seat and hardware checks remain)

Apps:

- `foxycat-terminal` — terminal emulator built on `alacritty_terminal` with tabs, split panes, IME/UTF-8 input with preedit overlay, selection/clipboard, mouse reporting, configurable keybindings, and en/ja UI (v1 implemented; manual hardware/real-IME checks remain)
- `foxycat-files` — file manager with a virtualized grid/list canvas, navigation/selection/context menus, rename/new-folder validation, copy/move/trash engine with progress/cancel/conflict handling, Freedesktop Trash restore/empty, async filename search, MIME/icon lookup, `files.toml`, en/ja localization, in-app drag-and-drop, and live external Wayland drag-and-drop (`text/uri-list` copy-only source/destination via `foxycat-ui::dnd`) (v1 implemented; manual physical-seat checks remain)

## License

MIT — see [LICENSE](LICENSE).
