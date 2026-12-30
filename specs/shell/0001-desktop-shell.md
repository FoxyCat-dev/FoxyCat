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

This specification defines `foxycat-shell`, the iced-based desktop shell for a normal FoxyCat session: background/wallpaper, desktop icons, auto-hiding dock, panel with system status controls, application launcher, notification daemon, lock screen UI with PAM authentication, session/power menu, quick settings panels for Wi-Fi/Bluetooth/volume, settings window, and the single-instance control interface used by compositor keybindings. The shell consumes `foxycat-common` (`foxycat-config`, `foxycat-theme`, `foxycat-ipc`, `foxycat-ui`) and observes/controls the WM over `foxycat-ipc`.

## Motivation and goals

- Deliver the everyday desktop chrome with a consistent FoxyCat look built from theme tokens and bundled icons.
- Reflect the compositor state (workspaces, focused window, outputs) through the `SPEC-COMMON-001` IPC protocol.
- Provide quick app discovery/launch, a hover-revealed dock, desktop icons, Wi-Fi/Bluetooth/volume status and control, notifications, a secure lock screen, and session/power actions.
- Respond to Everyday laptop controls (volume and brightness) through configurable keybindings and shell control methods.
- Stay lightweight on Reference Hardware B, including the tiny-skia software-rendering path.
- Keep the shell's UI/glue on shared crates so login and session UI share rendering, theme, and layer-shell integration.

## Non-goals

- A full settings application beyond the simple v1 settings editor (FR-SHELL-018–FR-SHELL-020) and quick-settings panels. Advanced settings (output/display configuration, renderer choice, theme switching, portal/notification options) remain TOML-edited; a fuller settings app is deferred.
- The final theme system and theme switching.
- Notification history/notification center, notification action buttons, and Do Not Disturb mode in v1 (basic transient `org.freedesktop.Notifications` popups only).
- System tray host (`StatusNotifierItem`), battery status widget/applets, and third-party tray icons in v1.
- Idle/auto-lock timers, screen dimming, DPMS, and idle inhibition UI in v1. Locking is manual (panel/session menu or `--lock`); idle detection requires compositor support and is deferred.
- Dock icon magnification/zoom effects, window thumbnails, or task grouping in v1. Dock icons keep a fixed size; hover only provides a subtle highlight.
- Desktop icon drag-and-drop repositioning, custom icon placement, or desktop widget mode in v1; desktop icons use a fixed top-left grid.
- Wi-Fi enterprise/802.1X, VPN, hotspot, static IP configuration, Bluetooth file transfer/audio profile management, and device forgetting/advanced Bluetooth settings in v1. Wi-Fi supports open and WPA/WPA2/WPA3 personal networks through NetworkManager; Bluetooth supports adapter power, discovery, pairing/agent prompts, connect/disconnect, and device listing through BlueZ.
- Brightness OSD overlays, automatic brightness, external-monitor DDC/CI brightness, and non-volume/non-brightness hardware media keys in v1 (volume/brightness keybindings act silently).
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
- **S7 — Output hotplug:** A monitor is added/removed; background, panels, desktop icons, dock, and lock surfaces adapt to the new output set without crashing.
- **S8 — Dock:** The dock stays hidden off the bottom edge except for a thin reveal strip. Moving the pointer onto the strip slides the dock up; leaving the dock slides it back down. Icons keep their size on hover (no magnification), and clicking an entry launches or focuses the application.
- **S9 — Desktop icons:** Files, folders, and `.desktop` shortcuts placed in the user's XDG desktop directory appear as a grid on the desktop; clicking selects and double-clicking opens them with the expected application.
- **S10 — Wi-Fi:** The panel shows network status; clicking it opens the Wi-Fi quick panel, lists nearby networks with signal/security state, scans on request, toggles Wi-Fi, and connects (prompting for a password for secured personal networks) or disconnects.
- **S11 — Bluetooth:** The panel shows Bluetooth status; clicking it opens the Bluetooth quick panel, toggles the adapter, scans, lists devices, and pairs/connects/disconnects devices with agent confirmation/passkey prompts when pairing requires them.
- **S12 — Volume:** The panel shows the default audio sink volume/mute state; clicking it opens a volume quick panel with a slider and mute toggle. Volume keybindings change volume by 5% steps or toggle mute.
- **S13 — Screen brightness keybindings:** Brightness up/down keybindings adjust the internal backlight by 5% steps through systemd-logind without changing keyboard focus.

## Requirements

### Functional requirements

