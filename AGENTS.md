# AGENTS.md — FoxyCat

Guidance for AI coding agents working in the FoxyCat repositories.

## File operations

- **Prefer dedicated tools over shell commands for reading, searching, writing, and editing files.** Use `read`, `glob`, `grep`, `write`, and `edit` tools whenever possible instead of `cat`, `ls`, `grep`, `sed`, heredocs, or scripts.
- Use the shell for builds, tests, formatting, git/CI operations, and other commands that do not have a dedicated tool.
- Keep edits minimal and consistent with the surrounding code style. Do not overwrite unrelated user changes.

## Project layout

- This repository (`FoxyCat`) is the **meta repository**: specifications (`specs/`), architecture decisions (`docs/adr/`), and project-wide documentation live on `main`.
- Component code lives in separate repositories under the same parent directory: `foxycat-common`, `foxycat-wm`, `foxycat-shell`, `foxycat-dm`, `foxycat-portal`, `foxycat-terminal`, `foxycat-files`.
- Specs and ADRs are written in English. Spec changes are merged before implementation begins.
- Shared crates from `foxycat-common` are consumed through pinned git revisions/tags (`SPEC-COMMON-001` FR-COMMON-023), not floating branches.

## Engineering rules

- FoxyCat is Wayland-only with XWayland support, written in Rust, licensed under MIT.
- Do not introduce Qt or GTK dependencies. Keep the dependency footprint deliberate for low-memory hardware; use permissive licenses only.
- Tests should reference requirement IDs in comments (`REQ: FR-WM-...`, `REQ: FR-COMMON-...`) where applicable.
- Default UI theme direction: dark base, fluorescent orange primary, fluorescent blue secondary, bundled minimal symbolic icon set.
- Icon-style controls (navigation arrows, add/close/minimize/maximize, view/sort toggles, power/session icons, and similar) MUST render from bundled or component image icon assets (PNG/SVG icon handles or theme icon tokens), never Unicode/ASCII characters or text glyphs standing in for icons. Text is for labels and punctuation only.
- Never run a udev/DRM backend against the user's live desktop seat in this environment; build it and use nested/headless tests unless explicitly instructed and safe.

## Workflow

- Before committing: run `cargo fmt --all`, `cargo clippy --all-targets -- -D warnings`, and `cargo test`.
- Rust toolchain binaries are usually in `~/.cargo/bin`; add it to `PATH` in shell commands when needed.
- Feature work should go through a descriptive branch and pull request with a concise summary and verification results.
- Report progress in Japanese (casual, concise); keep code, commits, PR bodies, specs, and docs in English.
