---
spec: SPEC-WM-001
title: Wayland Compositor and Window Manager
status: accepted
area: WM
adrs: [ADR-0002, ADR-0003, ADR-0005]
supersedes: []
superseded_by: []
---

# SPEC-WM-001: Wayland Compositor and Window Manager

## Summary

This specification defines `foxycat-wm`, FoxyCat's Wayland compositor and window manager built on Smithay. It covers the udev/DRM session backend, GPU and software rendering, outputs and input, required Wayland protocols, window management and decorations, workspaces, XWayland, session locking, the WM↔client IPC server, normal-session lifecycle (including launching `foxycat-shell`), and the `--greeter` mode reused by `foxycat-dm`.

## Motivation and goals

- Provide the core of the FoxyCat Wayland session: display handling, input, window management, and a stable IPC surface for the shell and apps.
- Keep the compositor lightweight and responsive on Reference Hardware B, with a software-rendering path.
- Offer a consistent, design-conscious look through theme-token-styled server-side decorations.
- Reuse the same compositor for the login screen via greeter mode (ADR-0005).
- Support X11 applications through XWayland without maintaining an X11 session.
- Enforce session locking securely through `ext-session-lock-v1`.

## Non-goals

- An X11 session or X11 window manager (ADR-0002).
- Implementing the greeter UI, authentication prompts, or lock-screen UI/authentication (owned by `foxycat-dm` and `foxycat-shell`).
- PAM/session launch/VT management (owned by greetd/logind).
- A GUI display-configuration or window-rules editor in v1; output configuration is TOML-driven.
- Screen capture, screen sharing, and remote-desktop protocols in this spec (portal/screen-cast comes later).
- Multi-seat or remote sessions.
- The final theme system; decoration visuals use theme tokens from `foxycat-theme`.
- Tiling window management or a layout engine; FoxyCat uses floating, overlapping windows (decided), with edge snapping and Alt+Tab switching.

## Scenarios

- **S1 — Session start:** greetd logs the user in and starts the FoxyCat session. `foxycat-wm` takes over the seat via libseat/logind, configures outputs and input, starts XWayland and the IPC server, then launches `foxycat-shell`; the desktop becomes usable.
- **S2 — Window lifecycle:** The user opens the terminal and file manager, focuses and raises windows by clicking, moves/resizes them, maximizes, minimizes, restores, and closes them.
- **S3 — Workspace switch:** The user presses Super+Page_Down (or clicks a workspace indicator in the shell panel). The next workspace becomes active, windows on the previous workspace disappear, a new trailing workspace is added when needed, and IPC state events update the shell.
- **S4 — X11 app:** The user starts an X11 application; XWayland maps it and `foxycat-wm` manages it like a native toplevel (focus, move/resize, workspaces, decorations).
- **S5 — Lock:** The shell starts a session lock. Lock surfaces cover all outputs, input goes only to the lock screen, and the session cannot be shown or unlocked until the protocol unlock occurs.
- **S6 — Greeter:** greetd runs `foxycat-wm --greeter`. The compositor starts `foxycat-dm greeter`, exposes output information (including the primary output) over IPC, and does not start the shell or XWayland. When the greeter exits successfully, the compositor exits 0 so greetd starts the chosen session.
- **S7 — Output hotplug:** A monitor is unplugged while windows are open. Windows on that output move to a remaining output, IPC emits `output_removed` and updated window/output events, and rendering continues on remaining outputs.
- **S8 — Shell crash:** `foxycat-shell` crashes unexpectedly during a session. The compositor keeps running and restarts the shell with backoff after a short delay.
- **S9 — Window switching:** The user holds Alt and presses Tab repeatedly; every window on the active workspace is cycled in MRU order, the shell shows a window-switcher overlay with icons/titles via `window_switcher_updated`, and releasing Alt commits the selected window while Escape cancels back to the original window.

## Requirements

### Functional requirements

