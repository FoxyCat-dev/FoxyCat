---
spec: SPEC-PORTAL-001
title: Desktop Portals Backend
status: accepted
area: PORTAL
adrs: [ADR-0001, ADR-0004, ADR-0006, ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-PORTAL-001: Desktop Portals Backend

## Summary

This specification defines `foxycat-portal`, FoxyCat's own `xdg-desktop-portal` backend. It runs as an unprivileged, D-Bus-activatable user service that `xdg-desktop-portal` routes portal requests to, and provides FoxyCat-styled dialogs and desktop integration for sandboxed applications (Flatpak and similar). The v1 interface set is FileChooser, OpenURI, Settings, Access, Screenshot, and Notification.

## Motivation and goals

- Remove the need to rely on another desktop's portal backend (for example `xdg-desktop-portal-gtk`), keeping FoxyCat's visual identity and lightweight dependency set.
- Give sandboxed apps working file open/save dialogs, URL opening, appearance settings, permission/confirmation dialogs, screenshots, and notifications with FoxyCat UI (theme tokens, bundled icons, en/ja).
- Stay decoupled from the portal frontend: `xdg-desktop-portal` owns the public `org.freedesktop.portal.*` API and permissions; `foxycat-portal` implements the backend interfaces (`org.freedesktop.impl.portal.*`) behind it.
- Start small and robust: implement the most needed interfaces well, with a clean architecture for adding more later.

## Non-goals

- Reimplementing `xdg-desktop-portal` itself (the frontend) or its public `org.freedesktop.portal.*` D-Bus API.
- ScreenCast, RemoteDesktop, InputCapture, and GlobalShortcuts portals in v1 (they need PipeWire and compositor screencast/input-capture protocol support; planned for a later phase).
- Inhibit, DynamicLauncher, Email, Wallpaper, and other optional interfaces in v1 (deferred; Screenshot, Notification, and a minimal AppChooser compatibility backend for OpenURI routing are in v1 scope).
- Running as root or privileged helpers.
- Using Qt or GTK backends or libraries.
- A GUI settings editor for portal options (TOML only).

## Scenarios

- **S1 — File open:** A Flatpak application calls the FileChooser portal (`OpenFile`). `xdg-desktop-portal` routes the request to `foxycat-portal`, which shows a FoxyCat-styled file chooser window. The user selects one or more files and confirms; the backend returns their `file://` URIs to the frontend, which hands the permission-granted files to the sandboxed app.
- **S2 — File save:** An application calls `SaveFile` with a suggested name and directory. The chooser opens in that directory with the name prefilled; the user picks a target and confirms; the backend returns the target URI. A cancel returns the cancelled response without results.
- **S3 — URL open:** A sandboxed app asks to open `https://example.org` via OpenURI; the backend launches the user's default handler for the URI without a shell and returns success, or an error if no handler is available/unsupported scheme.
- **S4 — Appearance setting:** A sandboxed app queries `org.freedesktop.appearance` `color-scheme`/`accent-color` through the Settings portal; the backend reports FoxyCat's dark scheme and theme accent derived from `foxycat-theme`.
- **S5 — Access dialog:** A portal access request shows a FoxyCat-styled confirmation dialog with provided title/description/buttons; the user's choice is returned to the frontend.
- **S6 — No compositor:** A UI-dependent portal request arrives while no Wayland display is available; the backend returns a portal error response instead of hanging or crashing.
- **S7 — Concurrent dialogs:** Two grant requests arrive at once; both dialogs can be open simultaneously and resolve independently.
- **S8 — Software rendering:** On a GPU-less environment, portal dialogs render and operate with tiny-skia.
- **S9 — Screenshot:** A sandboxed app calls the Screenshot portal. An overlay appears on all outputs offering Area / Full Screen / Cancel. The user drags an area on one output or chooses Full Screen; the backend hides its overlay, captures the output through the compositor's screencopy protocol, crops/encodes the PNG into the screenshots directory, and returns its `file://` URI. Escape/Cancel returns cancelled.
- **S10 — Notification:** A sandboxed app calls the Notification portal `AddNotification(id, ...)`; `foxycat-portal` forwards title/body/icon to the desktop notification service (`foxycat-shell`), so a FoxyCat toast appears. A second call with the same `id` replaces the notification; `RemoveNotification(id)` closes it. If the desktop notification service is unavailable, the D-Bus call returns an error without crashing the backend.

## Requirements

### Functional requirements

- **FR-PORTAL-001 (MUST)** — Backend service and packaging: `foxycat-portal` MUST own D-Bus name `org.freedesktop.impl.portal.desktop.foxycat` and expose its backend interfaces at object path `/org/freedesktop/portal/desktop` (FileChooser, OpenURI, Settings, Access, Screenshot, Notification, and the minimal AppChooser compatibility interface from FR-PORTAL-007). It MUST be D-Bus-activatable (systemd user service with matching `BusName`), run as the unprivileged session user, and its packaging MUST install the xdg-desktop-portal descriptor (`foxycat.portal`, `DBusName=org.freedesktop.impl.portal.desktop.foxycat`, matching `Interfaces=...`, `UseIn=foxycat;`) and `foxycat-portals.conf` selecting `foxycat` as the preferred backend (with `XDG_CURRENT_DESKTOP=FoxyCat`).
- **FR-PORTAL-002 (MUST)** — Backend framework: for every supported interface, `foxycat-portal` MUST implement the corresponding `org.freedesktop.impl.portal.*` interface methods, signatures, property/version expectations, response codes (0 success, 1 cancelled, 2 error as defined by xdg-desktop-portal), and results dictionaries defined by the installed xdg-desktop-portal version. Requests MUST be handled asynchronously so concurrent calls are supported; malformed/unknown options or unsupported interface versions MUST return a portal error response and MUST NOT crash or block other requests.
- **FR-PORTAL-003 (MUST)** — UI hosting and lifecycle: UI elements (FileChooser Open/Save, Access dialogs, Screenshot selection overlays) MUST use iced + `foxycat-common` (`foxycat-ui` with layer-shell/overlay support, `foxycat-theme`, bundled icons). Dialog windows (FileChooser, Access) are normal Wayland xdg-shell toplevels requesting server-side decorations via xdg-decoration (`SPEC-WM-001` FR-WM-011) with `app_id = "foxycat-portal"`; Screenshot overlay surfaces use layer-shell overlay surfaces. Multiple requests/dialogs MUST be able to be active at the same time, each resolving its own request. If the Wayland session/display is unavailable or a window/surface cannot be created, UI-dependent requests MUST return the portal error response (2) with diagnostics; Settings, OpenURI, and Notification (when the notification service is available) MUST remain functional without a display.
- **FR-PORTAL-004 (MUST)** — FileChooser backend: `foxycat-portal` MUST implement the FileChooser backend interface for `OpenFile` and `SaveFile` per the xdg-desktop-portal backend specification, handling the standard options including `handle_token` (echoed per spec), `multiple` (OpenFile), `filters`, `current_folder` (optional), `current_name` (SaveFile/suggested name), and `modal` (best effort). Successful OpenFile MUST return selected files as `uris` (`file://` URIs, percent-encoded); SaveFile MUST return the chosen target URI in `uris` without creating or writing the file; cancellation MUST return response 1 with no `uris`.
- **FR-PORTAL-005 (MUST)** — FileChooser UI: the chooser MUST provide a FoxyCat-styled window with sidebar places (Home and XDG user directories; Trash is excluded from file selection and saving), breadcrumb/editable location (Ctrl+L), list view of folders/files with async directory loading, hidden-file toggle (Ctrl+H, initialized from config), filename entry on SaveFile prefilled from `current_name` (default `Untitled` or localizable equivalent), filter selector built from the `filters` option (with an "All files" option), multiple selection when `multiple=true`, replace confirmation if a SaveFile target already exists, and keyboard navigation (Enter confirm, Escape cancel, arrows/Home/End, Tab focus). The last confirmed directory MUST be remembered in the user's state file and used as the default start location when `current_folder` is not supplied. Listing/permission/deleted-file errors MUST show clear messages without crashing or losing the dialog.
- **FR-PORTAL-006 (MUST)** — FileChooser correctness and security: returned paths MUST be converted to properly percent-encoded `file://` URIs; only paths explicitly selected or entered by the user may be returned. Invalid or unusable `current_folder`/`current_name`/filter options MUST be handled gracefully (ignore bad filter entries, fall back to the remembered/home directory) without crashing. SaveFile MUST NOT create/modify files on disk itself; the chooser MUST NOT read file contents or follow symlinked directories into cycles during listing; no shell or command interpolation is involved.
- **FR-PORTAL-007 (MUST)** — OpenURI backend: `foxycat-portal` MUST implement the OpenURI backend interface's `OpenURI` method. Supported URI schemes are `http`, `https`, `mailto`, and `file` (local files opened with the default application); requests launch through XDG default-application association/handler lookup (for example `xdg-open` or equivalent XDG MIME/desktop lookup) without shell interpolation, asynchronously. Success returns response 0; unsupported schemes, malformed URIs, missing handlers, or launch failures return response 2 with a diagnostic and never crash the service. To keep public OpenURI routed to FoxyCat on xdg-desktop-portal frontends that resolve OpenURI through their AppChooser backend, `foxycat-portal` MUST also expose a minimal `org.freedesktop.impl.portal.AppChooser` backend: `ChooseApplication` validates its handle/app id/choices/options, selects the offered application matching `last_choice` when present or otherwise the first valid offered application, and returns response 0 with `choice` (and `activation_token` when supplied) in results, or response 1 when no valid choices are offered; `UpdateChoices` is accepted without error. This compatibility backend needs no display and returns response 2 for invalid inputs.
- **FR-PORTAL-008 (MUST)** — Settings backend: `foxycat-portal` MUST implement the read-only Settings backend interface (`Read`, `ReadAll`, and the interface's version property) for the `org.freedesktop.appearance` namespace:
  - `color-scheme` = `1` (prefer dark; FoxyCat's default theme is dark);
  - `accent-color` = the default theme's `primary` color converted to the spec's `(ddd)` RGB/double tuple (fluorescent orange) — and optionally `secondary` under a FoxyCat namespace (`org.foxycat.theme`) if added;
  - `contrast` = `0` (no high-contrast preference) unless a future spec says otherwise.
  Unknown namespaces/keys MUST return the standard D-Bus error; `ReadAll` returns the supported keys for the namespace. Values MUST reflect `foxycat-theme` tokens (default theme) at call time.
- **FR-PORTAL-009 (MUST)** — Access backend: `foxycat-portal` MUST implement the Access backend interface's `AccessDialog` method: show a FoxyCat-styled dialog with the provided title, description, and button labels/options from the request (falling back to localized defaults for missing labels), support long descriptions with scrolling, and return the selected choice using the portal's response/result format. Escape/close MUST map to the deny/cancel result; keyboard focus and Tab/Enter/Space must operate the dialog; concurrent AccessDialog requests MUST each get their own window.
- **FR-PORTAL-010 (MUST)** — Localization: all portal UI strings MUST come from localizable catalogs with English (`en`) and Japanese (`ja`) catalogs; locale resolution and fallback follow `SPEC-DM-001` FR-DM-018. Dates/sizes in the file chooser are locale-formatted; strings supplied by the requesting app (titles, descriptions, filter names, current names) are displayed verbatim; standard XDG directory display names follow the locale where available.
- **FR-PORTAL-011 (MUST)** — Configuration and state: `portal.toml` MUST load through `foxycat-config` per `SPEC-CFG-001` with at least `[file_chooser] show_hidden` (bool, default false) and `[screenshot] save_directory` (optional absolute path; default as in FR-PORTAL-014). State (at least the last file-chooser directory) MUST be stored as TOML in `$XDG_STATE_HOME/foxycat-portal/state.toml` (default `~/.local/state/foxycat-portal/state.toml`), written atomically after a successful operation, and missing/corrupt state MUST fall back to defaults without crashing. Config errors follow `SPEC-CFG-001` fallback/diagnostics.
- **FR-PORTAL-012 (MUST)** — Security and resilience: the service MUST run unprivileged, validate all D-Bus inputs and sizes, never pass URIs/paths/filenames through a shell, never write outside its own config/state/requested dialog behavior (SaveFile does not write files; screenshots are written only to the screenshot save directory), never log file contents, screenshot pixels, or unrelated dialog data, and keep serving other requests if one client disconnects or one request fails. If the session bus connection is lost, the process MUST exit cleanly so activation can restart it.
- **FR-PORTAL-013 (MUST)** — Screenshot backend and UI: `foxycat-portal` MUST implement the Screenshot backend interface (`org.freedesktop.impl.portal.Screenshot`, `Screenshot` method with standard options such as `handle_token`/`modal`). On request it MUST show an interactive overlay through `foxycat-ui` layer-shell surfaces (overlay layer, keyboard interactivity exclusive, on all connected outputs, theme tokens/icons, en/ja): choices for **Select Area**, **Full Screen**, and **Cancel** (Escape/Cancel returns cancelled response 1). Full Screen captures the output under the pointer at activation (primary output when no pointer output is known); Select Area lets the user drag a rectangle bounded to one output (clamped to that output; zero-size selection is cancelled). Before capture the backend MUST remove/hide its own overlay so it is not included in the image. It MUST capture using the compositor's `zwlr_screencopy_manager_v1` (`wlr-screencopy-unstable-v1`, `SPEC-WM-001` FR-WM-025) as a Wayland client, crop the selected logical region accounting for output scale/rotation, encode PNG (via a permissively licensed encoder), save to the configured screenshot directory, and return the file's `file://` URI in the result `uri`. Capture/encode/save failures MUST return response 2 with diagnostics and never crash the service or leak partial files.
- **FR-PORTAL-014 (MUST)** — Screenshot storage and configuration: screenshots MUST be saved as PNG files into `[screenshot] save_directory` from `portal.toml` (default `$XDG_PICTURES_DIR/Screenshots`, falling back to `$HOME/Pictures/Screenshots`), creating the directory if missing. File names MUST be unique and readable, with a timestamp-based default such as `Screenshot_YYYY-MM-DD_HH-MM-SS.png` (local time) and a numeric suffix on collision, written atomically (temporary file + rename). The saved location MUST NOT be overwritten silently; I/O/permission errors return response 2 and leave no partial file. The `save_directory` value MUST be an absolute path; invalid values follow `SPEC-CFG-001` fallback/diagnostics.
- **FR-PORTAL-015 (MUST)** — Notification backend: `foxycat-portal` MUST implement the Notification backend interface (`org.freedesktop.impl.portal.Notification`: `AddNotification(id, notification)` and `RemoveNotification(id)` per xdg-desktop-portal). It MUST map notifications to the desktop notification service `org.freedesktop.Notifications` provided by `foxycat-shell` (`SPEC-SHELL-001` FR-SHELL-010): title → summary, body → body, priority → mapped where supported (default normal), themed icon names → app/notification icon where available; strings are shown verbatim. Notifications with the same portal `id` MUST replace the previous desktop notification (via `replaces_id` or closing then sending); `RemoveNotification(id)` MUST close the desktop notification if still active and forget the mapping; unknown IDs are a no-op success. Optional portal fields not supported by v1 (buttons/actions, default-action, raw image icons, categories) MUST be ignored gracefully. If `org.freedesktop.Notifications` is unavailable or the call fails, the D-Bus method MUST return/raise an error without crashing the backend, and other requests MUST continue. Mappings are in-memory only (nothing persisted).

### Non-functional requirements

- **NFR-PORTAL-001 (MUST)** — `foxycat-portal` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies (for example zbus for D-Bus); shared crates from `foxycat-common` are consumed via pinned git revisions/tags (FR-COMMON-023). No `xdg-desktop-portal-gtk` runtime dependency is planned.
- **NFR-PORTAL-002 (MUST)** — Portal dialogs MUST work with the tiny-skia software-rendering path via `foxycat-ui` on systems without GPU acceleration; lack of GPU support MUST NOT prevent FileChooser/Access dialogs from rendering or operating.
- **NFR-PORTAL-003 (SHOULD)** — On Reference Hardware B, the idle `foxycat-portal` service (no dialogs open) SHOULD use at most 40 MiB PSS and remain activated on demand; opening and using a file-chooser dialog SHOULD stay responsive (listing of a 10,000-entry directory navigable within 1.5 seconds).

## Design details

### Architecture and routing

```text
sandboxed app
  │ org.freedesktop.portal.* (public API, permissions, handle tokens)
  ▼
xdg-desktop-portal (frontend service, user session)
  │ org.freedesktop.impl.portal.* (backend interface, session bus)
  ▼
foxycat-portal (D-Bus activatable user service; bus name
                org.freedesktop.impl.portal.desktop.foxycat)
  ├── FileChooser  ── iced file chooser window(s) (foxycat-ui/theme/icons)
  ├── OpenURI      ── XDG default-handler launch (no shell)
  ├── AppChooser   ── minimal compatibility backend for frontend OpenURI routing
  ├── Settings     ── read-only org.freedesktop.appearance values from theme tokens
  ├── Access       ── iced confirmation dialog(s)
  ├── Screenshot   ── layer-shell overlay + zwlr_screencopy capture + PNG save
  ├── Notification ── forwards to org.freedesktop.Notifications (foxycat-shell)
  └── Config/state ── portal.toml (foxycat-config), state.toml (XDG_STATE_HOME)
```

- Backend interface names implemented in v1: `org.freedesktop.impl.portal.FileChooser`, `org.freedesktop.impl.portal.OpenURI`, `org.freedesktop.impl.portal.AppChooser` (minimal compatibility, FR-PORTAL-007), `org.freedesktop.impl.portal.Settings`, `org.freedesktop.impl.portal.Access`, `org.freedesktop.impl.portal.Screenshot`, `org.freedesktop.impl.portal.Notification`.
- Portal descriptor installed by packaging (illustrative):
  ```ini
  # /usr/share/xdg-desktop-portal/portals/foxycat.portal
  [portal]
  DBusName=org.freedesktop.impl.portal.desktop.foxycat
  Interfaces=org.freedesktop.impl.portal.FileChooser;org.freedesktop.impl.portal.OpenURI;org.freedesktop.impl.portal.AppChooser;org.freedesktop.impl.portal.Settings;org.freedesktop.impl.portal.Access;org.freedesktop.impl.portal.Screenshot;org.freedesktop.impl.portal.Notification;
  UseIn=foxycat;
  ```
  plus `foxycat-portals.conf` with `[preferred] default=foxycat` (exact paths follow xdg-desktop-portal documentation). The session sets `XDG_CURRENT_DESKTOP=FoxyCat` (`SPEC-SYS-001` FR-SYS-003).
- D-Bus activation via a systemd user unit (for example `foxycat-portal.service` with `BusName` and `ExecStart=/usr/libexec/foxycat-portal`), installed by packaging. The process exits cleanly on session bus loss.

### FileChooser behavior details

- Dialog layout: sidebar places + breadcrumb/path entry, toolbar/controls, file list with name/size/modified columns, filename entry (Save) or selection summary (Open), filter dropdown, Cancel/Confirm buttons. Icons resolved via system icon theme with bundled fallbacks (folder/file/places); hidden toggle Ctrl+H; virtualized listing for large directories.
- `filters` option: list of `(name, patterns)` where patterns are glob patterns per the portal spec; invalid patterns are skipped with a diagnostic; display "All files" plus each named filter; filter matching applies to file names (folders remain navigable).
- `current_folder`: portal option naming a directory (as byte/URI/path per portal spec) — if valid and readable, start there; otherwise start at remembered last directory, else Home. `current_name`: prefilled in Save's filename entry; directories not allowed as Save target (confirm selects a name inside the current folder; entering an existing directory navigates into it).
- OpenFile `multiple=true`: multi-select with Ctrl/Shift+click and Ctrl+A; `multiple=false`: single selection. Confirm is disabled when nothing (Open) or empty filename (Save) is selected/entered. SaveFile with an existing target name shows a replace confirmation before returning.
- Returned results: `uris` as `Vec<String>` of percent-encoded `file://` URIs; paths are converted with RFC 3986 percent-encoding; no `choices` or extra results are fabricated beyond spec.
- State: after a successful Open/Save, store the chosen file's parent directory in `state.toml` (atomic write). Cancelled/errored dialogs do not change state.

### Settings and Access details

- Settings `Read` returns the variant value for `(namespace, key)`; `ReadAll(namespace)` returns `a{sv}` of all keys; `org.freedesktop.appearance` keys are `color-scheme` (u32 1), `accent-color` (`(ddd)` from theme `primary`), `contrast` (u32 0). Red-green-blue components are `u8 / 255.0`.
- AccessDialog shows title/description and buttons from options/labels per portal spec; the "grant"/"deny" choices map to the standard response values and results defined by the backend interface; Escape maps to deny/cancel. All dialogs are themed, localized, and keyboard-operable.

### Screenshot details

- **Overlay UI:** On a Screenshot request the portal connects to the Wayland session and creates overlay layer-shell surfaces on all outputs via `foxycat-ui` (overlay layer, keyboard interactivity exclusive, anchors covering each output). The overlay shows a compact FoxyCat-styled chooser (Select Area / Full Screen / Cancel) plus a dimmed backdrop; pointer events select the output/area. Escape or Cancel returns response 1.
- **Area selection:** Pointer press+drag defines a rectangle on a single output, clamped to that output's logical bounds; releasing with zero width/height cancels the selection (returns to chooser or cancelled). Selection coordinates are recorded in logical output space together with the output's scale/transform.
- **Capture:** After hiding/destroying the overlay surfaces, the portal uses `zwlr_screencopy_manager_v1`/`zwlr_screencopy_frame_v1` (from `foxycat-wm`, FR-WM-025) to copy the target output frame. The portal requests its preferred shm format (ARGB8888), waits for buffer format/size/transform events, copies the frame, then crops the selected rectangle (or full frame) mapped from logical coordinates to buffer pixels (honoring scale and rotation). Capture protocol failures/cancellations return response 2 with diagnostics.
- **Encode/save:** Encode the cropped image as PNG and write atomically to `[screenshot] save_directory` (default `$XDG_PICTURES_DIR/Screenshots`, fallback `~/Pictures/Screenshots`), creating the directory if missing. Filename: `Screenshot_YYYY-MM-DD_HH-MM-SS.png` in local time, numeric suffix `_1`, `_2`, ... on collision (never overwrite). Return the file's `file://` URI in the portal result `uri`.
- **Output choice for Full Screen:** The output under the pointer when the request overlay receives input; if unknown, the primary output from WM state/output metadata via `foxycat-ui`.
- Dependencies: Wayland client + `foxycat-ui` layer-shell/output support (already in `SPEC-COMMON-001`), `wlr-screencopy-unstable-v1` implemented by the compositor, and a permissively licensed PNG encoder.

### Notification details

- `AddNotification(id, notification)` extracts:

  | Portal field | Mapping |
  | --- | --- |
  | `title` | desktop notification summary (verbatim) |
  | `body` | desktop notification body (verbatim, plain text) |
  | `priority` | mapped to `low`/`normal`/`critical` where supported; default normal (shell v1 ignores urgency) |
  | `icon` | themed icon name passed as notification icon when a string name is available; raw image/icon serializations ignored |

  Unsupported fields (`buttons`, `default-action`, `default-action-target`, `category`, markup variants) are ignored gracefully (no actions in `foxycat-shell` v1).
- The portal `id` is mapped to the desktop notification ID returned by `org.freedesktop.Notifications.Notify` (app name `"FoxyCat"` or available app name, default timeout `-1`). Re-adding the same `id` closes/replaces the previous notification; `RemoveNotification(id)` calls `CloseNotification` for the mapped ID and removes the mapping; unknown IDs are no-op success.
- All notification D-Bus calls happen asynchronously from the portal service; failure/unavailability of the desktop notification service returns an error for that call and leaves the backend running.
- Security: notification strings are passed as D-Bus arguments (never shell); no notification content is logged beyond generic diagnostics; mappings are in-memory only.

### Configuration and state

```toml
# /etc/foxycat/portal.toml or ~/.config/foxycat/portal.toml
[file_chooser]
show_hidden = false

[screenshot]
# save_directory = "/home/alice/Pictures/Screenshots"  # optional; absolute path
```

```toml
# $XDG_STATE_HOME/foxycat-portal/state.toml (default ~/.local/state/foxycat-portal/state.toml)
last_file_chooser_dir = "/home/alice/Documents"
```

- State is not configuration (no layering/merging); missing/corrupt state is ignored with diagnostics and defaults apply.
- Additional keys are added only when their portals enter scope via a spec update.

### Future portal interfaces

- **ScreenCast / RemoteDesktop / InputCapture:** require PipeWire, compositor screencast/input-capture protocols, and parent-window/PipeWire stream handling; deferred to a later phase (with corresponding `SPEC-WM` amendments).
- **Inhibit, full AppChooser UI, DynamicLauncher, GlobalShortcuts:** optional; deferred for now (Inhibit and a full application-selection AppChooser dialog are candidates for a later spec update).

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-PORTAL-001 | Packaging/activation tests with a user D-Bus session/systemd user instance: name ownership, object path, unit/file installation, `.portal` + `foxycat-portals.conf` parsing by xdg-desktop-portal, `XDG_CURRENT_DESKTOP=FoxyCat` routing |
| FR-PORTAL-002 | D-Bus tests with `dbus-run-session` against a mock frontend and real `xdg-desktop-portal` where possible: method signatures/results/response codes, concurrent requests, bad options, version mismatch error paths |
| FR-PORTAL-003 | UI/display tests: dialogs are app_id `foxycat-portal` toplevels with SSD negotiation; concurrent dialogs; no-Wayland error responses; OpenURI/Settings still work without display |
| FR-PORTAL-004, FR-PORTAL-006 | FileChooser method tests: options (`multiple`, `filters`, `current_folder`, `current_name`, `handle_token`, `modal`), success/cancel/error response codes and `uris`, percent-encoding, invalid options graceful fallback, SaveFile writes nothing, symlink/loop safety |
| FR-PORTAL-005 | FileChooser UI tests: sidebar places, breadcrumb/path entry, hidden toggle, async large-dir listing, filters dropdown and matching, Save filename entry/replace confirmation, multiple selection, keyboard flow, state remembering, error states |
| FR-PORTAL-007 | OpenURI tests with controlled default-handler environment: supported schemes launch via handler without shell interpolation, unsupported/malformed/missing-handler return error 2, async/no crash; AppChooser validation/selection tests and real `xdg-desktop-portal` routing through the AppChooser compatibility backend |
| FR-PORTAL-008 | Settings tests: Read/ReadAll for appearance keys and values derived from theme tokens, unknown namespace/key errors, version property consistency |
| FR-PORTAL-009 | AccessDialog tests: title/description/button labels and defaults, response mapping, Escape deny/cancel, long-text scroll, concurrent dialogs, keyboard operation |
| FR-PORTAL-010 | Locale tests (`en`, `ja`, `ja_JP.UTF-8`, `C`): UI strings, dates/sizes, verbatim app-provided strings and file names |
| FR-PORTAL-011 | Config/state tests: defaults, show_hidden, invalid config fallback/diagnostics, atomic state writes, corrupt/missing state recovery |
| FR-PORTAL-012 | Review/security tests: malformed D-Bus inputs, shell-metacharacter URIs/paths treated literally, SaveFile no writes, no contents/pixels in logs, one failing request leaves others alive, bus loss exit |
| FR-PORTAL-013 | Screenshot integration tests on headless/seat compositor: overlay surfaces on all outputs, Area drag/Full Screen/Cancel/Escape paths, overlay hidden before capture, `zwlr_screencopy` capture + scale/rotation crop, PNG result `uri`, failures return response 2 without partial files |
| FR-PORTAL-014 | Screenshot storage tests: default/save_directory config (valid/invalid), directory creation, timestamp filename + collision suffix, atomic write/no overwrite, I/O error path |
| FR-PORTAL-015 | Notification backend tests against mock/real `org.freedesktop.Notifications`: title/body/icon/priority mapping, same-id replacement, RemoveNotification close/no-op unknown, unsupported fields ignored, service-unavailable error without crash, in-memory only |
| NFR-PORTAL-001 | Dependency/license audit (no Qt/GTK, no portal-gtk dep); pinned foxycat-common git deps check |
| NFR-PORTAL-002 | tiny-skia-only build + GPU-less smoke test of FileChooser and Access dialogs |
| NFR-PORTAL-003 | PSS measurement of idle service and file-chooser responsiveness benchmarks on Reference Hardware B |

## Open questions

None. v1 interface set resolved by maintainer: FileChooser, OpenURI, Settings, Access, **Screenshot**, and **Notification**, plus the minimal AppChooser compatibility backend required for OpenURI routing on current xdg-desktop-portal frontends. Inhibit, a full AppChooser dialog, DynamicLauncher, GlobalShortcuts, and ScreenCast/RemoteDesktop/InputCapture are deferred to later phases.

## References

- ADR-0001: Implement FoxyCat in Rust on Linux system components
- ADR-0004: Use iced as the GUI toolkit
- ADR-0006: License FoxyCat under MIT
- ADR-0007: Use TOML for configuration
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals (FR-SYS-003 `XDG_CURRENT_DESKTOP=FoxyCat`, FR-SYS-010 own portal backend)
- `SPEC-DM-001`: Display Manager Greeter (FR-DM-018 localization)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (theme tokens, bundled icons, foxycat-ui, renderer features)
- `SPEC-WM-001`: Wayland Compositor and Window Manager (toplevels, server-side decorations)
- `SPEC-SHELL-001`: Desktop Shell (notifications, for future Notification portal)
- xdg-desktop-portal documentation and backend interfaces (`org.freedesktop.impl.portal.*`), `foxycat.portal`, `portals.conf`; Desktop Notifications and Icon Theme specs as applicable