- **FR-SHELL-001 (MUST)** — `foxycat-shell` MUST be an iced-based desktop shell consuming `foxycat-common` (`foxycat-config`, `foxycat-theme`, `foxycat-ipc`, `foxycat-ui`) and integrating the components in this specification: background, desktop icons, dock, panel/system status, launcher, notifications, lock screen UI, session/power menu, quick settings panels, and settings window. It runs in normal session mode (not greeter mode).
- **FR-SHELL-002 (MUST)** — The shell MUST connect to the WM IPC socket as client `foxycat-shell`, complete the handshake, load the initial snapshot, and keep its UI state in sync with workspace/output/toplevel/focus events. On connection loss or failure it MUST log a diagnostic, keep the UI responsive, and retry the connection with backoff; it MUST NOT crash. Workspaces are ordered by their decimal `name`; clicking a workspace indicator sends `activate_workspace { workspace_id }`.
- **FR-SHELL-003 (MUST)** — The shell MUST create a layer-shell background surface on every connected output (background layer, anchored to all edges, no exclusive zone, keyboard interactivity none), rendering the configured wallpaper image scaled to cover the output (center-cropped, aspect preserved). Missing or invalid wallpaper files MUST fall back to the default FoxyCat background with a diagnostic; the surface layout MUST follow output hotplug. On the primary output the background surface MUST also render the desktop icon grid above the wallpaper (`FR-SHELL-023`) without changing its layer, keyboard mode, or cover-crop wallpaper rendering.
- **FR-SHELL-004 (MUST)** — The shell MUST create a panel layer-shell surface (top layer, anchored to the left, right, and configured vertical edge — top by default or bottom when `[panel] position = "bottom"` — with exclusive zone equal to the panel height and keyboard interactivity none) on each connected output. The panel MUST show: a launcher button, workspace indicators (numeric, active highlighted, clickable), the focused toplevel title (truncated when too wide, empty when none), system status buttons for Wi-Fi/network, Bluetooth, and volume (summary state, clickable to open the corresponding quick settings panel, FR-SHELL-024), a locale-formatted clock/date, and a session/power menu button. Visuals (colors, typography, spacing, radii, icons) MUST come from `foxycat-theme` tokens and the bundled icon set; status buttons MUST use bundled image icon tokens (never text glyphs standing in for icons).
- **FR-SHELL-005 (MUST)** — Every connected output displays a panel; panels reflect the global workspace list and focused toplevel consistently and update on output hotplug. Panels MUST NOT steal keyboard focus.
- **FR-SHELL-006 (MUST)** — The launcher MUST toggle from the panel launcher button and from `foxycat-shell --toggle-launcher` (invoked by the WM default keybinding `Super+Space`, `SPEC-WM-001` FR-WM-020). While open it MUST use a layer-shell overlay surface on the primary output (overlay layer, keyboard interactivity exclusive) showing a centered search UI with a dimmed scrim; Escape, clicking the scrim, or launching an application closes it, and only one launcher instance may exist per shell. Launcher strings and input MUST use the shell's localizable text catalog.
- **FR-SHELL-007 (MUST)** — The launcher MUST discover applications from `applications/*.desktop` files in `$XDG_DATA_HOME` (default `~/.local/share`) then `$XDG_DATA_DIRS` (default `/usr/local/share:/usr/share`), in that order, deduplicated by desktop file ID (earlier directory wins; desktop file IDs follow the Desktop Entry specification for subdirectories). Only `Type=Application` entries with a usable `Exec` and `Name`, not `Hidden=true`/`NoDisplay=true`, with an existing `TryExec` (resolved in `PATH` if relative), and not excluded by `OnlyShowIn`/`NotShowIn` for `XDG_CURRENT_DESKTOP=FoxyCat` are included. Entries are shown with localized `Name[locale]` (falling back to `Name`), `Comment[locale]`/`Comment`, and `Icon`.
- **FR-SHELL-008 (MUST)** — Launcher search: with an empty query all applications are listed; typing filters case-insensitively against localized `Name` and `Keywords` entries. Ranking MUST be deterministic (prefix matches before substring matches, then alphabetical by display name, then desktop file ID). Up/Down move selection, Enter launches, Escape closes; clicking an item launches it. Application icons MUST be resolved following the Freedesktop icon theme lookup (with a bundled generic fallback icon in the FoxyCat style) and failures MUST not crash the launcher.
- **FR-SHELL-009 (MUST)** — Launching an application MUST follow the Desktop Entry `Exec` rules: parse quoting/escaping, expand `%%` to `%`, remove/ignore file/URL/field codes that do not apply to a launcher invocation (`%f`, `%F`, `%u`, `%U`, `%d`, `%D`, `%n`, `%N`, `%v`, `%m`, `%i`, `%c`, `%k`, and deprecated codes) and honor `Path=` as working directory. Entries with `Terminal=true` MUST be launched through `foxycat-terminal` (for example `foxycat-terminal -e <command>`). Launch failures MUST be reported visibly (notification or launcher error) and logged without crashing the shell; the launcher closes on successful launch.
- **FR-SHELL-010 (MUST)** — The shell MUST own the session D-Bus name `org.freedesktop.Notifications` and implement `org.freedesktop.Notifications`: `GetCapabilities`, `GetServerInformation`, `Notify`, and `CloseNotification`. `Notify` MUST support app name, replaces_id replacement, app icon, summary, body, timeout (server default, never-expire when 0), and return a valid notification ID; supported capabilities MUST be reported truthfully (actions not supported in v1). Notifications MUST appear as transient toast popups on the primary output (overlay layer, above normal content, not stealing keyboard focus), at most 5 visible at once (oldest dismissed first), expire per timeout, and dismiss on click. If another process already owns `org.freedesktop.Notifications`, the shell MUST log a diagnostic, continue running without the notification service, and not crash.
- **FR-SHELL-011 (MUST)** — Locking MUST be triggered by the session menu "Lock" action and by `foxycat-shell --lock` (invoked by the WM default keybinding `Super+L`, `SPEC-WM-001` FR-WM-020). The shell MUST act as an `ext-session-lock-v1` client: create a lock surface on every connected output, keep lock surfaces covering all outputs across output hotplug (the compositor enforces `SPEC-WM-001` FR-WM-014), and render the interactive lock UI on the primary output's lock surface (locale-formatted clock/date, current user display name, prompt/password field) with covered background-only lock surfaces on the other outputs. While locked, launcher, dock, notification toasts, quick settings panels, session menu, settings window, and other shell overlays MUST be dismissed/hidden so no shell content other than the lock UI is visible or interactive; unlocking MUST use the protocol's unlock request only after successful authentication.
- **FR-SHELL-012 (MUST)** — Unlock authentication MUST verify the currently logged-in user through PAM using a dedicated FoxyCat lock PAM service (packaging supplies the PAM service configuration) with a conversation supporting secret (no-echo) and visible (echo) prompts as well as info/error messages; password input is masked. On authentication success the shell MUST release the lock. On failure it MUST show a clear error, clear the secret field, remain locked, and apply an exponential backoff delay before accepting the next attempt (1s doubling up to a 5s cap, reset on success). PAM/service errors MUST be shown and keep the session locked. Auth responses and passwords MUST NOT be logged or persisted.
- **FR-SHELL-013 (MUST)** — The session/power menu MUST offer Lock, Log Out…, Restart…, Shut Down…, and Suspend…. Log Out, Restart, and Shut Down MUST require a confirmation dialog naming the action; Suspend and Lock act immediately. Log Out MUST terminate the current session via logind (`org.freedesktop.login1.Manager.TerminateSession`, resolving the session from `XDG_SESSION_ID` or logind's `GetSessionByPID`), and Restart/Shut Down/Suspend MUST call logind's `Reboot`, `PowerOff`, and `Suspend`; failures/denials MUST show a clear error and keep the shell usable.
- **FR-SHELL-014 (MUST)** — The running shell MUST be a single primary instance per user session and expose a session-bus D-Bus control interface `org.foxycat.Shell1` (object `/org/foxycat/Shell1`) with methods `ToggleLauncher()`, `Lock()`, `VolumeUp()`, `VolumeDown()`, `VolumeMute()`, `BrightnessUp()`, and `BrightnessDown()`. `foxycat-shell --toggle-launcher`, `--lock`, `--volume-up`, `--volume-down`, `--volume-mute`, `--brightness-up`, and `--brightness-down` MUST invoke the corresponding method on the running instance and exit 0 on delivery, or exit non-zero with a diagnostic when no instance is reachable or the call fails. The primary instance MUST own the service name exclusively (launching a second shell without control flags fails with a diagnostic rather than duplicating panels). Volume/brightness control methods MUST be forwarded to the audio/brightness backends described in FR-SHELL-027/028 without blocking the shell UI, and MUST work while the lock screen is active (media/brightness keys remain usable on the lock screen).
- **FR-SHELL-015 (MUST)** — Shell configuration MUST load as TOML (`shell.toml`) via `foxycat-config` per `SPEC-CFG-001`. Initial keys include `[background] image` (optional absolute path; default background when omitted), `[panel] position` (`"top"` or `"bottom"`, default `"top"`), `[dock] enabled` (boolean, default `true`) and `[dock] pinned` (array of desktop file IDs, default `[]`), and `[desktop] show_icons` (boolean, default `true`). Missing keys use defaults; unknown keys are warnings; invalid values follow `SPEC-CFG-001` fallback and diagnostics (including non-string/empty entries in `pinned`).
- **FR-SHELL-016 (MUST)** — All shell user-facing strings MUST come from localizable catalogs, with English (`en`) and Japanese (`ja`) catalogs provided initially; locale resolution and fallback (English) follow `SPEC-DM-001` FR-DM-018 (`LC_ALL` > `LC_MESSAGES` > `LANG`, `C`/`POSIX`/unsupported → English). Clock/date text, application `Name[locale]`/`Comment[locale]`/`Keywords[locale]`, desktop icon labels, dock/quick-settings labels, status strings, and errors follow the effective locale. Messages supplied by D-Bus clients/notifications, NetworkManager SSIDs, BlueZ device names, and PAM are displayed as sent.
- **FR-SHELL-017 (SHOULD)** — Interactive shell UI (launcher, dock, menus, quick settings panels, dialogs, lock prompt, settings window) SHOULD be fully keyboard-operable with visible focus: Tab/Shift+Tab move focus, Enter activates, Escape closes/cancels, and arrow keys navigate lists/menus. The dock itself has keyboard interactivity none (pointer-driven); quick settings panels use exclusive keyboard focus while open so password/passkey inputs and buttons work.
- **FR-SHELL-018 (MUST)** — The session/power menu MUST include a "Settings…" entry that opens a single simple settings window (at most one per shell instance; choosing Settings while open does not create a duplicate). The settings window is a normal xdg-shell toplevel with `app_id = "foxycat-settings"` managed by the WM, built with iced/`foxycat-ui` and theme tokens, with sections: **Shell** (background image path, panel position top/bottom), **Input & Keybindings** (WM keyboard `layout`/`variant`/`options` and every FR-WM-020 keybinding action, including volume/brightness actions), and **About** (FoxyCat version). Labels use the en/ja catalogs.
- **FR-SHELL-019 (MUST)** — Editing and validation: the settings window shows current effective values and edits only the user config layer (`$XDG_CONFIG_HOME/foxycat/shell.toml` and `$XDG_CONFIG_HOME/foxycat/wm.toml`, default `~/.config/foxycat/...`), never `/etc/foxycat/`. On Save it MUST validate inputs before writing (panel position enum, non-empty background path absolute and readable/existing, keybinding chord syntax per FR-WM-020, no duplicate chords); invalid fields show inline errors and MUST block saving. Saving MUST be atomic and MUST preserve unrelated keys/tables in existing user files (formatting/comment preservation SHOULD be preserved, e.g., via a format-preserving TOML editor). Cancel and Escape close without writing; save/write failures show an error and leave existing files unchanged.
- **FR-SHELL-020 (MUST)** — Apply on save: after a successful write, the shell MUST apply its own `shell.toml` keys immediately (re-render background, desktop icons, move/resize panel, update dock enabled/pinned entries) and MUST signal the WM to reload `wm.toml` via `SIGHUP` (WM reload semantics are defined in `SPEC-WM-001` FR-WM-024: keybindings and keyboard layout apply live). On success the settings window closes with a localized confirmation; if signaling or WM reload fails, the shell shows a clear diagnostic and remains usable. Shell reload/apply follows `SPEC-CFG-001` diagnostics (invalid keys fall back with diagnostics).
- **FR-SHELL-021 (MUST)** — FoxyCat packaging MUST install a GSettings schema override setting the default `org.gnome.desktop.wm.preferences` `button-layout` to `icon:minimize,maximize,close` so external CSD clients such as Chrome and GTK applications show minimize, maximize, and close controls by default in a fresh FoxyCat environment. The override MUST only change the schema default and MUST NOT override explicit per-user GSettings/dconf values. Distribution packaging or install hooks MUST recompile the GSettings schemas after installing the override.
- **FR-SHELL-022 (MUST)** — Dock: when `[dock] enabled = true`, the shell MUST create one dock layer-shell surface on the primary output (top layer, anchored bottom, horizontally centered, keyboard interactivity none, no exclusive zone so auto-hiding does not reserve window work area). The dock MUST show a horizontal row of app entries using theme tokens and icons: built-in entries for FoxyCat Terminal (bundled `terminal` icon), Files (bundled `files` icon), and Settings (bundled `settings` icon), followed by every distinct `[dock] pinned` desktop file ID resolved from the discovered application catalog (unknown IDs skipped with a warning; malformed config handled per FR-SHELL-015). The surface MUST be auto-hidden with only a thin reveal strip (about 4 px) visible at the bottom edge. Pointer entry on the reveal strip MUST slide the dock up into view with a short animation; while the pointer is over the dock it MUST stay visible; pointer exit MUST hide it again after a short grace delay with a slide-down animation. Icons MUST keep fixed geometry on hover — hover MUST NOT magnify, scale, or zoom icons (a subtle highlight tint is allowed). Clicking Terminal/Files MUST launch the corresponding `foxycat-*` binary, or focus an existing toplevel with a matching `app_id` when one is open; clicking Settings MUST open or focus the single settings window; pinned entries MUST launch their application via FR-SHELL-009. Launch failures MUST show a localized notification/error and be logged without crashing. The dock MUST be hidden while the session is locked, follow primary-output changes/hotplug (closed on output removal), and follow `[dock] enabled` after settings save. The dock surface MUST NOT steal keyboard focus.
- **FR-SHELL-023 (MUST)** — Desktop icons: when `[desktop] show_icons = true`, the shell MUST resolve the XDG desktop directory from `$XDG_CONFIG_HOME/user-dirs.dirs` (`XDG_DESKTOP_DIR`, expanding `$HOME`; fallback `$HOME/Desktop`) and render its non-hidden directories, regular files, symlinks, and valid `Type=Application` `.desktop` shortcuts as a top-left icon grid on the primary output's background layer surface above the wallpaper, starting below the panel area on every connected/output layout change and sized by fixed theme-derived cells (bundled/app icons at fixed size plus truncated labels; no custom positioning in v1). Entries MUST be sorted deterministically (localized/case-insensitive label, then path). `.desktop` shortcuts MUST show localized `Name[locale]`, resolve their icon through the Freedesktop lookup with bundled fallback, and launch through FR-SHELL-009 (including `Terminal=true`, `Path=`, `Exec` field codes); invalid/hidden/non-Application desktop files MUST be skipped. Directories MUST open through `foxycat-files <path>`; regular files/symlinks MUST open through `xdg-open <path>` without shell interpolation. Clicking an icon MUST select it with a visible theme-token highlight; double-clicking (two presses on the selected item within a short double-click interval) MUST open it. Launch/open failures MUST show a localized notification/error and log diagnostics without crashing. The grid MUST refresh automatically when desktop directory contents or desktop files change (short polling or filesystem watch, within about two seconds), clear stale selection, preserve the wallpaper cover-crop appearance, use keyboard interactivity none, and be covered/hidden while locked.
- **FR-SHELL-024 (MUST)** — Panel system status and quick settings panels: the panel (FR-SHELL-004) MUST include compact status buttons for Wi-Fi/network (bundled `network` icon), Bluetooth (bundled `bluetooth` icon), and volume (bundled `volume`/`volume_muted` icon plus localized-neutral percentage text). Buttons MUST reflect summary state through icon/tint/percentage, and clicking one MUST open at most one quick settings panel on the primary output (overlay layer anchored near the panel's corner, exclusive keyboard interactivity while open, theme tokens/radius surfaces, bundled icons, localized headings/labels/errors). Opening a panel MUST close the launcher/session menu/other quick panel and stop any other exclusive shell overlay; Escape, clicking the same panel button again, opening the session menu/launcher/settings, or locking MUST close it; switching status buttons closes the previous panel and opens the new one. Quick panels MUST support keyboard focus/activation (Tab/Enter/Space) in addition to pointer input. Background status workers MUST update the shell without blocking UI rendering/input (polling on the order of ~2 seconds is acceptable) and MUST handle unavailable D-Bus services/commands with a clear localized unavailable state and diagnostic log rather than crashing; stale updates MUST not resurrect closed panels. No external command may be invoked through a shell or with user-controlled shell interpolation.
- **FR-SHELL-025 (MUST)** — Wi-Fi: the shell MUST query and control NetworkManager over the system D-Bus (`org.freedesktop.NetworkManager`, device/access-point interfaces) without requiring `nmcli`. The status snapshot MUST include availability, wireless enabled state, the connected SSID when active, and nearby access points deduplicated by SSID (strongest signal), sorted by signal then SSID, each with SSID, signal strength, and secured state. The Wi-Fi quick panel MUST show the enabled/disabled state and toggle (setting `WirelessEnabled`), the connected SSID with a Disconnect action (`Device.Disconnect`), a refresh/scan action (`RequestScan`), and the network list with active indication. Clicking an open network MUST connect immediately; clicking a secured personal (WPA/WPA2/WPA3-PSK) network MUST prompt for a masked password and connect through `AddAndActivateConnection` with a `802-11-wireless` profile and `802-11-wireless-security` (`key-mgmt = "wpa-psk"`/`psk`) without logging, persisting, or retaining the password after submission/panel close; passwords MUST be cleared from UI state on cancel/close and never passed through a shell. Unsupported/enterprise networks and connect errors MUST show a clear localized error while leaving the panel usable; NetworkManager absence MUST show an unavailable state. Snapshots MUST refresh after actions and periodically for panel/status updates.
- **FR-SHELL-026 (MUST)** — Bluetooth: the shell MUST query and control BlueZ over the system D-Bus (`org.bluez` ObjectManager/Adapter1/Device1/AgentManager1/Agent1). The status snapshot MUST include availability, adapter powered/discovering/name/address state, and devices under the adapter with name/address/paired/connected state, ordered connected first, then paired, then by name/address. The Bluetooth quick panel MUST show adapter power toggle (setting `Powered`), scan/discovery toggle (`StartDiscovery`/`StopDiscovery`; discovery MUST be stopped when the panel closes and started only while powered), and a device list with localized state and click actions: connected devices disconnect (`Device.Disconnect`), paired devices connect (`Device.Connect`), and unpaired devices pair (`Device.Pair` followed by connect when appropriate). The shell MUST register a BlueZ pairing agent (`AgentManager1.RegisterAgent`/`RequestDefaultAgent`, capability `KeyboardDisplay`) and implement `org.bluez.Agent1` prompts for confirmation/authorization/service authorization (confirm/cancel), passkey/PIN entry (numeric/text input), and passkey/PIN display (informational text); prompts MUST be rendered in the Bluetooth panel using localized text with the device name/address and numeric code shown verbatim, Cancel MUST reject pairing and clear the prompt, and successful confirmation MUST complete the pending pairing/connection. Passkeys/PINs MUST NOT be logged; errors MUST show a localized error banner without crashing; BlueZ absence MUST show an unavailable state.
- **FR-SHELL-027 (MUST)** — Audio volume: the shell MUST query and control the default audio sink through PipeWire/WirePlumber's `wpctl` command with fixed arguments and no shell interpolation (`get-volume @DEFAULT_AUDIO_SINK@`, `set-volume @DEFAULT_AUDIO_SINK@ <percent>%`, `set-mute @DEFAULT_AUDIO_SINK@ toggle`). The status snapshot MUST include availability, volume percentage (0–100), muted state, and errors; missing `wpctl`/PipeWire MUST show a localized unavailable state and log a diagnostic. The volume quick panel MUST show a slider (0–100 in 5% steps, updating state and applying the selected percentage), a mute toggle icon button using bundled `volume`/`volume_muted` icons, and percentage text; panel status updates after changes. Control actions `VolumeUp`/`VolumeDown`/`VolumeMute` (FR-SHELL-014) MUST adjust the default sink by 5% up/down (clamped by PipeWire/wpctl) or toggle mute through the same worker, update UI state, and log/report errors without blocking or crashing the shell.
- **FR-SHELL-028 (MUST)** — Screen brightness: brightness control MUST enumerate `/sys/class/backlight` devices deterministically (reading `brightness`/`max_brightness`; unavailable when no valid device exists), compute a step of about 5% of `max_brightness` (at least 1) clamped to `1..=max_brightness`, and apply the new value through systemd-logind's `org.freedesktop.login1.Session.SetBrightness("backlight", <device>, <value>)` on the system bus, resolving the current session object path via `Manager.GetSessionByPID` for the shell process. Brightness control MUST NOT write sysfs directly and MUST NOT require `brightnessctl`; control actions `BrightnessUp`/`BrightnessDown` (FR-SHELL-014) MUST apply the step asynchronously without blocking the UI or changing keyboard focus, and missing backlight/logind errors MUST log a diagnostic and leave the shell usable. No brightness OSD is required in v1.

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
  ├── Background layer surfaces (all outputs, background layer; desktop icon grid on primary)
  ├── Auto-hiding Dock surface (primary output, top layer, bottom-edge hover reveal)
  ├── Panel layer surfaces (all outputs, top layer, exclusive zone; status buttons)
  ├── Quick settings overlays (primary output, overlay layer; Wi-Fi/Bluetooth/volume)
  ├── Launcher overlay (primary output, overlay layer, keyboard exclusive)
  ├── Notification toasts (primary output, overlay layer)
  ├── Lock surfaces (all outputs, ext-session-lock-v1; PAM auth)
  ├── Session/power menu + dialogs (logind D-Bus)
  ├── Simple settings window (normal toplevel, app_id "foxycat-settings")
  ├── System status workers (NetworkManager/BlueZ system D-Bus, wpctl audio)
  ├── org.freedesktop.Notifications D-Bus service
  └── org.foxycat.Shell1 D-Bus control service (for CLI/WM shortcuts)
```

- `foxycat-shell` is the only long-running UI process for the desktop chrome; helper CLI invocations (`--toggle-launcher`, `--lock`, `--volume-*`, `--brightness-*`) connect to `org.foxycat.Shell1` and exit.
- D-Bus access (notifications service, logind calls, NetworkManager, BlueZ, control interface) uses a permissively licensed Rust D-Bus crate (for example zbus). Audio volume uses the PipeWire/WirePlumber `wpctl` CLI with fixed arguments.
- WM shortcuts that trigger the shell (`Super+Space` → `foxycat-shell --toggle-launcher`, `Super+L` → `foxycat-shell --lock`, volume/brightness actions → matching CLI flags) are default keybindings in `SPEC-WM-001` FR-WM-020; WM config reload via `SIGHUP` is FR-WM-024.

### Panel layout

- Top edge by default (bottom when configured via `[panel] position = "bottom"`), full width of each output, height derived from theme spacing/typography tokens; left→right: launcher button, workspace indicators (e.g., compact numeric chips with active accent using `primary`/`secondary`), focused window title, flexible spacer, Wi-Fi/network status button, Bluetooth status button, volume status button (icon + percentage text), clock/date, session/power button. Every connected output has its own panel.
- Workspace indicators are derived from IPC `workspace_updated`/`workspace_removed` (upsert by `id`), sorted numerically by `name`; the active one carries `active=true`.
- The session button opens a menu; items use bundled icons (`power`, `reboot`, `suspend`, lock, logout, settings) and theme tokens.

### Dock

- Bottom-anchored top-layer layer-shell surface on the primary output, horizontally centered, fixed theme-derived height (~88 px) and content-derived width clamped to the output width minus margins, no exclusive zone, keyboard interactivity none.
- Hidden state keeps only the top `DOCK_REVEAL_STRIP` (~4 px) of the surface on-screen by using a negative bottom layer-shell margin; showing animates the bottom margin from hidden to visible (`0`/gap, or above a bottom panel) over ~150 ms. Leaving the surface starts a ~300 ms grace timer before hiding with the reverse slide-down animation.
- Entries: built-in Terminal (`terminal` token), Files (`files` token), Settings (`settings` token), then `[dock] pinned` desktop IDs resolved from `applications`. Icons are fixed 40 px images with a subtle highlight background on hover; never scaled/magnified. Clicking launches/focuses the app; failure produces a localized toast.
- Dock hidden while locked and when disabled; recreate on primary output change.

### Desktop icons

- Desktop directory from `user-dirs.dirs` (`XDG_DESKTOP_DIR`) with `$HOME/Desktop` fallback. A watcher/poller rescans every ~2 s and publishes an icon list to the UI.
- Grid rendered on the primary output's existing background layer surface (wallpaper still cover-cropped underneath): top-left origin below the panel height, fixed cell ~104×104 px, columns computed from output logical width, icon 48 px + truncated label below.
- Kinds: `.desktop` Application shortcut (parsed with Desktop Entry rules/localized Name/Icon), directory (bundled `files` icon, opens `foxycat-files` with path), regular file/symlink (bundled `files` icon, opens `xdg-open` with path, no shell). Hidden entries and invalid desktop files skipped; deterministic sort.
- Single click selects (secondary tint); second press on the selected item within 500 ms opens it. Spawn failures show a localized toast and log.
- Background surface keyboard interactivity stays none; pointer input arrives only when no higher surface/window covers the icon.

### System status and quick settings panels

- One `WindowRole::QuickSettings` overlay window at a time on the primary output, anchored to the panel corner (top-right or bottom-right) with a small margin, overlay layer, keyboard interactivity exclusive, dimensions per panel kind (Wi-Fi/Bluetooth taller with scrollable lists, volume compact). It closes on Escape, same panel button toggle, launcher/menu/settings opening, or lock.
- Status workers run on dedicated threads with command/update channels using futures channels; the iced app owns senders and consumes updates through a subscription. D-Bus system-bus connections are passed as `zbus::Connection` in tests (mock private system bus) and created via `Connection::system()` at runtime; missing services are logged and surface as localized unavailable/error states.
- Wi-Fi: NetworkManager D-Bus proxies call `GetDevices`/`DeviceType==2`, `WirelessEnabled`, `Device.Wireless.{ActiveAccessPoint,AccessPoints,RequestScan}`, `AccessPoint.{Ssid,Strength,Flags,WpaFlags,RsnFlags}`, `Device.Disconnect`, and `AddAndActivateConnection`. APs dedupe by SSID keeping strongest; secured is privacy/wpa/rsn flags any. Personal PSK settings dict: `connection` (`id`, `type="802-11-wireless"`), `802-11-wireless` (`ssid` bytes, `mode="infrastructure"`), optionally `802-11-wireless-security` (`key-mgmt="wpa-psk"`, `psk`). Passwords live only in the quick-panel UI string and command message, cleared on submit/cancel/close and redacted in debug output.
- Bluetooth: BlueZ ObjectManager `GetManagedObjects` yields Adapter1/Device1 properties; actions set `Powered` property, call `StartDiscovery`/`StopDiscovery`, `Device.Pair`/`Connect`/`Disconnect`. Worker registers `/org/foxycat/shell/agent` with BlueZ AgentManager1 capability `KeyboardDisplay` and default-agent request; Agent1 methods send prompt events to UI and await a oneshot reply stored in a shared broker (`AgentBroker`), so UI confirmations resolve pairing while the D-Bus call is pending. Cancel rejects with BlueZ error; panel close stops discovery.
- Volume: `wpctl` process calls with fixed argv and `LC_ALL=C`; parse `get-volume` output (`Volume: 0.35` / `[MUTED]`); `set-volume ... N%` (slider/control steps), `set-mute ... toggle`; snapshot sent to UI. Slider updates local value on change and sends set on release (plus keyboard arrows handled by iced slider). Volume up/down uses `5%+`/`5%-`.
- Brightness: scan `/sys/class/backlight` sorted by name for first with parseable `brightness`/`max_brightness` (`max > 0`); step = `max(1, max/20)`; target clamped `1..=max`. Apply via system bus: `Manager.GetSessionByPID(pid)` → session object path → `org.freedesktop.login1.Session.SetBrightness("backlight", name, target)`. Spawn on a helper thread; log diagnostics on failure; no-op when target equals current.

### Settings window (simple editor)

- Opened from the session/power menu "Settings…"; regular xdg-shell toplevel with `app_id = "foxycat-settings"`, single instance per shell; theme tokens and bundled icons; en/ja strings.
- **Shell section:** background image path (empty = default background) and panel position (top/bottom). **Input & Keybindings section:** `[input.keyboard]` layout/variant/options and all FR-WM-020 actions (including volume/brightness media-key actions) with their current chords. **About section:** FoxyCat version.
- Effective current values are shown (user layer over system layer over defaults); edits are written only to the user layer. Unrelated keys/tables in the existing user files are preserved; format-preserving editing (e.g., `toml_edit`) is preferred so comments/formatting survive.
- Save flow: validate all fields → serialize user config files atomically (temp file + rename) → apply shell keys in-process (rebuild/re-layout background, desktop icons, dock, and panel surfaces) → send `SIGHUP` to the WM (shell's parent process from the session launch) → close window with localized confirmation. Validation or write failure keeps the window open with inline errors; WM-reload failure shows a diagnostic but keeps the saved config and running shell.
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

[dock]
enabled = true        # default true; auto-hiding icon dock at the bottom edge
pinned = ["firefox.desktop"]  # desktop file IDs appended after built-in entries

[desktop]
show_icons = true     # default true; grid of XDG desktop directory entries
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
| FR-SHELL-022 | Unit/UI state tests for dock entries/pinned resolution, enabled/disabled config, lock hiding, hover enter/leave slide margins and grace timer, fixed icon size (no magnification), click launch/focus and errors; nested compositor visual/hover check with screenshots |
| FR-SHELL-023 | Unit/fixture tests for XDG desktop dir resolution (`user-dirs.dirs`/fallback), listing/sorting/hidden filtering, `.desktop` shortcut parsing/localized labels, selection and double-click open actions, refresh polling and failure paths; nested compositor visual/interaction check |
| FR-SHELL-024 | Quick-settings state tests (single overlay, toggle/switch/Escape/close on lock/launcher/menu, panel status updates), packaged icon token tests, nested compositor visual check of panel status buttons and panels |
| FR-SHELL-025 | Private mock system-bus D-Bus tests for NetworkManager query (devices/APs/active SSID/dedupe/sort/flags), enable toggle, scan, connect open and WPA-PSK settings/secret handling, disconnect, unsupported/error/unavailable paths; UI tests for password prompt/clear/error and list interactions |
| FR-SHELL-026 | Private mock system-bus D-Bus tests for BlueZ ObjectManager parsing/order, power toggle, discovery start/stop + stop on panel close, pair/connect/disconnect, AgentManager registration and Agent1 confirm/passkey/PIN/cancel flows, error/unavailable paths; UI tests for prompts and device actions |
| FR-SHELL-027 | Fake `wpctl` script tests for get-volume parsing, slider/control set-volume percentage and ±5% steps, mute toggle, unavailable/error paths, debug redaction; UI state/slider/mute tests; nested compositor visual check with fake `wpctl` |
| FR-SHELL-028 | Backlight fixture tests (missing/invalid devices, step math/clamping), private mock system-bus logind tests for `GetSessionByPID` + `Session.SetBrightness`, no-op at limits, error diagnostics; control action/CLI tests |
| NFR-SHELL-001 | Dependency/license audit; git pin check for `foxycat-common` dependencies |
| NFR-SHELL-002 | Builds with wgpu-only, tiny-skia-only, and default features; GPU-less smoke test of desktop, launcher, lock, notifications |
| NFR-SHELL-003 | PSS measurement of `foxycat-shell` at idle on Reference Hardware B |

## Open questions

None. Resolved by maintainer: top-edge panel on every output (position configurable top/bottom); core panel feature set (launcher, workspaces, focused title, clock/date, session menu) now extended with Wi-Fi/Bluetooth/volume status and quick settings panels, an auto-hiding non-magnifying bottom dock, desktop icons, and volume/brightness keybindings; Spotlight-like centered launcher overlay; simple settings editor in v1 (FR-SHELL-018–FR-SHELL-020); manual lock only in v1 with auto-lock/idle deferred. System tray, battery widget, brightness OSD, Wi-Fi enterprise, and Bluetooth file transfer/audio profile management remain out of scope for v1.

## References

- ADR-0004: Use iced as the GUI toolkit
- ADR-0005: Use greetd as the display manager backend
- ADR-0007: Use TOML for configuration
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- `SPEC-DM-001`: Display Manager Greeter (localization, power/logind, lock-independent UI)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (IPC v1, theme tokens, bundled icons including bluetooth/volume_muted, foxycat-ui layer-shell/ext-session-lock, renderer features)
- `SPEC-WM-001`: Wayland Compositor and Window Manager (IPC server, dynamic workspaces, lock enforcement, greeter handoff, volume/brightness keybindings)
- Desktop Entry Specification; Desktop Notifications Specification; Icon Theme Specification; XDG Base Directory Specification; `user-dirs.dirs`; `ext-session-lock-v1`; `org.freedesktop.login1` D-Bus API; NetworkManager D-Bus API; BlueZ D-Bus API (`org.bluez`); `wpctl` (WirePlumber CLI)