- **FR-WM-001 (MUST)** — `foxycat-wm` MUST be a Wayland compositor and window manager built on Smithay that runs as the logged-in user's session process using the udev/DRM/libinput/libseat backend (logind seat management) and MUST NOT require root privileges.
- **FR-WM-002 (MUST)** — Rendering MUST support the Smithay GL/EGL renderer for hardware acceleration and the Smithay pixman renderer for CPU-based software rendering. A `renderer` configuration key (`auto`, `gl`, `pixman`) selects the mode; `auto` prefers GL.
- **FR-WM-003 (SHOULD)** — In `auto` mode, if GL/EGL renderer initialization fails, the compositor SHOULD fall back to the pixman software renderer with a diagnostic and continue startup rather than failing the login.
- **FR-WM-004 (MUST)** — Output management MUST apply TOML-defined output settings matched by output connector name: enabled/disabled, mode, position, scale, rotation, and primary designation. Unconfigured outputs MUST be enabled at their preferred mode and auto-placed. At most one output may be primary; if none is designated, the first connected output is primary. Output hotplug (add/remove/change) MUST NOT crash the compositor, windows on a removed output MUST move to a remaining output, and IPC output events MUST reflect the change.
- **FR-WM-005 (MUST)** — Input MUST be handled through libinput (keyboard, pointer, touchpad; hotplug of input devices supported). Keyboard layout/variant/options MUST come from WM configuration (`[input.keyboard]`), defaulting to `XKB_DEFAULT_LAYOUT`/`XKB_DEFAULT_VARIANT`/`XKB_DEFAULT_OPTIONS` when set and otherwise `us`/empty.
- **FR-WM-006 (MUST)** — In normal session mode, `foxycat-wm` MUST start its IPC server and XWayland (when available), then launch `foxycat-shell` as a child process with the session environment (including `WAYLAND_DISPLAY`, `DISPLAY`, `XDG_RUNTIME_DIR`, and XDG session variables inherited from the session). If `foxycat-shell` exits unexpectedly, the compositor MUST continue running and restart it after a 1-second backoff, logging a diagnostic; on compositor shutdown it MUST NOT restart the shell. On SIGTERM/SIGINT it MUST terminate cleanly and exit.
- **FR-WM-007 (MUST)** — `foxycat-wm --greeter` MUST run a minimal greeter compositor: it MUST start the IPC server (exposing output metadata including the primary output), MUST launch `foxycat-dm greeter` as a child process inheriting `GREETD_SOCK`, and MUST NOT start `foxycat-shell`, XWayland, or user applications. It MUST support layer-shell surfaces for the greeter UI. If the greeter exits with status 0 (after successful `start_session`), the compositor MUST exit promptly with status 0; if the greeter terminates abnormally, the compositor MUST exit non-zero.
- **FR-WM-008 (SHOULD)** — `foxycat-wm` SHOULD provide a nested (winit) or headless backend mode for development and automated tests, selected by command-line flags, while production sessions use the udev backend.
- **FR-WM-009 (MUST)** — The compositor MUST implement at least these Wayland protocols: `wl_compositor`, `wl_subcompositor`, `wl_shm`, `wl_seat`, `wl_output`, `wl_data_device_manager`, `xdg_wm_base` (xdg-shell), `zxdg_decoration_manager_v1`, `xdg_activation_v1`, `xdg_output_v1`, `wlr_layer_shell_v1`, `ext_session_lock_v1`, `viewporter`, `wp_single_pixel_buffer_v1`, `wp_primary_selection_unstable_v1`, `zwp_idle_inhibit_manager_v1`, `zwp_pointer_constraints_v1`, `zwp_relative_pointer_v1`, and `zwlr_screencopy_manager_v1` (`wlr-screencopy-unstable-v1`). Additional protocols may be added without changing this requirement.
- **FR-WM-010 (MUST)** — xdg-shell toplevel and popup handling MUST map/unmap surfaces, route and dismiss popups correctly (including outside-click grabs), honor client-requested fullscreen and maximized states, and keep popups positioned relative to their parents. Invalid or misbehaving clients MUST NOT crash the compositor.
- **FR-WM-011 (MUST)** — The compositor MUST draw FoxyCat-specific server-side decorations (titlebar with title, and close/minimize/maximize controls using bundled FoxyCat icon assets and `foxycat-theme` tokens) for managed toplevels that use server-side decorations. `zxdg_decoration_manager_v1` MUST be advertised; the compositor MUST select server-side decoration mode for clients that request server-side decorations or leave the mode unset, and MUST honor a client-side decoration request by selecting client-side mode and drawing no compositor titlebar for that toplevel (avoiding double titlebars). XWayland windows MUST always receive server-side decorations. Clients that do not use xdg-decoration manage their own decorations (keeping client-side decorations to avoid double titlebars).
- **FR-WM-012 (MUST)** — Layer-shell handling MUST honor the protocol layers (background, bottom, top, overlay), anchors, margins, exclusive zones, and keyboard interactivity modes (`none`, `on-demand`, `exclusive`). The usable work area for maximized/snapped/tiled windows MUST exclude exclusive zones of panels/docks on each output. Non-interactive layer surfaces MUST NOT steal keyboard focus.
- **FR-WM-013 (MUST)** — XWayland MUST be started during normal session startup when the XWayland binary is available, and X11 toplevels MUST be managed as first-class windows (focus, move/resize, maximize/minimize/close, workspaces, server-side decorations, task switching). The compositor MUST set `DISPLAY` for child processes and integrate X11 clipboard/selection with the Wayland data device. If XWayland is unavailable, the session MUST continue without X11 support and log a diagnostic.
- **FR-WM-014 (MUST)** — The compositor MUST implement the `ext_session_lock_v1` server protocol securely: while locked, lock surfaces MUST cover every output and no other client content (including other lock/blank surfaces) may be shown, input MUST go only to lock surfaces, output changes must maintain coverage, and the compositor MUST NOT unlock unless the lock client requests unlock. If the lock client disconnects unexpectedly, the session MUST remain locked (no automatic unlock or exposure of locked content).
- **FR-WM-015 (MUST)** — Focus management MUST use click-to-focus by default. Newly mapped toplevels MUST receive focus unless they are transient/dialog or an activation request indicates otherwise; `xdg_activation_v1` activation requests MUST be honored (focusing/raising the target and switching workspace if needed). The focused toplevel MUST be raised above normal windows; transient/dialog toplevels MUST stay above their parent. Focus changes MUST update IPC state and emit `focus_changed` / `toplevel_updated` / workspace events as appropriate.
- **FR-WM-016 (MUST)** — Window operations MUST include move, resize, maximize/restore, minimize, close, and fullscreen/exit-fullscreen. Titlebar dragging MUST move windows, border dragging MUST resize them, double-clicking the titlebar MUST toggle maximize, and titlebar buttons MUST close/minimize/maximize. Dialogs/transients MUST close when their parent is destroyed. Minimized toplevels MUST be restorable via `focus_toplevel` or task switching.
- **FR-WM-017 (MUST)** — In the floating-stacking model, new toplevels MUST be placed on the active output/workspace with a deterministic initial geometry (centered or cascaded, avoiding exact overlap where practical); maximized toplevels MUST fill the output's work area; resizing MUST respect min/max size hints; restoring from maximize MUST return to the previous geometry; dialogs/transients MUST be centered over their parent when opened.
- **FR-WM-018 (MUST)** — Floating windows MUST support edge snapping: dragging a window to the left/right edge of the work area snaps it to that half; dragging to the top edge maximizes it; dragging a snapped/maximized window away restores its previous size; holding a modifier (default Shift during drag) MUST suppress snapping. Super+left-drag MUST move a window from anywhere; Super+right-drag MUST resize from anywhere.
- **FR-WM-019 (MUST)** — Workspaces MUST be dynamic and shared across all outputs: workspaces form a contiguous numbered sequence `1..N` (display `name` is the decimal index; internal `id` is stable), with at least one workspace, exactly one trailing empty workspace (`N`), and every earlier workspace `1..N-1` containing at least one toplevel. A new trailing empty workspace MUST be appended whenever the last workspace receives a toplevel (opened or moved there). When a non-active workspace becomes empty and is not the trailing empty workspace, it MUST be removed. When the active workspace becomes empty and more than one workspace exists, it MUST be removed and focus MUST move to the nearest remaining workspace (prefer the next, otherwise previous). Remaining workspaces MUST be renumbered; clients receive `workspace_updated` (upsert, including name/active changes), `workspace_removed`, and resulting state events. Workspaces MUST be switchable via the IPC `activate_workspace` command and keyboard shortcuts (FR-WM-020); moving a toplevel to the next/previous workspace via shortcut MUST move it and follow with focus.
- **FR-WM-020 (MUST)** — Default keybindings MUST be active without user configuration and MUST be overridable through the `[keybindings]` TOML table (FR-WM-023):
  - `spawn_terminal` = `Super+Return` (launches `foxycat-terminal`)
  - `spawn_files` = `Super+E` (launches `foxycat-files`)
  - `toggle_launcher` = `Super+Space` (runs `foxycat-shell --toggle-launcher`)
  - `lock_session` = `Super+L` (runs `foxycat-shell --lock`)
  - `cycle_next_window` = `Alt+Tab`, `cycle_prev_window` = `Alt+Shift+Tab` (MRU order among toplevels on the active workspace; restores minimized ones)
  - `close_window` = `Alt+F4`
  - `workspace_next` = `Super+Page_Down`, `workspace_prev` = `Super+Page_Up`
  - `move_window_to_next_workspace` = `Super+Shift+Page_Down`, `move_window_to_prev_workspace` = `Super+Shift+Page_Up`
  - `snap_left` = `Super+Left`, `snap_right` = `Super+Right`
  - `toggle_maximize` = `Super+Up`, `restore_or_minimize` = `Super+Down`
  - `volume_down` = `XF86AudioLowerVolume`, `volume_up` = `XF86AudioRaiseVolume`, `volume_mute` = `XF86AudioMute` (run `foxycat-shell --volume-down`, `--volume-up`, `--volume-mute`; `SPEC-SHELL-001` FR-SHELL-027)
  - `brightness_down` = `XF86MonBrightnessDown`, `brightness_up` = `XF86MonBrightnessUp` (run `foxycat-shell --brightness-down`, `--brightness-up`; `SPEC-SHELL-001` FR-SHELL-028)
  Keybinding values are single chord strings (`Modifier[+Modifier...]+Key` or a standalone `XF86*` function/media keysym, modifiers from `Super`, `Ctrl`, `Alt`, `Shift`, case-insensitive; at least one of `Super`/`Ctrl`/`Alt` is required unless the key is an `XF86*` media/function keysym such as `XF86AudioRaiseVolume`; key names follow xkbcommon keysym names). An empty string disables the action. Unknown action names are warnings per `SPEC-CFG-001`; syntactically invalid chords or two actions bound to the same chord are validation errors (fallback to defaults per `SPEC-CFG-001`). Spawn failures MUST log a diagnostic without crashing.
