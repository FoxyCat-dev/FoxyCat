# FoxyCat

FoxyCat is a lightweight, design-conscious Wayland desktop environment for Linux, implemented primarily in Rust.

> **Status:** specification phase. Nothing is implemented yet; implementation starts only after the relevant specification has been accepted.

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
| [docs/adr/](docs/adr/) | Architecture Decision Records |
| [specs/](specs/) | Product and component specifications |

## Planned repositories (GitHub org `foxycat-dev`)

Core:

- `foxycat` — this meta repository: specs, ADRs, packaging and integration
- `foxycat-wm` — Wayland compositor and window manager (Smithay)
- `foxycat-shell` — panel, launcher, notifications, OSD, lock UI, settings UI
- `foxycat-dm` — display manager greeter for greetd
- `foxycat-common` — shared config, IPC, theme tokens, and UI integration crates
- `foxycat-portal` — FoxyCat's own xdg-desktop-portal backend (delivered after the base session)

Apps:

- `foxycat-terminal`
- `foxycat-files`

## License

MIT — see [LICENSE](LICENSE).
