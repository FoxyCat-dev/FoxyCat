---
spec: SPEC-SHELL-001
title: Desktop Shell
status: accepted
area: SHELL
adrs: [ADR-0004, ADR-0005, ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-SHELL-001: Desktop Shell

## Summary

This specification defines `foxycat-shell`, the iced-based desktop shell for a normal FoxyCat session: background/wallpaper, panel, application launcher, notification daemon, lock screen UI with PAM authentication, session/power menu, and the single-instance control interface used by compositor keybindings. The shell consumes `foxycat-common` (`foxycat-config`, `foxycat-theme`, `foxycat-ipc`, `foxycat-ui`) and observes/controls the WM over `foxycat-ipc`.

## Motivation and goals

- Deliver the everyday desktop chrome with a consistent FoxyCat look built from theme tokens and bundled icons.
- Reflect the compositor state (workspaces, focused window, outputs) through the `SPEC-COMMON-001` IPC protocol.
- Provide quick app discovery/launch, notifications, a secure lock screen, and session/power actions.
- Stay lightweight on Reference Hardware B, including the tiny-skia software-rendering path.
- Keep the shell's UI/glue on shared crates so login and session UI share rendering, theme, and layer-shell integration.

## Non-goals

- A full settings application beyond the simple v1 settings editor (FR-SHELL-018–FR-SHELL-020). Advanced settings (output/display configuration, renderer choice, theme switching, portal/notification options) remain TOML-edited; a fuller settings app is deferred.
- The final theme system and theme switching.
- Notification history/notification center, notification action buttons, and Do Not Disturb mode in v1 (basic transient `org.freedesktop.Notifications` popups only).
- Idle/auto-lock timers, screen dimming, DPMS, and idle inhibition UI in v1. Locking is manual (panel/session menu or `--lock`); idle detection requires compositor support and is deferred.
- Volume/network/battery status widgets and system tray host in v1 (core panel only; these may be added by later specs).
- Hardware media-key handling and brightness OSD in v1.
- Wallpaper slideshow or online wallpaper services.
- Implementing lock/auth in the compositor: the compositor enforces `ext-session-lock-v1` (`SPEC-WM-001`); the shell provides the lock UI and PAM authentication.
- The greeter: the login screen is `foxycat-dm` under `foxycat-wm --greeter` (`SPEC-DM-001`).

## Scenarios

- **S1 — Session desktop:** After login, `foxycat-wm` launches `foxycat-shell`; the shell connects to IPC, draws the background on every output and the panel, and reflects workspaces/focused window.
- **S2 — Workspace switch from panel:** The user clicks a workspace indicator; the shell sends `activate_workspace` to the WM; the panel updates from IPC events (including dynamic workspace add/remove/renumber).
- **S3 — Launcher:** The user presses Super+Space (WM executes `foxycat-shell --toggle-launcher`) or clicks the panel launcher button. A centered search overlay opens; typing filters installed applications; Enter launches the selected app; Escape closes it.
- **S4 — Notification:** An application calls `org.freedesktop.Notifications.Notify`; a toast appears on the primary output, expires after the requested timeout (or stays if `timeout=0`), and can be dismissed by clicking.
- **S5 — Lock and unlock:** The user presses Super+L or chooses Lock; the shell creates lock surfaces on all outputs via `ext-session-lock-v1` and shows the lock UI. Entering the correct PAM password unlocks; wrong passwords show an error, clear the field, and apply backoff delays.
- **S6 — Logout / power:** The user opens the session menu and chooses Log Out / Restart / Shut Down / Suspend; after confirmation (where required), the shell calls logind; failure shows an error and leaves the session usable.
- **S7 — Output hotplug:** A monitor is added/removed; background, panels, and lock surfaces adapt to the new output set without crashing.

## Requirements

### Functional requirements

- **FR-SHELL-001 (MUST)** — `foxycat-shell` MUST be an iced-based desktop shell consuming `foxycat-common` (`foxycat-config`, `foxycat-theme`, `foxycat-ipc`, `foxycat-ui`) and integrating the components in this specification: background, panel, launcher, notifications, lock screen UI, and session/power menu. It runs in normal session mode (not greeter mode).
- **FR-SHELL-002 (MUST)** — The shell MUST connect to the WM IPC socket as client `foxycat-shell`, complete the handshake, load the initial snapshot, and keep its UI state in sync with workspace/output/toplevel/focus events. On connection loss or failure it MUST log a diagnostic, keep the UI responsive, and retry the connection with backoff; it MUST NOT crash. Workspaces are ordered by their decimal `name`; clicking a workspace indicator sends `activate_workspace { workspace_id }`.
- **FR-SHELL-003 (MUST)** — The shell MUST create a layer-shell background surface on every connected output (background layer, anchored to all edges, no exclusive zone, keyboard interactivity none), rendering the configured wallpaper image scaled to cover the output (center-cropped, aspect preserved). Missing or invalid wallpaper files MUST fall back to the default FoxyCat background with a diagnostic; the surface layout MUST follow output hotplug.
- **FR-SHELL-004 (MUST)** — The shell MUST create a panel layer-shell surface (top layer, anchored to the left, right, and configured vertical edge — top by default or bottom when `[panel] position = "bottom"` — with exclusive zone equal to the panel height and keyboard interactivity none) on each connected output. The panel MUST show: a launcher button, workspace indicators (numeric, active highlighted, clickable), the focused toplevel title (truncated when too wide, empty when none), a locale-formatted clock/date, and a session/power menu button. Visuals (colors, typography, spacing, radii, icons) MUST come from `foxycat-theme` tokens and the bundled icon set.
- **FR-SHELL-005 (MUST)** — Every connected output displays a panel; panels reflect the global workspace list and focused toplevel consistently and update on output hotplug. Panels MUST NOT steal keyboard focus.
- **FR-SHELL-006 (MUST)** — The launcher MUST toggle from the panel launcher button and from `foxycat-shell --toggle-launcher` (invoked by the WM default keybinding `Super+Space`, `SPEC-WM-001` FR-WM-020). While open it MUST use a layer-shell overlay surface on the primary output (overlay layer, keyboard interactivity exclusive) showing a centered search UI with a dimmed scrim; Escape, clicking the scrim, or launching an application closes it, and only one launcher instance may exist per shell. Launcher strings and input MUST use the shell's localizable text catalog.
- **FR-SHELL-007 (MUST)** — The launcher MUST discover applications from `applications/*.desktop` files in `$XDG_DATA_HOME` (default `~/.local/share`) then `$XDG_DATA_DIRS` (default `/usr/local/share:/usr/share`), in that order, deduplicated by desktop file ID (earlier directory wins; desktop file IDs follow the Desktop Entry specification for subdirectories). Only `Type=Application` entries with a usable `Exec` and `Name`, not `Hidden=true`/`NoDisplay=true`, with an existing `TryExec` (resolved in `PATH` if relative), and not excluded by `OnlyShowIn`/`NotShowIn` for `XDG_CURRENT_DESKTOP=FoxyCat` are included. Entries are shown with localized `Name[locale]` (falling back to `Name`), `Comment[locale]`/`Comment`, and `Icon`.
- **FR-SHELL-008 (MUST)** — Launcher search: with an empty query all applications are listed; typing filters case-insensitively against localized `Name` and `Keywords` entries. Ranking MUST be deterministic (prefix matches before substring matches, then alphabetical by display name, then desktop file ID). Up/Down move selection, Enter launches, Escape closes; clicking an item launches it. Application icons MUST be resolved following the Freedesktop icon theme lookup (with a bundled generic fallback icon in the FoxyCat style) and failures MUST not crash the launcher.
- **FR-SHELL-009 (MUST)** — Launching an application MUST follow the Desktop Entry `Exec` rules: parse quoting/escaping, expand `%%` to `%`, remove/ignore file/URL/field codes that do not apply to a launcher invocation (`%f`, `%F`, `%u`, `%U`, `%d`, `%D`, `%n`, `%N`, `%v`, `%m`, `%i`, `%c`, `%k`, and deprecated codes) and honor `Path=` as working directory. Entries with `Terminal=true` MUST be launched through `foxycat-terminal` (for example `foxycat-terminal -e <command>`). Launch failures MUST be reported visibly (notification or launcher error) and logged without crashing the shell; the launcher closes on successful launch.
- **FR-SHELL-010 (MUST)** — The shell MUST own the session D-Bus name `org.freedesktop.Notifications` and implement `org.freedesktop.Notifications`: `GetCapabilities`, `GetServerInformation`, `Notify`, and `CloseNotification`. `Notify` MUST support app name, replaces_id replacement, app icon, summary, body, timeout (server default, never-expire when 0), and return a valid notification ID; supported capabilities MUST be reported truthfully (actions not supported in v1). Notifications MUST appear as transient toast popups on the primary output (overlay layer, above normal content, not stealing keyboard focus), at most 5 visible at once (oldest dismissed first), expire per timeout, and dismiss on click. If another process already owns `org.freedesktop.Notifications`, the shell MUST log a diagnostic, continue running without the notification service, and not crash.
- **FR-SHELL-011 (MUST)** — Locking MUST be triggered by the session menu "Lock" action and by `foxycat-shell --lock` (invoked by the WM default keybinding `Super+L`, `SPEC-WM-001` FR-WM-020). The shell MUST act as an `ext-session-lock-v1` client: create a lock surface on every connected output, keep lock surfaces covering all outputs across output hotplug (the compositor enforces `SPEC-WM-001` FR-WM-014), and render the interactive lock UI on the primary output's lock surface (locale-formatted clock/date, current user display name, prompt/password field) with covered background-only lock surfaces on the other outputs. While locked, launcher, notification toasts, and other shell overlays MUST be dismissed/hidden so no shell content other than the lock UI is visible or interactive; unlocking MUST use the protocol's unlock request only after successful authentication.
- **FR-SHELL-012 (MUST)** — Unlock authentication MUST verify the currently logged-in user through PAM using a dedicated FoxyCat lock PAM service (packaging supplies the PAM service configuration) with a conversation supporting secret (no-echo) and visible (echo) prompts as well as info/error messages; password input is masked. On authentication success the shell MUST release the lock. On failure it MUST show a clear error, clear the secret field, remain locked, and apply an exponential backoff delay before accepting the next attempt (1s doubling up to a 5s cap, reset on success). PAM/service errors MUST be shown and keep the session locked. Auth responses and passwords MUST NOT be logged or persisted.
- **FR-SHELL-013 (MUST)** — The session/power menu MUST offer Lock, Log Out…, Restart…, Shut Down…, and Suspend…. Log Out, Restart, and Shut Down MUST require a confirmation dialog naming the action; Suspend and Lock act immediately. Log Out MUST terminate the current session via logind (`org.freedesktop.login1.Manager.TerminateSession`, resolving the session from `XDG_SESSION_ID` or logind's `GetSessionByPID`), and Restart/Shut Down/Suspend MUST call logind's `Reboot`, `PowerOff`, and `Suspend`; failures/denials MUST show a clear error and keep the shell usable.
- **FR-SHELL-014 (MUST)** — The running shell MUST be a single primary instance per user session and expose a session-bus D-Bus control interface `org.foxycat.Shell1` (object `/org/foxycat/Shell1`) with methods `ToggleLauncher()` and `Lock()`. `foxycat-shell --toggle-launcher` and `foxycat-shell --lock` MUST invoke the corresponding method on the running instance and exit 0 on delivery, or exit non-zero with a diagnostic when no instance is reachable or the call fails. The primary instance MUST own the service name exclusively (launching a second shell without control flags fails with a diagnostic rather than duplicating panels).
- **FR-SHELL-015 (MUST)** — Shell configuration MUST load as TOML (`shell.toml`) via `foxycat-config` per `SPEC-CFG-001`. Initial keys include `[background] image` (optional absolute path; default background when omitted) and `[panel] position` (`"top"` or `"bottom"`, default `"top"`). Missing keys use defaults; unknown keys are warnings; invalid values follow `SPEC-CFG-001` fallback and diagnostics.
- **FR-SHELL-016 (MUST)** — All shell user-facing strings MUST come from localizable catalogs, with English (`en`) and Japanese (`ja`) catalogs provided initially; locale resolution and fallback (English) follow `SPEC-DM-001` FR-DM-018 (`LC_ALL` > `LC_MESSAGES` > `LANG`, `C`/`POSIX`/unsupported → English). Clock/date text and application `Name[locale]`/`Comment[locale]`/`Keywords[locale]` follow the effective locale. Messages supplied by D-Bus clients/notifications and PAM are displayed as sent.
- **FR-SHELL-017 (SHOULD)** — Interactive shell UI (launcher, menus, dialogs, lock prompt, settings window) SHOULD be fully keyboard-operable with visible focus: Tab/Shift+Tab move focus, Enter activates, Escape closes/cancels, and arrow keys navigate lists/menus.
- **FR-SHELL-018 (MUST)** — The session/power menu MUST include a "Settings…" entry that opens a single simple settings window (at most one per shell instance; choosing Settings while open does not create a duplicate). The settings window is a normal xdg-shell toplevel with `app_id = "foxycat-settings"` managed by the WM, built with iced/`foxycat-ui` and theme tokens, with sections: **Shell** (background image path, panel position top/bottom), **Input & Keybindings** (WM keyboard `layout`/`variant`/`options` and every FR-WM-020 keybinding action), and **About** (FoxyCat version). Labels use the en/ja catalogs.
- **FR-SHELL-019 (MUST)** — Editing and validation: the settings window shows current effective values and edits only the user config layer (`$XDG_CONFIG_HOME/foxycat/shell.toml` and `$XDG_CONFIG_HOME/foxycat/wm.toml`, default `~/.config/foxycat/...`), never `/etc/foxycat/`. On Save it MUST validate inputs before writing (panel position enum, non-empty background path absolute and readable/existing, keybinding chord syntax per FR-WM-020, no duplicate chords); invalid fields show inline errors and MUST block saving. Saving MUST be atomic and MUST preserve unrelated keys/tables in existing user files (formatting/comment preservation SHOULD be preserved, e.g., via a format-preserving TOML editor). Cancel and Escape close without writing; save/write failures show an error and leave existing files unchanged.
- **FR-SHELL-020 (MUST)** — Apply on save: after a successful write, the shell MUST apply its own `shell.toml` keys immediately (re-render background, move/resize panel) and MUST signal the WM to reload `wm.toml` via `SIGHUP` (WM reload semantics are defined in `SPEC-WM-001` FR-WM-024: keybindings and keyboard layout apply live). On success the settings window closes with a localized confirmation; if signaling or WM reload fails, the shell shows a clear diagnostic and remains usable. Shell reload/apply follows `SPEC-CFG-001` diagnostics (invalid keys fall back with diagnostics).
- **FR-SHELL-021 (MUST)** — FoxyCat packaging MUST install a GSettings schema override setting the default `org.gnome.desktop.wm.preferences` `button-layout` to `icon:minimize,maximize,close` so external CSD clients such as Chrome and GTK applications show minimize, maximize, and close controls by default in a fresh FoxyCat environment. The override MUST only change the schema default and MUST NOT override explicit per-user GSettings/dconf values. Distribution packaging or install hooks MUST recompile the GSettings schemas after installing the override.

### Non-functional requirements

- **NFR-SHELL-001 (MUST)** — `foxycat-shell` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies; shared crates from `foxycat-common` are consumed via pinned git revisions/tags (`SPEC-COMMON-001`, FR-COMMON-023).
- **NFR-SHELL-002 (MUST)** — The shell MUST function with both the GPU renderer and the tiny-skia CPU software-rendering path; lack of GPU acceleration MUST NOT prevent the desktop, launcher, lock screen, or notifications from working.
- **NFR-SHELL-003 (SHOULD)** — On Reference Hardware B at idle after login, the proportional set size (PSS) of `foxycat-shell` SHOULD be at most 150 MiB, contributing to the combined 300 MiB target in `SPEC-SYS-001` (NFR-SYS-002).

## Design details

### Architecture

```text
foxycat-wm -- IPC server ($XDG_RUNTIME_DIR/foxycat/wm.sock)
  │  snapshot + workspace/output/toplevel/focus events; commands activate_workspace/focus_toplevel/close_toplevel
  ▼
foxycat-shell (single primary instance, iced via foxycat-ui)
  ├── Background layer surfaces (all outputs, background layer)
  ├── Panel layer surfaces (all outputs, top layer, exclusive zone)
  ├── Launcher overlay (primary output, overlay layer, keyboard exclusive)
  ├── Notification toasts (primary output, overlay layer)
  ├── Lock surfaces (all outputs, ext-session-lock-v1; PAM auth)
  ├── Session/power menu + dialogs (logind D-Bus)
  ├── Simple settings window (normal toplevel, app_id "foxycat-settings")
  ├── org.freedesktop.Notifications D-Bus service
  └── org.foxycat.Shell1 D-Bus control service (for CLI/WM shortcuts)
```

- `foxycat-shell` is the only long-running UI process for the desktop chrome; helper CLI invocations (`--toggle-launcher`, `--lock`) connect to `org.foxycat.Shell1` and exit.
- D-Bus access (notifications service, logind calls, control interface) uses a permissively licensed Rust D-Bus crate (for example zbus).
- WM shortcuts that trigger the shell (`Super+Space` → `foxycat-shell --toggle-launcher`, `Super+L` → `foxycat-shell --lock`) are default keybindings in `SPEC-WM-001` FR-WM-020; WM config reload via `SIGHUP` is FR-WM-024.

### Panel layout

- Top edge by default (bottom when configured via `[panel] position = "bottom"`), full width of each output, height derived from theme spacing/typography tokens; left→right: launcher button, workspace indicators (e.g., compact numeric chips with active accent using `primary`/`secondary`), focused window title, flexible spacer, clock/date, session/power button. Every connected output has its own panel.
- Workspace indicators are derived from IPC `workspace_updated`/`workspace_removed` (upsert by `id`), sorted numerically by `name`; the active one carries `active=true`.
- The session button opens a menu; items use bundled icons (`power`, `reboot`, `suspend`, lock, logout, settings) and theme tokens.

### Settings window (simple editor)

- Opened from the session/power menu "Settings…"; regular xdg-shell toplevel with `app_id = "foxycat-settings"`, single instance per shell; theme tokens and bundled icons; en/ja strings.
- **Shell section:** background image path (empty = default background) and panel position (top/bottom). **Input & Keybindings section:** `[input.keyboard]` layout/variant/options and all FR-WM-020 actions with their current chords. **About section:** FoxyCat version.
- Effective current values are shown (user layer over system layer over defaults); edits are written only to the user layer. Unrelated keys/tables in the existing user files are preserved; format-preserving editing (e.g., `toml_edit`) is preferred so comments/formatting survive.
- Save flow: validate all fields → serialize user config files atomically (temp file + rename) → apply shell keys in-process (rebuild/re-layout background and panel surfaces) → send `SIGHUP` to the WM (shell's parent process from the session launch) → close window with localized confirmation. Validation or write failure keeps the window open with inline errors; WM-reload failure shows a diagnostic but keeps the saved config and running shell.
- Out of scope: display/output configuration, renderer selection, theme switching, notification/portal options (TOML editing or future specs).

### Launcher details

- Discovery directories: `$XDG_DATA_HOME/applications` (default `~/.local/share/applications`) and each `$XDG_DATA_DIRS` entry (default `/usr/local/share:/usr/share`) followed by `/applications`. Desktop file ID rules (subdirectory path segments joined by hyphens) dedupe entries, first directory wins.
- `.desktop` parsing per Desktop Entry specification (`[Desktop Entry]`): `Type`, `Name` + `Name[locale]`, `GenericName`, `Comment` + `Comment[locale]`, `Keywords`/`Keywords[locale]`, `Exec`, `TryExec`, `Icon`, `Terminal`, `Path`, `NoDisplay`, `Hidden`, `OnlyShowIn`/`NotShowIn` (respect `XDG_CURRENT_DESKTOP=FoxyCat`? omitted entries with OnlyShowIn not listing FoxyCat are skipped).
- Search ranking: exact prefix of display name, then word-prefix/token prefix, then substring in name, then keyword match; ties alphabetical by display name then desktop file ID.
- Empty query shows all applications in alphabetical order.
- `Terminal=true` launches through `foxycat-terminal -e` (terminal app supports executing a command via `-e`; defined in `SPEC-TERM`).
- Icon lookup follows the Freedesktop Icon Theme specification via a permissively licensed icon loader; missing icons use the bundled generic application icon from `foxycat-common`.
- Launch failure shows an error toast inside/after the launcher and logs diagnostics; the launcher remains usable.

### Notifications

- D-Bus service `org.freedesktop.Notifications`, object `/org/freedesktop/Notifications`.
- Methods: `GetCapabilities` reports the supported capabilities truthfully (`body`, `icon-static`, `persistence`; v1 does not advertise `actions`, `action-icons`, or `body-markup`, and summary/body are rendered as plain text); `GetServerInformation` → `("FoxyCat", "FoxyCat", "<version>", "1.2")`; `Notify` → upsert by `replaces_id` if an active notification with that ID exists, allocate monotonically increasing `u32` IDs, store app name/icon/summary/body/expire_timeout; `CloseNotification` closes by ID and emits `NotificationClosed` signal.
- Timeout handling: `expire_timeout = -1` uses server default (e.g., 5 seconds); `0` never expires automatically; positive milliseconds expire after that delay.
- Emits `NotificationClosed(id, reason)` (reason codes per spec: 1 expired, 2 dismissed by user, 3 closed by CloseNotification, 4 undefined/reserved) and `ActionInvoked` is not emitted in v1 since actions are unsupported.
- Popup placement: overlay layer on the primary output near the panel corner; up to 5 stacked; click dismisses (reason 2). Popups are layer-shell surfaces with keyboard interactivity none so they never steal focus.
- Notification daemon absence on name conflict: log warning, continue remaining shell features.

### Lock screen UI

- Lock request (menu or `--lock` CLI) → acquire `ext-session-lock-v1` via `foxycat-ui`, create a lock surface on every output (all outputs covered), show the interactive lock UI (clock, user, password field) on the primary output's lock surface and blank/background lock surfaces on the other outputs, and maintain coverage on output hotplug while locked. Keyboard input for the prompt is received on the interactive lock surface; the compositor routes input only to lock surfaces (FR-WM-014).
- PAM conversation: start PAM transaction for the current user with the FoxyCat lock service; handle `PAM_PROMPT_ECHO_OFF` (secret/masked), `PAM_PROMPT_ECHO_ON` (visible), `PAM_ERROR_MSG`/`PAM_TEXT_INFO` (display); on final success, send unlock; on failure reset prompt, error message, and start backoff timer; cancel/abort on lock teardown.
- Backoff: attempt failure count resets on successful unlock or when a fresh lock session starts; delays 1s, 2s, 4s, 5s, 5s, ...; input disabled during delay with remaining-time feedback.
- While lock is active, close/dismiss launcher, toasts, menus, and dialogs; ignore CLI toggle-launcher.
- PAM service file/name (`foxycat-lock`) is installed by packaging; PAM authentication runs in the unprivileged shell process (e.g., via libpam/unix_chkpwd as configured by the distro's PAM stack).
- Secrets: password strings are zeroized after use where practical, never logged or included in error reports; lock UI uses masked input.

### Session and power actions

- Resolve current session ID from `XDG_SESSION_ID` or logind `GetSessionByPID`; Log Out calls `TerminateSession(session_id)`; Restart calls `Reboot(false)`, Shut Down `PowerOff(false)`, Suspend `Suspend(false)`.
- Confirmation dialogs for Log Out, Restart, Shut Down with localized action names; Lock and Suspend execute immediately.
- If logind/polkit denies or the call fails, show an error dialog/toast with the non-sensitive description; remain logged in.
- Logout ends the session, greetd restarts the greeter (FR-DM-001/FR-SYS-002).

### Configuration example

```toml
# /etc/foxycat/shell.toml or ~/.config/foxycat/shell.toml
[background]
image = "/usr/share/wallpapers/foxycat-default.png"   # optional; absolute path

[panel]
position = "top"      # "top" | "bottom" (default "top")
```

- Additional keys (`[notifications]`, status widgets, etc.) are added by updating this spec as features are decided.
- All config loading, unknown-key warnings, and error fallback follow `SPEC-CFG-001`.

### Localization and theming

- String catalogs `en`, `ja`; locale resolution shared with `SPEC-DM-001` (FR-DM-018).
- All UI styling uses `foxycat-theme` tokens via `foxycat-ui` helpers; icons use bundled symbolic set (`icon_*` tokens). Application icons in the launcher use system icon theme lookup with bundled fallback.
- Default theme direction: dark base, fluorescent orange `primary`, fluorescent blue `secondary`.
- External GTK/Chrome client-side decoration defaults: `foxycat-shell` packaging installs `/usr/share/glib-2.0/schemas/90_foxycat.gschema.override` with
  ```ini
  [org.gnome.desktop.wm.preferences]
  button-layout='icon:minimize,maximize,close'
  ```
  This changes only the schema default for fresh environments; explicit user dconf/GSettings values keep precedence. Packages/install hooks run `glib-compile-schemas` on the system schema directory so the default takes effect (dev/manual installs must run it after copying the override).

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-SHELL-001, FR-SHELL-002 | Integration test with mock WM IPC server: handshake, snapshot/event state updates, reconnect on socket loss without crash; component smoke tests |
| FR-SHELL-003 | Surface tests with headless compositor: background layer surface per output, cover-crop rendering, missing/invalid image fallback, hotplug updates |
| FR-SHELL-004, FR-SHELL-005, FR-SHELL-017 | Panel UI/integration tests: contents, workspace chips sorted/active, click sends `activate_workspace`, title truncation, clock/date locale, per-output panels on hotplug, no keyboard focus steal, keyboard navigation/focus tests |
| FR-SHELL-006 | Launcher toggle via panel click and `--toggle-launcher`; overlay layer/keyboard interactivity/single-instance; Escape/scrim/launch close behavior; locale strings |
| FR-SHELL-007, FR-SHELL-008 | Unit tests with fixture `.desktop` files: XDG directory precedence, desktop file IDs, filtering (`Hidden`, `NoDisplay`, `TryExec`, type, `OnlyShowIn`), localized names/keywords, ranking determinism, keyboard/mouse selection, icon fallback |
| FR-SHELL-009 | Unit tests for `Exec` quoting/escaping and field-code removal, `Path=`, `Terminal=true` through `foxycat-terminal -e`; launch-failure path; launcher closes on success |
| FR-SHELL-010 | D-Bus integration tests against a mock/real session bus: methods, capabilities, replaces_id, timeout/default/never, CloseNotification, signal reasons, max-5 stacking, click dismiss, name-conflict startup path |
| FR-SHELL-011, FR-SHELL-012 | Security integration tests on a test seat/compositor: lock surfaces on all outputs, hotplug while locked, overlays hidden, unlock only after PAM success; PAM fixture prompts (secret/visible/info/error), failure backoff timing, error paths, log scan for secrets |
| FR-SHELL-013 | D-Bus tests against mock/real logind: confirmations required only for Log Out/Restart/Shut Down, session resolution, all methods called with right arguments, denial/failure error path; manual session-end check |
| FR-SHELL-014 | D-Bus control tests: single primary instance, second launch fails with diagnostic, CLI calls deliver methods and exit codes, no-instance/failure exit non-zero |
| FR-SHELL-015 | Config fixture tests: defaults, top/bottom position, background path, unknown/invalid keys fallback with diagnostics |
| FR-SHELL-016 | Locale tests (`en`, `ja`, `ja_JP.UTF-8`, `C`, partial catalogs), localized clock and desktop names, PAM/notification text verbatim |
| FR-SHELL-018, FR-SHELL-019, FR-SHELL-020 | Settings UI tests: open from session menu, single-instance behavior, sections and effective values, validation errors blocking save, atomic user-layer writes preserving unrelated keys, live shell apply (background/panel), SIGHUP delivery and WM-reload failure handling, Cancel/disk-error paths, no writes to `/etc` |
| FR-SHELL-021 | Packaging test for installed `/usr/share/glib-2.0/schemas/90_foxycat.gschema.override`; schema compile/query with isolated `GSETTINGS_SCHEMA_DIR` and empty config verifies `button-layout=icon:minimize,maximize,close`; explicit user value precedence check |
| NFR-SHELL-001 | Dependency/license audit; git pin check for `foxycat-common` dependencies |
| NFR-SHELL-002 | Builds with wgpu-only, tiny-skia-only, and default features; GPU-less smoke test of desktop, launcher, lock, notifications |
| NFR-SHELL-003 | PSS measurement of `foxycat-shell` at idle on Reference Hardware B |

## Open questions

None. Resolved by maintainer: top-edge panel on every output (position configurable top/bottom); core panel feature set only (launcher, workspaces, focused title, clock/date, session menu; no battery/volume/network/tray in v1); Spotlight-like centered launcher overlay; simple settings editor in v1 (FR-SHELL-018–FR-SHELL-020); manual lock only in v1 with auto-lock/idle deferred.

## References

- ADR-0004: Use iced as the GUI toolkit
- ADR-0005: Use greetd as the display manager backend
- ADR-0007: Use TOML for configuration
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- `SPEC-DM-001`: Display Manager Greeter (localization, power/logind, lock-independent UI)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (IPC v1, theme tokens, bundled icons, foxycat-ui layer-shell/ext-session-lock, renderer features)
- `SPEC-WM-001`: Wayland Compositor and Window Manager (IPC server, dynamic workspaces, lock enforcement, greeter handoff)
- Desktop Entry Specification; Desktop Notifications Specification; Icon Theme Specification; XDG Base Directory Specification; `ext-session-lock-v1`; `org.freedesktop.login1` D-Bus API