- **FR-WM-021 (MUST)** — The IPC server MUST implement `SPEC-COMMON-001` in both normal and greeter modes: snapshot plus workspace/output/toplevel/focus events consistent with compositor state, and v1 commands `activate_workspace`, `focus_toplevel` (also unminimizing/restoring as needed), and `close_toplevel`. IPC handling MUST NOT block rendering or input, and malformed/slow clients MUST be isolated per `SPEC-COMMON-001`. The greeter MUST be able to connect as a client named `foxycat-dm` to obtain output/primary metadata.
- **FR-WM-022 (MUST)** — Fault isolation: a Wayland/XWayland client disconnecting, crashing, or violating protocol MUST NOT crash the compositor; its surfaces/toplevels MUST be removed and IPC events (`toplevel_removed`, `focus_changed`, etc.) emitted. Output removal, shell crash, and invalid IPC commands MUST likewise leave the compositor alive and consistent.
- **FR-WM-023 (MUST)** — WM configuration MUST be loaded through `foxycat-config` as TOML (`wm.toml`) per `SPEC-CFG-001`, including at least `renderer`, `[input.keyboard]` (`layout`, `variant`, `options`), `[outputs."<connector>"]` (`enabled`, `mode`, `position`, `scale`, `rotation`, `primary`), and `[keybindings]` (FR-WM-020 actions). Missing keys use built-in defaults; unknown keys are warnings; invalid values (types, ranges, enums, duplicate primaries, invalid/conflicting chords) follow `SPEC-CFG-001` fallback and diagnostics.
- **FR-WM-024 (MUST)** — On receiving `SIGHUP` (for example after saving keybindings from the shell settings editor, `SPEC-SHELL-001` FR-SHELL-020), `foxycat-wm` MUST reload `wm.toml` through `foxycat-config` per `SPEC-CFG-001` and apply `[keybindings]` and `[input.keyboard]` live without restarting the compositor. Configuration keys without live-apply support (`renderer`, `[outputs.*]`) MUST keep their current runtime values and emit an informational diagnostic when their values differ after reload. Invalid reloaded configuration MUST follow `SPEC-CFG-001` (built-in defaults for applied settings with diagnostics); reload must NEVER terminate the compositor.
- **FR-WM-025 (MUST)** — Screen capture for the portal: `foxycat-wm` MUST implement `zwlr_screencopy_manager_v1` (`wlr-screencopy-unstable-v1`) for every enabled output so same-user clients (specifically `foxycat-portal`, `SPEC-PORTAL-001` FR-PORTAL-013) can copy output frames. A frame capture MUST render the output's current composited state at capture time (including client and layer-shell surfaces present then) into the output's buffer geometry, correctly honoring output scale and rotation/transform, and MUST support shm ARGB8888 buffers (dmabuf optional). Multiple simultaneous and sequential frame requests MUST be supported; cancelled, failed, or destroyed frames and clients MUST NOT crash the compositor or disturb displayed clients.
- **FR-WM-026 (MUST)** — IME text input: `foxycat-wm` MUST advertise `zwp_text_input_manager_v3` (`text-input-unstable-v3`) and `zwp_input_method_manager_v2` (`input-method-unstable-v2`) on each seat. Text-input focus MUST follow keyboard focus (enter/leave and enable/disable); focused clients' surrounding text, content type/purpose, text change cause, cursor rectangle, and commit state MUST be forwarded to the active input method; the input method MUST be able to activate/deactivate, send preedit/commit/delete-surrounding-text and `done`, and grab keyboard input while composing. Compositor keybindings MUST remain active while the input method holds a keyboard grab. The input method MUST be able to create an input popup surface rendered above the focused surface, positioned adjacent to the text-input cursor rectangle without covering that rectangle (below it by default with a small gap, or above when there is insufficient space below, clamped within the focused window/output bounds), repositioned when the cursor rectangle or popup geometry changes, and dismissed on deactivation; an input-method disconnect MUST deactivate it, restore normal keyboard delivery to the focused client, and MUST NOT crash the compositor. Access to input-method globals is restricted to same-user session clients by the Wayland socket permissions (the same session trust boundary as other session protocols).
- **FR-WM-027 (MUST)** — Window switcher session: `cycle_next_window`/`cycle_prev_window` MUST keep a switcher session while the Alt modifier remains held: the first press snapshots an MRU-ordered candidate list of all toplevels on the active workspace (including minimized windows), selects the next/previous candidate (wrapping around), and each subsequent press while Alt is held advances/wraps through that frozen list instead of bouncing between only the two most recent windows. Focus MUST move to the selected window live (restoring it if minimized), releasing Alt MUST commit the selection and end the session, and Escape MUST cancel and restore the originally focused window. Each session change MUST broadcast `window_switcher_updated` per FR-COMMON-026 (`active=true` with selected toplevel ID and ordered candidate `ToplevelInfo` entries, then `active=false` with an empty list on commit/cancel); focus/workspace changes that invalidate candidates, lock, or all-candidate loss MUST end the session and broadcast the inactive event. MRU history after commit MUST keep the selected window first followed by the remaining starting-order candidates.
- **FR-WM-028 (MUST)** — XWayland GPU acceleration and DRI3: when the compositor uses the GL/EGL renderer on a DRM device with a render node, it MUST advertise `zwp_linux_dmabuf_v1` version 4 or later with default feedback identifying the render-capable DRM device and the renderer-supported dmabuf formats/modifiers, import submitted dmabuf buffers into the active renderer (preserving the DRM node association for imported buffers), and otherwise let XWayland initialize Glamor through EGL/GBM so X11 clients see the DRI3 and Present extensions and GPU-backed Vulkan/OpenGL presentation (including Unity launched with Vulkan) works. When no suitable DRM render node is available (for example a software-only nested configuration), the compositor MUST fall back safely (dmabuf v3 or no dmabuf global, and XWayland SHM) without failing startup. Dmabuf import or XWayland Glamor initialization failures MUST NOT crash the compositor or prevent X11 clients from running.

