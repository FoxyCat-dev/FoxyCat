---
spec: SPEC-TERM-001
title: Terminal Emulator
status: accepted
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

- Dragging tabs between windows, detaching tabs into new windows, or drag-reordering tabs in v1 (tabs and split panes inside one window are in scope: FR-TERM-014–FR-TERM-016).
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
- **S9 — Tabs and splits:** The user opens a new tab (Ctrl+Shift+T), splits the focused pane right and down (Ctrl+Shift+D / Ctrl+Shift+E), moves focus between panes, toggles pane zoom, resizes the window, and closes panes/tabs. Closing the last tab closes the window; all remaining children receive SIGHUP.

## Requirements

### Functional requirements

- **FR-TERM-001 (MUST)** — `foxycat-terminal` MUST be an iced-based terminal emulator built with `foxycat-common` (`foxycat-ui`, `foxycat-theme`, `foxycat-config`), using `alacritty_terminal` for PTY, VT/ANSI parsing, grid, and scrollback state. A terminal window is a normal xdg-shell toplevel with `app_id = "foxycat-terminal"`, requesting server-side decorations through `foxycat-ui`/xdg-decoration (`SPEC-WM-001` FR-WM-011). A window contains one or more tabs, each with one or more split panes (FR-TERM-014–FR-TERM-016).
- **FR-TERM-002 (MUST)** — Process launch: by default the terminal MUST spawn the user's login shell from NSS (`passwd`), falling back to `$SHELL`, then `/bin/sh`, with login-shell argv (`argv[0]` = `-<basename>`). With `-e <command> [args...]`, everything after `-e` MUST be executed directly via exec (argv, no implicit `/bin/sh -c` or shell interpolation) instead of the shell. The child environment MUST inherit the terminal's environment and add `TERM=xterm-256color` and `COLORTERM=truecolor`; the child's working directory inherits the terminal's working directory unless changed by the shell.
- **FR-TERM-003 (MUST)** — PTY and lifecycle: each pane MUST own a PTY for its child. The initial pane's PTY gets its window size from the initial grid (window starts with one tab/one pane; initial grid 80 columns × 24 rows, window sized from cell metrics plus the tab bar when present), every window or split-layout resize MUST propagate the new size to each pane's PTY via `TIOCSWINSZ` (delivering SIGWINCH) and reflow/resize the grid and scrollback accordingly. Closing a pane/tab/window MUST send SIGHUP to the child process groups being closed; a child's exit closes its pane/tab/window per FR-TERM-015. Child processes MUST be reaped (no zombies).
- **FR-TERM-004 (MUST)** — Emulation coverage MUST come from `alacritty_terminal` and include: UTF-8 decoding, wide (CJK) and combining characters with correct cell widths, 16/256/24-bit color SGR, bold/italic/underline/strikethrough/reverse/hidden attributes, cursor movement and save/restore, scroll regions, alternate screen buffer, DEC private modes used by common TUI/CLI tools, OSC 0/2 terminal titles and OSC 4/10/11 palette color queries/changes, device status/attribute responses, and DECRQM/replies as supported by `alacritty_terminal`.
- **FR-TERM-005 (MUST)** — Rendering: the cell grid MUST be rendered with monospace shaping/cell alignment, including fallback fonts for missing glyphs (at least Japanese/CJK and emoji fallback where available), correct alignment of wide and combining characters, cursor rendering (configured shape; blinking when enabled), selection highlighting, underline/strikethrough/attributes, and configured/default colors. GPU (wgpu) and tiny-skia rendering MUST produce an equivalent usable result; no blank/invisible text in either path.
- **FR-TERM-006 (MUST)** — Default appearance: terminal colors MUST derive from the built-in `foxycat-theme` default theme (dark base, fluorescent orange/blue accents) for foreground, background, cursor, selection, and the 16-entry ANSI palette, with readable contrast for normal text (foreground/background at least 4.5:1). The default font family comes from the theme's `font_family_mono` token with a generic `monospace` fallback; default font size is 12.0 logical px.
- **FR-TERM-007 (MUST)** — Keyboard and text input MUST be encoded to the PTY correctly for: UTF-8 text including committed IME/composed input; Enter, Backspace, Tab, Escape, arrows (normal and application cursor mode DECCKM), Home/End/Insert/Delete/PageUp/PageDown with modifiers, F1–F12, Ctrl/Alt/Shift combinations, keypad application mode, Alt-as-escape (`[input] alt_sends_escape`), bracketed paste when mode 2004 is enabled, focus in/out reporting when enabled, and mouse reporting modes recognized by `alacritty_terminal` (including SGR 1006 and wheel events). Unknown keys MUST be ignored without crashing.
- **FR-TERM-008 (MUST)** — Selection and clipboard: left-drag selects characters, double-click selects a word, triple-click selects a line (Shift overrides application mouse reporting for local selection). Copy and paste actions use the configured keybindings (`copy` = Ctrl+Shift+C, `paste` = Ctrl+Shift+V by default, FR-TERM-016): copy writes the active pane's selection to the Wayland clipboard; paste sends clipboard text to the active pane (wrapped in bracketed-paste markers when mode 2004 is active). Shift+PageUp/PageDown and mouse wheel scroll the active pane's scrollback when not captured by an application; keyboard input returns the view to the bottom. Clipboard failures MUST be logged without crashing.
- **FR-TERM-009 (MUST)** — Scrollback MUST be configurable (default 10,000 lines; 0 disables scrollback), keep lines per the `alacritty_terminal` grid, not apply to the alternate screen, and show a subtle scrollbar/position indicator while scrolled away from the bottom using theme tokens.
- **FR-TERM-010 (MUST)** — Window title and identity: the default window/tab title is the focused pane's shell or command basename (or `foxycat-terminal` when unavailable); OSC 0/2 title changes from a pane update that pane's title with control characters stripped and length bounded (at most 256 Unicode scalar values); clearing the title resets to the pane default. The WM window title shows the active tab's title. The window uses the bundled `terminal` icon token where applicable.
- **FR-TERM-011 (MUST)** — Configuration `terminal.toml` MUST load through `foxycat-config` per `SPEC-CFG-001` with at least: `[font] family` (string, default theme mono family), `size` (number, 6.0–48.0 logical px), `[scrollback] lines` (integer 0–100000), `[cursor] style` (`"block"` | `"beam"` | `"underline"`, default `"block"`) and `blink` (bool, default false), `[input] alt_sends_escape` (bool, default true), `[keybindings]` (FR-TERM-016 actions), and `[colors] foreground`, `background`, `cursor` (optional `#RRGGBB` hex strings; defaults from theme). Missing keys use defaults; unknown keys are warnings; invalid values follow `SPEC-CFG-001` fallback and diagnostics.
- **FR-TERM-012 (MUST)** — Launch errors: if the login shell fails to start or an `-e` command cannot be found/executed, the terminal MUST show a clear, localized error message in the window (and log a diagnostic) and remain open until closed instead of silently exiting or panicking.
- **FR-TERM-013 (MUST)** — Safety and secrets: `-e` MUST NOT pass the command through a shell; OSC/terminal data used as window titles MUST be sanitized (no control characters) and bounded; the terminal MUST NOT execute clipboard content automatically on paste beyond sending it to the PTY (bracketed paste only when enabled); clipboard reads/writes use Wayland data-device protocols and failures are logged without exposing clipboard contents.
- **FR-TERM-014 (MUST)** — Tabs: a terminal window MUST show a tab bar above the active tab's content area, rendered inside the client with `foxycat-theme` tokens and bundled icons: one button per tab showing the tab title (active pane title, elided with ellipsis/scrollable when many tabs), an active-tab highlight, a per-tab close button, and a new-tab (`+`) button. Each tab owns an independent split layout and PTYs. New tabs start with one pane running the default login shell (FR-TERM-002); `-e` applies only to the initial pane of the launched window. Clicking a tab activates it; background tabs keep running and receive output/state updates. Keyboard actions `new_tab`, `close_pane` (closes the tab when it is the only pane), `next_tab`, and `previous_tab` follow FR-TERM-016.
- **FR-TERM-015 (MUST)** — Split panes: each tab's content area is a binary split tree of panes (vertical splits place panes side by side; horizontal splits stack them). `split_right` places a new pane to the right of the focused pane and `split_down` below it; new panes run the default login shell. Clicking a pane or using `focus_pane_left/right/up/down` focuses the adjacent pane in that direction. The focused pane MUST be visibly indicated (using a theme accent/focus token) when a tab has multiple panes. Dragging a split divider MUST resize the adjacent panes' ratios, keeping every pane at least 2 columns × 1 row (never a zero-size grid). Window resizing MUST recompute layouts for every tab (including background tabs), propagate `TIOCSWINSZ`/SIGWINCH to all panes, and preserve split ratios. `toggle_pane_zoom` temporarily expands the focused pane to fill the tab content area and restores the split layout on the next toggle (resizing PTYs and sending SIGWINCH at each step). When a pane's child exits, that pane closes; closing a pane removes it and its sibling expands into the freed area; closing the last pane of a tab closes the tab; closing the last tab closes the window and sends SIGHUP to all remaining children (FR-TERM-003).
- **FR-TERM-016 (MUST)** — Tab/pane keybindings MUST be overridable via `[keybindings]` in `terminal.toml` with these default actions: `new_tab` = `Ctrl+Shift+T`, `close_pane` = `Ctrl+Shift+W`, `next_tab` = `Ctrl+Page_Down`, `previous_tab` = `Ctrl+Page_Up`, `split_right` = `Ctrl+Shift+D`, `split_down` = `Ctrl+Shift+E`, `focus_pane_left` = `Ctrl+Shift+Left`, `focus_pane_right` = `Ctrl+Shift+Right`, `focus_pane_up` = `Ctrl+Shift+Up`, `focus_pane_down` = `Ctrl+Shift+Down`, `toggle_pane_zoom` = `Ctrl+Shift+Z`, `copy` = `Ctrl+Shift+C`, `paste` = `Ctrl+Shift+V`. Chord grammar, empty-string disabling, unknown-action warnings, and invalid/duplicate-chord validation errors follow `SPEC-WM-001` FR-WM-020 and `SPEC-CFG-001` (fallback to defaults with diagnostics). Terminal shortcuts MUST take precedence over sending those chords to the PTY.
- **FR-TERM-017 (MUST)** — IME/text-input integration: while the terminal window is focused, it MUST request Wayland text input (`Purpose::Terminal`) with the active pane's cursor rectangle in window coordinates, updating the cursor rectangle when the active pane/tab, cursor position, or split layout changes. Preedit text MUST be visible to the user while composing (for example as an overlay at the cursor or rendered in the pane) and MUST NOT be sent to the PTY until committed; IME commit text MUST be encoded as UTF-8 to the active pane per FR-TERM-007, and window unfocus or `Closed` events MUST clear the preedit and stop requesting text input. IME events MUST NOT prompt or require a separate text input field.

