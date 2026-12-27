---
spec: SPEC-TERM-001
title: Terminal Emulator
status: draft
area: TERM
adrs: [ADR-0001, ADR-0004, ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-TERM-001: Terminal Emulator

## Summary

This specification defines `foxycat-terminal`, FoxyCat's first-party terminal emulator. It reuses `alacritty_terminal` (Apache-2.0) for PTY management, ANSI/VT parsing, and terminal grid/scrollback state, and implements the FoxyCat UI, input encoding, clipboard, configuration, and Wayland integration with `foxycat-common` (`foxycat-ui`, `foxycat-theme`, `foxycat-config`).

## Motivation and goals

- Provide a fast, lightweight, daily-usable terminal that matches FoxyCat's visual language (dark base, fluorescent orange/blue accents, theme tokens and bundled icons).
- Reuse a proven terminal core (`alacritty_terminal`) instead of reimplementing VT emulation, while keeping FoxyCat-specific UI/input/integration code in FoxyCat's Rust stack.
- Work well on Reference Hardware B with the tiny-skia software-rendering path.
- Integrate cleanly with the launcher (`Terminal=true` → `foxycat-terminal -e ...`), WM server-side decorations, and Wayland clipboard.

## Non-goals

- Tabs/window splitting within one window unless selected in Open questions; multiple terminal windows are separate `foxycat-terminal` processes.
- Terminal multiplexer features (sessions, detach/reattach), remote shells, SSH clients, or serial consoles.
- Sixel/Kitty graphics protocol, hyperlinks UI beyond OSC handling, and shell integration scripts in v1.
- OSC 52 clipboard writes in v1 (security-sensitive; use explicit copy shortcuts).
- A GUI preferences window; configuration is TOML (`terminal.toml`).
- Writing our own VT/ANSI parser.
- Window transparency/blur effects in v1.

## Scenarios

- **S1 — Launch:** The user opens `foxycat-terminal` from the launcher/panel/WM shortcut (Super+Return); the window opens as a normal FoxyCat-decorated toplevel with a login shell prompt.
- **S2 — Run command:** `foxycat-terminal -e htop` (or the launcher launching a `Terminal=true` desktop entry) runs the command directly in the terminal; closing the command closes the window.
- **S3 — ANSI/TUI app:** The user runs vim, a TUI with 256/true colors and mouse reporting; rendering, cursor, resizing, and mouse events work correctly.
- **S4 — Scrollback and copy:** The user scrolls up with the mouse wheel or Shift+PageUp, selects output text, copies with Ctrl+Shift+C, and pastes with Ctrl+Shift+V.
- **S5 — Japanese/IME input:** The user types Japanese text via IME and UTF-8 output (Japanese, emoji, combining marks) renders correctly with font fallback and correct cell widths.
- **S6 — Resize:** The user resizes the window; the terminal grid reflows and receives SIGWINCH with the new size.
- **S7 — Software rendering:** On a GPU-less environment, the terminal starts and renders with tiny-skia.
- **S8 — Missing command:** `foxycat-terminal -e no-such-command` shows a clear error and does not crash silently.

## Requirements

### Functional requirements

- **FR-TERM-001 (MUST; tabs/splits pending confirmation)** — `foxycat-terminal` MUST be an iced-based terminal emulator built with `foxycat-common` (`foxycat-ui`, `foxycat-theme`, `foxycat-config`), using `alacritty_terminal` for PTY, VT/ANSI parsing, grid, and scrollback state. A terminal window is a normal xdg-shell toplevel with `app_id = "foxycat-terminal"`, requesting server-side decorations through `foxycat-ui`/xdg-decoration (`SPEC-WM-001` FR-WM-011); v1 provides one terminal pane per window (tabs/splits pending Open questions).
- **FR-TERM-002 (MUST)** — Process launch: by default the terminal MUST spawn the user's login shell from NSS (`passwd`), falling back to `$SHELL`, then `/bin/sh`, with login-shell argv (`argv[0]` = `-<basename>`). With `-e <command> [args...]`, everything after `-e` MUST be executed directly via exec (argv, no implicit `/bin/sh -c` or shell interpolation) instead of the shell. The child environment MUST inherit the terminal's environment and add `TERM=xterm-256color` and `COLORTERM=truecolor`; the child's working directory inherits the terminal's working directory unless changed by the shell.
- **FR-TERM-003 (MUST)** — PTY and lifecycle: the terminal MUST allocate a PTY for the child, set its initial window size from the grid dimensions (initial grid 80 columns × 24 rows, window sized from cell metrics), propagate every window resize to the PTY via `TIOCSWINSZ` (delivering SIGWINCH), and reflow/resize the grid and scrollback accordingly. Closing the window MUST send SIGHUP to the child process group and terminate it; normal child exit MUST close the window. Child processes MUST be reaped (no zombies).
- **FR-TERM-004 (MUST)** — Emulation coverage MUST come from `alacritty_terminal` and include: UTF-8 decoding, wide (CJK) and combining characters with correct cell widths, 16/256/24-bit color SGR, bold/italic/underline/strikethrough/reverse/hidden attributes, cursor movement and save/restore, scroll regions, alternate screen buffer, DEC private modes used by common TUI/CLI tools, OSC 0/2 terminal titles and OSC 4/10/11 palette color queries/changes, device status/attribute responses, and DECRQM/replies as supported by `alacritty_terminal`.
- **FR-TERM-005 (MUST)** — Rendering: the cell grid MUST be rendered with monospace shaping/cell alignment, including fallback fonts for missing glyphs (at least Japanese/CJK and emoji fallback where available), correct alignment of wide and combining characters, cursor rendering (configured shape; blinking when enabled), selection highlighting, underline/strikethrough/attributes, and configured/default colors. GPU (wgpu) and tiny-skia rendering MUST produce an equivalent usable result; no blank/invisible text in either path.
- **FR-TERM-006 (MUST)** — Default appearance: terminal colors MUST derive from the built-in `foxycat-theme` default theme (dark base, fluorescent orange/blue accents) for foreground, background, cursor, selection, and the 16-entry ANSI palette, with readable contrast for normal text (foreground/background at least 4.5:1). The default font family comes from the theme's `font_family_mono` token with a generic `monospace` fallback; default font size is 12.0 logical px.
- **FR-TERM-007 (MUST)** — Keyboard and text input MUST be encoded to the PTY correctly for: UTF-8 text including committed IME/composed input; Enter, Backspace, Tab, Escape, arrows (normal and application cursor mode DECCKM), Home/End/Insert/Delete/PageUp/PageDown with modifiers, F1–F12, Ctrl/Alt/Shift combinations, keypad application mode, Alt-as-escape (`[input] alt_sends_escape`), bracketed paste when mode 2004 is enabled, focus in/out reporting when enabled, and mouse reporting modes recognized by `alacritty_terminal` (including SGR 1006 and wheel events). Unknown keys MUST be ignored without crashing.
- **FR-TERM-008 (MUST)** — Selection and clipboard: left-drag selects characters, double-click selects a word, triple-click selects a line (Shift overrides application mouse reporting for local selection). Ctrl+Shift+C copies the selection to the Wayland clipboard; Ctrl+Shift+V pastes clipboard text (wrapped in bracketed-paste markers when mode 2004 is active). Shift+PageUp/PageDown and mouse wheel scroll scrollback when not captured by an application; keyboard input returns the view to the bottom. Clipboard failures MUST be logged without crashing.
- **FR-TERM-009 (MUST)** — Scrollback MUST be configurable (default 10,000 lines; 0 disables scrollback), keep lines per the `alacritty_terminal` grid, not apply to the alternate screen, and show a subtle scrollbar/position indicator while scrolled away from the bottom using theme tokens.
- **FR-TERM-010 (MUST)** — Window title and identity: the default window title MUST be `foxycat-terminal` (or the active command/shell basename where sensible) and MUST update from OSC 0/2 title changes with control characters stripped and length bounded (bounded to 256 Unicode scalar values); clearing the title resets to the default. The window uses the bundled `terminal` icon token where applicable.
- **FR-TERM-011 (MUST)** — Configuration `terminal.toml` MUST load through `foxycat-config` per `SPEC-CFG-001` with at least: `[font] family` (string, default theme mono family), `size` (number, 6.0–48.0 logical px), `[scrollback] lines` (integer 0–100000), `[cursor] style` (`"block"` | `"beam"` | `"underline"`, default `"block"`) and `blink` (bool, default false), `[input] alt_sends_escape` (bool, default true), and `[colors] foreground`, `background`, `cursor` (optional `#RRGGBB` hex strings; defaults from theme). Missing keys use defaults; unknown keys are warnings; invalid values follow `SPEC-CFG-001` fallback and diagnostics.
- **FR-TERM-012 (MUST)** — Launch errors: if the login shell fails to start or an `-e` command cannot be found/executed, the terminal MUST show a clear, localized error message in the window (and log a diagnostic) and remain open until closed instead of silently exiting or panicking.
- **FR-TERM-013 (MUST)** — Safety and secrets: `-e` MUST NOT pass the command through a shell; OSC/terminal data used as window titles MUST be sanitized (no control characters) and bounded; the terminal MUST NOT execute clipboard content automatically on paste beyond sending it to the PTY (bracketed paste only when enabled); clipboard reads/writes use Wayland data-device protocols and failures are logged without exposing clipboard contents.

### Non-functional requirements

- **NFR-TERM-001 (MUST)** — `foxycat-terminal` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies (`alacritty_terminal` is Apache-2.0, allowed by ADR-0006); shared crates from `foxycat-common` are consumed via pinned git revisions/tags (FR-COMMON-023).
- **NFR-TERM-002 (MUST)** — The terminal MUST run with the tiny-skia software-rendering path via `foxycat-ui` on systems without GPU acceleration; lack of GPU support MUST NOT prevent startup, rendering, or input.
- **NFR-TERM-003 (SHOULD)** — On Reference Hardware B, the terminal SHOULD reach an interactive prompt within 1 second of launch, stay responsive while outputting large volumes of text (e.g., `yes`/`seq` tests), and keep idle PSS at or below 80 MiB with the default scrollback.

## Design details

### Architecture

```text
foxycat-terminal (process per window; app_id = "foxycat-terminal")
  ├── CLI: -e <command> [args...] | --help | --version
  ├── PTY + VT state: alacritty_terminal (Term, EventLoop, PTY)
  ├── Renderer/UI: iced + foxycat-ui (wgpu or tiny-skia) + foxycat-theme tokens
  ├── Input encoder: iced key/text events + mouse/focus events → PTY bytes
  ├── Clipboard: Wayland data device via foxycat-ui/iced integration
  └── Config: terminal.toml via foxycat-config
```

- `alacritty_terminal` handles PTY creation, term parsing, grid/scrollback, selection model, and event callbacks; FoxyCat writes the event loop glue, cell renderer, input encoder, clipboard/selection UI, and config/theme integration.
- Normal toplevel decoration: the window must negotiate xdg-decoration server-side (via the FoxyCat UI toplevel integration validated in the `SPEC-COMMON-001` spike); if the integration cannot negotiate it yet, the spike outcome must be resolved before implementation.

### Default colors and ANSI palette

- Base dark background/surface/text/cursor colors come from `foxycat-theme` default tokens; the 16 ANSI colors are derived from the default theme's fluorescent orange (`primary`), fluorescent blue (`secondary`), and neutral surfaces/text with contrast checks.
- `[colors]` overrides apply to default foreground/background/cursor only in v1; ANSI palette overrides may be added by a later spec update.

### Input and mouse summary

| Input | Behavior |
| --- | --- |
| Text / IME commit | UTF-8 encoded to PTY |
| Alt+key | ESC-prefixed when `alt_sends_escape = true` |
| Arrows/Home/End/Page keys | Normal or application mode (DECCKM) |
| Mouse when app mode off | Selection on drag; wheel = scrollback |
| Mouse when app mode on | Report per negotiated mode; Shift+drag = local selection |
| Ctrl+Shift+C / Ctrl+Shift+V | Clipboard copy/paste |
| Shift+PageUp/Down | Scrollback navigation |
| Window resize | `TIOCSWINSZ` + grid reflow/resize |
| Window close | SIGHUP to child process group |

### Configuration example

```toml
# /etc/foxycat/terminal.toml or ~/.config/foxycat/terminal.toml
[font]
family = "monospace"   # default: theme font_family_mono
size = 12.0            # 6.0 .. 48.0 logical px

[scrollback]
lines = 10000          # 0 .. 100000; 0 = disabled

[cursor]
style = "block"        # "block" | "beam" | "underline"
blink = false

[input]
alt_sends_escape = true

[colors]               # optional overrides; default from foxycat-theme
# foreground = "#e6e6e6"
# background = "#121212"
# cursor = "#ff8a00"
```

### Localization and theming

- User-visible messages (launch errors, etc.) use en/ja catalogs with the same locale resolution as `SPEC-DM-001` FR-DM-018.
- All visual elements use `foxycat-theme` tokens and bundled icon assets; ANSI colors stay terminal-semantic and are not themed by UI tokens beyond defaults.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-TERM-001 | Smoke/build test: toplevel app_id, server-side decoration negotiation, single pane; UI renders under test compositor |
| FR-TERM-002 | PTY integration tests: login-shell argv/env/cwd defaults, `$SHELL`/passwd/fallback order, `-e` argv direct exec (shell metacharacters not interpreted), exit closes window |
| FR-TERM-003 | PTY tests: initial 80×24 grid and window cell sizing, resize → TIOCSWINSZ/SIGWINCH test helper, reflow check, close sends SIGHUP, child reaping |
| FR-TERM-004 | Fixture-driven emulation tests through `alacritty_terminal`: UTF-8/wide/combining, color SGR, attributes, cursor ops, alt screen, modes, OSC title/replies |
| FR-TERM-005 | Render tests/snapshots in wgpu and tiny-skia: cell alignment, wide/CJK/combining/emoji fallback, cursor, selection, attributes, no blank-text regression |
| FR-TERM-006 | Contrast unit test on default theme-derived terminal colors; font family/size defaults |
| FR-TERM-007 | Input encoder unit tests for all key/modifier/mode combinations; PTY integration tests for IME text commit, bracketed paste, focus and mouse reporting modes |
| FR-TERM-008 | Headless Wayland clipboard tests for selection/copy/paste, Shift override under app mouse mode, wheel/Shift+Page scrollback, bracketed paste wrapping, clipboard failure path |
| FR-TERM-009 | Scrollback tests: line limit, default/zero config, alt-screen exclusion, scroll indicator visibility and return-to-bottom on input |
| FR-TERM-010 | OSC title tests incl. control-char/bounds sanitization and reset; default title/app_id/icon check |
| FR-TERM-011 | Config fixture tests: defaults, valid overrides, hex validation, range errors, unknown keys warning/fallback |
| FR-TERM-012 | Spawn-failure integration tests for missing `-e` command and shell failure; error message shown and window stays open |
| FR-TERM-013 | Review/tests: `-e` no-shell-injection tests, title sanitization, clipboard non-auto-exec behavior, log scan for clipboard contents |
| NFR-TERM-001 | Dependency/license audit; pinned `foxycat-common` git deps |
| NFR-TERM-002 | tiny-skia-only build + GPU-less smoke test for prompt, output, input, copy/paste basics |
| NFR-TERM-003 | Startup latency, high-volume output responsiveness, and idle PSS benchmarks on Reference Hardware B |

## Open questions

- [ ] **Tabs/splits (FR-TERM-001):** Proposed default: single terminal pane per window in v1; multiple windows are separate processes (tabs/splits can be added by a later spec). Alternatives: tabs in v1; tabs + splits in v1.

## References

- ADR-0001: Implement FoxyCat in Rust on Linux system components
- ADR-0004: Use iced as the GUI toolkit
- ADR-0007: Use TOML for configuration
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- `SPEC-SHELL-001`: Desktop Shell (FR-SHELL-009 `Terminal=true` via `foxycat-terminal -e`)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (theme tokens, bundled icons, foxycat-ui, renderer features)
- `SPEC-WM-001`: Wayland Compositor and Window Manager (server-side decorations FR-WM-011, toplevels)
- `alacritty_terminal` (Apache-2.0)