### Non-functional requirements

- **NFR-WM-001 (SHOULD)** — On Reference Hardware B at idle after login, the proportional set size (PSS) of `foxycat-wm` SHOULD be at most 150 MiB, contributing to the combined 300 MiB target in `SPEC-SYS-001` (NFR-SYS-002).
- **NFR-WM-002 (MUST)** — `foxycat-wm` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies (ADR-0006); it consumes shared crates from `foxycat-common` via pinned git revisions/tags (`SPEC-COMMON-001`, FR-COMMON-023).

## Design details

### Process and session model

```text
greetd -> session command -> foxycat-wm (user session, udev/libseat backend)
                               ├── foxycat-ipc server ($XDG_RUNTIME_DIR/foxycat/wm.sock)
                               ├── XWayland (normal mode; DISPLAY exported to children)
                               ├── foxycat-shell (normal mode; child process, restarted on crash)
                               └── foxycat-dm greeter (greeter mode; inherits GREETD_SOCK)
```

- Normal mode starts shell after the Wayland socket and XWayland are ready; the shell inherits the environment needed to launch apps.
- Greeter mode (`--greeter`) is a minimal configuration of the same compositor: udev backend, layer-shell + xdg-shell, IPC server, no XWayland/shell/user apps. The greeter uses layer-shell surfaces through `foxycat-ui` and IPC output metadata (`OutputInfo.primary`) for the FR-DM-020 layout.
- Shell restart policy: unexpected exit → wait 1 second → restart; repeated crashes are logged with backoff; SIGTERM/SIGINT shuts down all children and exits.