### Non-functional requirements

- **NFR-TERM-001 (MUST)** — `foxycat-terminal` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies (`alacritty_terminal` is Apache-2.0, allowed by ADR-0006); shared crates from `foxycat-common` are consumed via pinned git revisions/tags (FR-COMMON-023).
- **NFR-TERM-002 (MUST)** — The terminal MUST run with the tiny-skia software-rendering path via `foxycat-ui` on systems without GPU acceleration; lack of GPU support MUST NOT prevent startup, rendering, or input.
- **NFR-TERM-003 (SHOULD)** — On Reference Hardware B, the terminal SHOULD reach an interactive prompt within 1 second of launch, stay responsive while outputting large volumes of text (e.g., `yes`/`seq` tests), and keep idle PSS at or below 80 MiB with the default scrollback.

## Design details

### Architecture

```text
foxycat-terminal (process per window; app_id = "foxycat-terminal")
  ├── CLI: -e <command> [args...] | --help | --version
  ├── Window model: tab bar + tabs; each tab = binary split tree of panes
  │     └── pane = one PTY + alacritty_terminal Terminal/EventLoop
  ├── Renderer/UI: iced + foxycat-ui (wgpu or tiny-skia) + foxycat-theme tokens
  ├── Input encoder: iced key/text events + mouse/focus events → focused pane PTY
  ├── Clipboard: Wayland data device via foxycat-ui/iced integration
  └── Config: terminal.toml via foxycat-config
```