### Required configuration keys (initial schema)

```toml
# /etc/foxycat/wm.toml or ~/.config/foxycat/wm.toml
renderer = "auto"          # "auto" | "gl" | "pixman"

[input.keyboard]
layout = "us"              # xkb layout; default from XKB_DEFAULT_LAYOUT or "us"
variant = ""               # default from XKB_DEFAULT_VARIANT or ""
options = ""               # default from XKB_DEFAULT_OPTIONS or ""

[outputs."DP-1"]
enabled = true
mode = "1920x1080@60"      # optional; preferred mode if omitted
position = "0,0"           # optional; auto-placed if omitted
scale = 1.0                # optional
rotation = "normal"        # "normal" | "left" | "right" | "inverted"
primary = true             # at most one output; default false

[keybindings]
# All entries optional; omitted actions keep their defaults. "" disables an action.
spawn_terminal = "Super+Return"
spawn_files = "Super+E"
toggle_launcher = "Super+Space"
lock_session = "Super+L"
cycle_next_window = "Alt+Tab"
close_window = "Alt+F4"
workspace_next = "Super+Page_Down"
snap_left = "Super+Left"
volume_down = "XF86AudioLowerVolume"
volume_up = "XF86AudioRaiseVolume"
volume_mute = "XF86AudioMute"
brightness_down = "XF86MonBrightnessDown"
brightness_up = "XF86MonBrightnessUp"
```

- Output tables are keyed by connector name; unknown connector entries are ignored with a warning (the connector is absent).
- Invalid enum strings, duplicate primary outputs, invalid chords, or two actions bound to the same chord are validation errors handled per `SPEC-CFG-001` (fallback to built-in defaults with diagnostics). Unknown keybinding action names are warnings and skipped.
- **SIGHUP reload:** on `SIGHUP`, reload `wm.toml` with `foxycat-config`, re-apply `[keybindings]` and `[input.keyboard]` live, log an informational diagnostic when unsupported live keys (`renderer`, `[outputs.*]`) changed, and fall back to defaults with diagnostics on invalid config (FR-WM-024). The shell settings editor triggers this after writing user config files.

### Window management model (floating stacking)

- **Stacking:** normal windows stack in focus/raise order; the focused window is topmost; dialogs/transients sit above their parents; fullscreen windows occupy their output above normal windows, with layer-shell surfaces ordered per protocol priority.
- **Geometry:** initial placement uses a deterministic cascade from the top-left of the work area (offset per open window, wrapping) with dialog centering over the parent; maximize/snap respect the work area; state is tracked per toplevel so restore returns to the pre-maximize/pre-snap rectangle.
- **Workspaces (dynamic):** contiguous numbered workspaces `1..N` shared by all outputs; invariant: `N >= 1`, workspace `N` is the single trailing empty workspace, earlier workspaces each hold at least one toplevel. Opening/moving a toplevel onto the last workspace appends a new trailing empty workspace; empty non-trailing/non-active workspaces are removed with renumbering; if the active workspace becomes empty and `N > 1`, it is removed and focus moves to the nearest remaining workspace (next preferred, else previous). New or renumbered workspaces are announced via `workspace_updated` (upsert); removed ones via `workspace_removed`. Only active workspace toplevels are mapped; moved windows keep their geometry per workspace.
- **Focus:** click-to-focus; pointer buttons on unfocused windows focus them; keyboard focus follows the focused toplevel; layer-shell keyboard-interactive surfaces (lock, greeter, launcher) take focus according to their protocols.
- **Alt+Tab:** MRU list of toplevels on the active workspace; pressing cycles through every candidate while Alt is held using a frozen switcher session (no two-window bounce), commits on Alt release, cancels with Escape restoring the original window; minimized entries are included and restored on activation. The WM broadcasts `window_switcher_updated` on every session change so the shell can show its candidate thumbnails/list overlay (`SPEC-SHELL-001` FR-SHELL-034).