- `alacritty_terminal` handles PTY creation, term parsing, grid/scrollback, selection model, and event callbacks; FoxyCat writes the event loop glue, tab/split layout and pane tree, cell renderer, input encoder, clipboard/selection UI, and config/theme integration.
- Normal toplevel decoration: the window must negotiate xdg-decoration server-side (via the FoxyCat UI toplevel integration validated in the `SPEC-COMMON-001` spike); if the integration cannot negotiate it yet, the spike outcome must be resolved before implementation.

### Tabs and split panes

- **Layout classes:** `Window` owns an ordered list of `Tab`s and an active tab index. Each `Tab` owns a binary `SplitTree` (`Leaf(Pane)` or `Split { direction: Horizontal | Vertical, ratio: f32, first, second }`) and the active pane. A `Pane` owns one `alacritty_terminal` `Term` + PTY child, grid size, title, scrollback, selection, and focus/zoom state.
- **Layout geometry:** The window content area is the window minus the tab bar; it is divided according to the active tab's split tree (`Vertical` = left/right; `Horizontal` = top/bottom). Hidden tabs are laid out against the same content area so window resizes update every pane's `TIOCSWINSZ` and send SIGWINCH. Minimum pane size 2×1 cells; ratios clamp to keep panes valid. When zoomed, the focused pane gets the whole content area; the stored tree/ratios are restored on unzoom.
- **Tab bar:** Height from theme spacing; active tab uses accent (`primary`/`secondary`) styling; labels show active pane title (elided, tab bar scrolls when overflow), close button per tab, `+` button. Hidden tabs with terminal bell/title changes keep state; no badge requirement in v1.
- **Pane title propagation:** Each pane's OSC title (sanitized per FR-TERM-010) becomes its tab's title; the WM window title follows the active tab's title. Focused pane gets the accent border/indicator when the tab has more than one pane.
- **Lifecycle:** Pane child exit → remove pane; if it was the last pane in the tab → close tab; if it was the last tab → close window. Closing a non-last tab/pane sends SIGHUP to that child's process group; closing the last tab/window sends SIGHUP to all remaining children. Reaping covers all panes.