### Decorations

- Titlebar shows the window title (localized client title), close/minimize/maximize buttons using the bundled FoxyCat icon set and `foxycat-theme` tokens (radii, colors, typography, spacing). Decorations are drawn by the compositor; hit-testing handles buttons, titlebar drag, double-click, and resize borders.
- XWayland windows receive the same server-side decorations. Wayland clients that use `zxdg_decoration_manager_v1` are answered with server-side mode when they request server-side decorations or leave the mode unset; a client-side mode request is honored (client-side mode is selected and the compositor draws no titlebar for that toplevel). Clients that do not use xdg-decoration (CSD-only) keep their own decorations to avoid double titlebars.

### Text input and input methods

- Advertise `zwp_text_input_manager_v3` and `zwp_input_method_manager_v2` on the seat. Text-input focus follows keyboard focus: the compositor forwards enter/leave and client text-input state to the active input method and delivers input-method preedit/commit/delete-surrounding-text/done events to the focused client.
- Input methods may grab keyboard input while composing; compositor keybindings remain active (matched chords are intercepted before forwarding). Disconnecting or deactivating an input method releases the grab and restores normal key delivery to the focused client without crashing.
- Input-method popup surfaces are tracked with the compositor `PopupManager` (`PopupKind::InputMethod`) and rendered above the focused surface adjacent to the text-input cursor rectangle: place the popup just below the cursor rectangle (`y = cursor.y + cursor.height + gap`) when it fits within the focused window/output, otherwise just above (`y = cursor.y - popup_height - gap`), clamp horizontally within the focused window/output, and recompute on cursor or popup size commits so the popup never covers the cursor/input rectangle. Cursor rectangle updates reposition the popup and deactivation dismisses it. Popups render for both Wayland toplevels and layer-shell text inputs.

### What lives where

- `foxycat-config`: TOML loading/validation (`SPEC-CFG-001`).
- `foxycat-theme`: decoration and UI tokens.
- `foxycat-ipc`: message types/codec/server transport used by the compositor and clients.
- `foxycat-ui` is a client-side helpers crate used by the greeter/shell, not by the compositor; decoration icons come from the bundled asset set owned by `foxycat-common`.
- Shell/lock/greeter UI and authentication are specified in their own component specs.

### Screen capture for portals

- The compositor exposes `zwlr_screencopy_manager_v1`; clients create frames bound to an output and submit a buffer matching the announced shm format/size (ARGB8888 required) or request dmabuf where supported.
- On capture the compositor renders that output's current scene (normal windows, layer-shell surfaces, cursor per protocol flags) into the client buffer and sends `ready`/`failed` per protocol, honoring output scale and transform. Frame destruction/cancellation is handled without side effects.
- Used by `foxycat-portal` for screenshots (FR-PORTAL-013); same-user session only (no remote/multi-user capture). ScreenCast/screencast streaming (PipeWire) is out of scope for this amendment.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-WM-001, FR-WM-008 | Build/run tests on Reference Hardware A and a test seat/VM; nested/headless backend tests in CI for automated scenarios |
| FR-WM-002, FR-WM-003 | Startup tests selecting `gl`, `pixman`, and `auto`; simulated GL-init failure test verifies fallback with diagnostic; software-render smoke test in GPU-less VM |
| FR-WM-004 | Unit/integration tests with mock or headless outputs: config matching, primary selection, auto placement, hotplug add/remove and window migration; manual check with two monitors |
| FR-WM-005 | Input tests (headless/winit + libinput unit fixtures) for keyboard layout settings and defaults, device hotplug, pointer/touchpad events |
| FR-WM-006, FR-WM-007 | Session integration tests: normal start spawns shell/XWayland; shell kill triggers restart after backoff; SIGTERM clean exit; greeter mode spawns `foxycat-dm greeter`, lacks shell/XWayland, propagates exit status 0/non-zero |
| FR-WM-009 | Protocol compliance tests with wayland client fixtures for each listed protocol; review of protocol globals |
| FR-WM-010 | xdg-shell integration tests: map/unmap, popup positioning/grabs/outside dismissal, fullscreen/maximize states, malformed client requests |
| FR-WM-011 | Decoration rendering tests/snapshots (theme token usage, title, buttons); xdg-decoration negotiation tests (server-side request/unset gets server-side mode; client-side request is honored with client-side mode and no compositor titlebar); XWayland decoration check; CSD-only client test (keeps its own decorations) |
| FR-WM-012 | Layer-shell tests: layer ordering, anchors/margins, exclusive-zone work area calculation, keyboard interactivity/focus rules, panel/background surfaces |
| FR-WM-013 | Integration test with an X11 test client: map, focus, move/resize, workspace, decoration, close; DISPLAY environment check in shell/app; clipboard smoke test; missing-XWayland startup path |
| FR-WM-014 | Security integration tests with a lock client: lock surfaces cover outputs, input goes only to lock surfaces, unlock only on request, output hotplug while locked, lock-client crash keeps session locked |
| FR-WM-015, FR-WM-016, FR-WM-017, FR-WM-018 | Window-management integration tests on test/nested backend: focus/raise/activation, transient stacking, move/resize/button actions, maximize/restore geometry, work-area bounds, min/max size hints, cascade placement, edge snapping/restore, modifier behavior |
| FR-WM-019, FR-WM-020 | Workspace and keybinding integration tests: dynamic invariants (trailing empty workspace, append/remove/renumber, active-empty transitions), event upserts, IPC switching, move-and-follow, MRU cycle, default and overridden keybindings (including `toggle_launcher`/`lock_session` and volume/brightness shell spawn commands), standalone XF86 media-key chord validation, disabled actions, conflict/invalid chord diagnostics, failed spawn diagnostic |
| FR-WM-021, FR-WM-022 | IPC end-to-end tests from `SPEC-COMMON-001` verification; client-crash/disconnect tests; invalid command tests; state/event consistency checks after faults |
| FR-WM-023 | Config fixture tests for all WM keys, defaults, and invalid values/fallback diagnostics |
| FR-WM-024 | Signal-triggered reload tests: keybindings and keyboard layout take effect live, renderer/output changes keep runtime values with diagnostic, invalid reload falls back with diagnostics, compositor survives all reload cases |
| FR-WM-025 | Screencopy protocol tests on headless/nested backend: buffer format/size/transform/scale announcements, captured pixel correctness (client + layer surfaces), multiple simultaneous/sequential frames, cancelled/destroyed/client-disconnect paths; portal screenshot integration test |
| FR-WM-026 | Nested integration tests with text-input and input-method client fixtures: globals advertised, focus enter/leave and enable/disable, preedit/commit/done delivery, keyboard grab with keybinding interception still active, input popup rendering/reposition below-or-above cursor rectangle without overlap/clamping/dismissal, input-method disconnect restoring normal key delivery |
| FR-WM-027 | WM state/integration tests with three or more toplevels: repeated held-Alt Tab presses cycle all candidates and wrap both directions, release commits with stable MRU, Escape restores original focus, minimized candidate restores, switcher event broadcast active/selected/inactive lifecycle, invalidation on workspace/focus/lock changes |
| FR-WM-028 | Wayland/XWayland integration tests: `zwp_linux_dmabuf_v1` global advertises version 4+ with default feedback naming a render-capable DRM device and renderer formats, dmabuf import reports success and renders, XWayland reports DRI3/Present enabled and GPU-backed Vulkan/GLX presentation works (Unity with Vulkan on reference hardware), and v3/no-dmabuf fallback keeps XWayland SHM clients and compositor startup healthy |
| NFR-WM-001 | PSS measurement of `foxycat-wm` at idle on Reference Hardware B |
| NFR-WM-002 | Dependency/license audit in CI; `foxycat-common` git dependencies pinned to exact rev/tag |

## Open questions

None. Window management model (floating stacking like macOS with edge snapping and Alt+Tab), dynamic workspaces, configurable keybindings via `[keybindings]`, and decoration policy option A (server-side decorations by default and when requested; client-side mode requests are honored; XWayland always server-side; CSD-only clients keep their own decorations) are resolved by FR-WM-011, FR-WM-017–FR-WM-020.

## References

- ADR-0002: Target Wayland only, with XWayland for X11 apps
- ADR-0003: Build the compositor and WM on Smithay
- ADR-0005: Use greetd as the display manager backend
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- `SPEC-DM-001`: Display Manager Greeter (FR-DM-020 primary-output layout, FR-DM-002/013 handoff)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (IPC v1, theme tokens, bundled icons, UI layer)
- Smithay documentation; wlr-layer-shell-unstable-v1; ext-session-lock-v1; xdg-shell; xdg-decoration-unstable-v1; XWayland; zwp_linux_dmabuf_v1; text-input-unstable-v3; input-method-unstable-v2