### Tab/pane keybindings (defaults)

| Action | Default chord |
| --- | --- |
| `new_tab` | `Ctrl+Shift+T` |
| `close_pane` | `Ctrl+Shift+W` |
| `next_tab` | `Ctrl+Page_Down` |
| `previous_tab` | `Ctrl+Page_Up` |
| `split_right` | `Ctrl+Shift+D` |
| `split_down` | `Ctrl+Shift+E` |
| `focus_pane_left` / `right` / `up` / `down` | `Ctrl+Shift+Left` / `Right` / `Up` / `Down` |
| `toggle_pane_zoom` | `Ctrl+Shift+Z` |
| `copy` | `Ctrl+Shift+C` |
| `paste` | `Ctrl+Shift+V` |

All actions are overridable in `[keybindings]`; `""` disables an action; invalid chords or duplicate bindings are validation errors (CFG-001 fallback); unknown action names are warnings. Matching terminal shortcuts are consumed by the terminal UI and not sent to the PTY.

### Default colors and ANSI palette

- Base dark background/surface/text/cursor colors come from `foxycat-theme` default tokens; the 16 ANSI colors are derived from the default theme's fluorescent orange (`primary`), fluorescent blue (`secondary`), and neutral surfaces/text with contrast checks.
- `[colors]` overrides apply to default foreground/background/cursor only in v1; ANSI palette overrides may be added by a later spec update.

### Input and mouse summary

| Input | Behavior |
| --- | --- |
| Text / IME commit | UTF-8 encoded to PTY |
| IME preedit | Visible overlay at active cursor; not sent to PTY until commit |
| Alt+key | ESC-prefixed when `alt_sends_escape = true` |
| Arrows/Home/End/Page keys | Normal or application mode (DECCKM) |
| Mouse when app mode off | Selection on drag; wheel = scrollback |
| Mouse when app mode on | Report per negotiated mode; Shift+drag = local selection |
| Ctrl+Shift+C / Ctrl+Shift+V | Clipboard copy/paste (overridable) |
| Tab/pane shortcuts | FR-TERM-016 defaults; consumed by UI before PTY encoding |
| Shift+PageUp/Down | Scrollback navigation |
| Window resize | `TIOCSWINSZ` + grid reflow/resize for every pane |
| Window close | SIGHUP to all remaining child process groups |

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

[keybindings]          # optional; all entries default to the table in FR-TERM-016
new_tab = "Ctrl+Shift+T"
split_right = "Ctrl+Shift+D"
copy = "Ctrl+Shift+C"
```

### Localization and theming

- User-visible messages (launch errors, etc.) use en/ja catalogs with the same locale resolution as `SPEC-DM-001` FR-DM-018.
- All visual elements use `foxycat-theme` tokens and bundled icon assets; ANSI colors stay terminal-semantic and are not themed by UI tokens beyond defaults.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-TERM-001 | Smoke/build test: toplevel app_id, server-side decoration negotiation, tab/pane window model; UI renders under test compositor |
| FR-TERM-002 | PTY integration tests: login-shell argv/env/cwd defaults, `$SHELL`/passwd/fallback order, `-e` argv direct exec (shell metacharacters not interpreted), exit closes window |
| FR-TERM-003 | PTY tests: initial 80×24 grid and window cell sizing, resize → TIOCSWINSZ/SIGWINCH for all panes, reflow check, close sends SIGHUP to affected processes, child reaping |
| FR-TERM-004 | Fixture-driven emulation tests through `alacritty_terminal`: UTF-8/wide/combining, color SGR, attributes, cursor ops, alt screen, modes, OSC title/replies |
| FR-TERM-005 | Render tests/snapshots in wgpu and tiny-skia: cell alignment, wide/CJK/combining/emoji fallback, cursor, selection, attributes, no blank-text regression |
| FR-TERM-006 | Contrast unit test on default theme-derived terminal colors; font family/size defaults |
| FR-TERM-007 | Input encoder unit tests for all key/modifier/mode combinations; PTY integration tests for IME text commit, bracketed paste, focus and mouse reporting modes |
| FR-TERM-008 | Headless Wayland clipboard tests for selection/copy/paste via configured chords, Shift override under app mouse mode, wheel/Shift+Page scrollback, bracketed paste wrapping, clipboard failure path |
| FR-TERM-009 | Scrollback tests: line limit, default/zero config, alt-screen exclusion, scroll indicator visibility and return-to-bottom on input |
| FR-TERM-010 | OSC title tests incl. control-char/bounds sanitization and reset; active-tab/window title propagation; default title/app_id/icon check |
| FR-TERM-011 | Config fixture tests: defaults, valid overrides, hex validation, range errors, unknown keys warning/fallback |
| FR-TERM-012 | Spawn-failure integration tests for missing `-e` command and shell failure; error message shown and window stays open |
| FR-TERM-013 | Review/tests: `-e` no-shell-injection tests, title sanitization, clipboard non-auto-exec behavior, log scan for clipboard contents |
| FR-TERM-014 | Tab integration/UI tests: tab bar rendering, add/activate/close, background tab output, active highlight, title propagation and elision/scroll, `-e` only on initial pane, close-last-tab closes window |
| FR-TERM-015 | Split-pane integration tests: split right/down placement, focus via click and directional actions, active-pane indicator, divider drag ratio with minimum sizes, zoom/unzoom, resize across hidden tabs with TIOCSWINSZ/SIGWINCH, pane-exit/tab/window lifecycle and SIGHUP |
| FR-TERM-016 | Keybinding config tests: defaults, overrides, disabled actions, invalid/duplicate chord fallback, unknown action warning, shortcut precedence over PTY encoding |
| FR-TERM-017 | Unit tests for IME state/cursor rectangle/preedit/commit/clear transitions; nested compositor integration with an input-method client confirming text-input enable, cursor rectangle updates, preedit overlay, commit text to the PTY, and disable on unfocus/closing |
| NFR-TERM-001 | Dependency/license audit; pinned `foxycat-common` git deps |
| NFR-TERM-002 | tiny-skia-only build + GPU-less smoke test for prompt, output, input, copy/paste basics |
| NFR-TERM-003 | Startup latency, high-volume output responsiveness, and idle PSS benchmarks on Reference Hardware B |

## Open questions

None. Tabs and split panes are in scope for v1 (FR-TERM-014–FR-TERM-016); tab dragging/detaching remains a non-goal.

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
