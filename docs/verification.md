# FoxyCat Verification and Measurements

This document records the verification procedure and results for the FoxyCat
v1 components (`SPEC-SYS-001` and component specifications). It covers the
measurement procedure referenced by `NFR-SYS-002`/`NFR-SYS-003` and the
per-component lightweight targets.

> **Scope of this run:** measurements below were taken on **Reference
> Hardware A** using the nested winit compositor with release binaries
> (default tiny-skia CPU UI renderer). Reference Hardware B (2 GB RAM,
> early-2010s integrated GPU) and real-seat DRM/udev/PAM/physical-input
> checks remain manual release QA; this environment never runs the udev/DRM
> backend against the live desktop seat.

## Environment

- **Date:** 2026-12-30
- **Host:** CachyOS Linux x86_64, 4 logical CPUs, 7.8 GiB RAM
- **Display stack:** KDE Plasma Wayland host, nested `foxycat-wm --winit`
  (Wayland or X11 host backend depending on the input-injection test)
- **GPU:** Intel HD Graphics 520 (Mesa 26.3.3) for nested compositor GL;
  FoxyCat UI components used their default tiny-skia software path
- **Build profile:** release for all FoxyCat binaries; private
  `XDG_RUNTIME_DIR`, private `dbus-daemon --session`, isolated
  config/state/cache/data/home directories. No host session or system config
  was modified.

## Procedure

- **Session memory/startup:** start `foxycat-wm --winit` in a private runtime
  with a private D-Bus session and release `foxycat-shell`; wait for the IPC
  snapshot and shell D-Bus names (`org.foxycat.Shell1`,
  `org.freedesktop.Notifications`); sample PSS from
  `/proc/<pid>/smaps_rollup` (`Pss:` line) six times at 0.5 s intervals after a
  3 s settle period and report the median. Startup timestamps are taken from
  process spawn/log milestones and D-Bus/IPC readiness.
- **Greeter login startup:** private mock greetd socket + real
  `foxycat-wm --greeter --winit` + release `foxycat-dm greeter` under X11
  XTEST; after mock authentication success and `start_session`, launch the
  normal session (separate private runtime for the session compositor, as in
  a real greetd user transition), and measure authentication success until
  the compositor snapshot is ready, the shell owns `org.foxycat.Shell1`, and
  the normal session window has rendered non-empty content.
- **IPC scale:** map 100 X11 toplevels across 10 dynamic workspaces through
  the nested compositor's XWayland, measure the IPC snapshot frame size, and
  measure 250 `activate_workspace` request/response round trips (invalid id
  error path) from a separate IPC client.
- **Apps:** launch release `foxycat-terminal` and `foxycat-files` inside the
  nested session and sample PSS/CPU from `/proc`. Measure a 10,000-entry
  directory listing readiness and quiet time, a 200,000-line `seq` output
  stream through the terminal, and portal idle/dialog PSS and response.
- **Visual/interaction:** drive the nested X11 winit window with XTEST and
  capture PNG frames for desktop/launcher/terminal/files/notification/portal
  dialogs/settings/session menu/logout confirmation/lock states.
- **Nested integration smoke tests:** `integration/nested-greeter.py` and
  `integration/nested-session.sh` (release profile, private runtime/bus).
- **xdg-decoration:** launched Chrome with a temporary profile inside the
  nested compositor and checked the negotiation log, captured frame, CSD
  geometry alignment, and XTEST click on the painted close button; checked an
  iced/FoxyCat client (`foxycat-terminal`) still negotiates server-side
  decorations; verified a localized Japanese server-side titlebar renders via
  CJK fallback fonts.
- **Real Wayland IME:** ran a disposable nested session (X11 winit window +
  XTEST keyboard/pointer) with isolated `GSETTINGS_SCHEMA_DIR`, real fcitx5
  configured with `mozc`, and release `foxycat-terminal`; verified native
  input-method-v2 initialization, keyboard switching, candidate popup
  rendering, and UTF-8 commit into the terminal PTY.

## Results

### Nested smoke and login flow

| Check | Result |
| --- | --- |
| Nested greeter smoke (`FR-SYS-001`, `FR-SYS-004`, `FR-DM-001`, `FR-DM-009..014`, `FR-WM-007`) | `NESTED GREETER LOGIN SMOKE PASS` |
| Nested session smoke (`FR-SYS-002/003/005/010`, `FR-PORTAL-001`; env, shell/notification/control names, portal frontend routing, first-party app toplevels, XWayland toplevel, clean shutdown) | `NESTED SESSION SMOKE PASS` |
| Mock greetd auth success → usable normal desktop (`NFR-SYS-003` proxy) | **633.5 ms** (`start_session` → usable 633.1 ms; window rendered 271.8 ms; WM IPC ready 225.0 ms after session spawn) |

### Memory and IPC (nested, release)

| Metric | Measured | Target |
| --- | ---: | ---: |
| Idle `foxycat-wm` PSS | **63.76 MiB** | ≤150 MiB on Reference B (`NFR-WM-001`) |
| Idle `foxycat-shell` PSS | **26.06 MiB** | ≤150 MiB on Reference B (`NFR-SHELL-003`) |
| Idle combined PSS | **89.82 MiB** | ≤300 MiB on Reference B (`NFR-SYS-002`) |
| Loaded PSS with 100 toplevels (wm/shell) | 69.09 / 26.35 MiB | — |
| IPC snapshot with 100 toplevels / 10 workspaces | 7,519 bytes | — |
| IPC round-trip (`activate_workspace` invalid id), 250 samples | median 0.117 ms, p95 0.548 ms, max 5.796 ms | — |
| Build/map 100 X11 toplevels across 10 workspaces | 0.46 s | — |

A second run measured combined idle PSS of 100.71 MiB (wm 63.29 + shell
37.42), within the same target; values vary with the generated background and
shell surface state.

A follow-up release nested run (2026-12-30) with the desktop icons, auto-hiding
dock, panel status workers, and private mock services measured idle
`foxycat-shell` PSS **27.10 MiB** and `foxycat-wm` **59.92 MiB** (combined
**87.02 MiB**), still well within the Reference B budgets.

### App and portal measurements (nested, release)

| Metric | Measured | Target |
| --- | ---: | ---: |
| `foxycat-terminal` launch → window mapped | 0.022 s | interactive prompt ≤1 s on Reference B (`NFR-TERM-003`; prompt itself not separately timed) |
| `foxycat-terminal` idle PSS | **13.60 MiB** | ≤80 MiB on Reference B (`NFR-TERM-003`) |
| `foxycat-terminal` `seq 1 200000`: shell child done / terminal CPU / quiet | 0.129 s / 0.17 s / 0.653 s | stays responsive on Reference B |
| `foxycat-terminal` PSS after 200k output | 33.38 MiB | ≤80 MiB |
| `foxycat-files` 10,000-entry directory: listing/title ready | **0.106 s** (pre-fix 4.37 s) | navigable ≤1.5 s on Reference B (`NFR-FILES-003`) |
| `foxycat-files` 10k listing: quiet time / idle PSS | 0.661 s / **20.16 MiB** | ≤100 MiB PSS on Reference B |
| `foxycat-portal` idle PSS | **5.44 MiB** | ≤40 MiB on Reference B (`NFR-PORTAL-003`) |
| `foxycat-portal` FileChooser dialog opened on 10k dir: map / dialog PSS / quiet | 0.022 s / 19.00 MiB / 0.726 s | responsive; ≤1.5 s on Reference B |
| `foxycat-portal` FileChooser `Request.Close` | returns response 1 (cancelled), dialog removed | required behavior |

### IME / text input (FR-WM-026, FR-TERM-017)

- **Compositor (`FR-WM-026`):** nested release compositor with C text-input and
  input-method client fixtures advertised `zwp_text_input_manager_v3` and
  `zwp_input_method_manager_v2`; verified focus enter/leave and
  enable/disable, surrounding-text/content-type/text-change-cause forwarding,
  preedit/commit/delete/done delivery, keyboard grab key delivery, compositor
  `Super+Space` keybinding interception while the input method held the grab,
  input-method popup creation and rendering at the text-input cursor rectangle
  (magenta popup pixels 11,520 for a 160×72 buffer at cursor rectangle
  120,80,2,24), popup repositioning after cursor update to 220,150,2,24,
  deactivate/re-enable popup dismissal/recreation, and normal client `KEY:`
  delivery restored after input-method disconnect.
- **Real fcitx5-mozc nested check (`FR-WM-026`, `FR-TERM-017`):** after
  advertising `zwp_virtual_keyboard_manager_v1`, real fcitx5 logged
  `Using Wayland native input method protocol: 1` (previously `0`, which
  prevented input-method-v2 init because fcitx5 also requires the virtual
  keyboard manager). With `foxycat-terminal` focused, Ctrl+Space switched
  `keyboard-jp` → `mozc`; typing `nihongo` rendered the Mozc candidate popup
  (`日本語`, `日本語と英語`, ...); Space + Enter committed `日本語`
  (`e6 97 a5 e6 9c ac e8 aa 9e 0a`) into a `cat > file` PTY. This validates a
  real IME against the compositor and terminal in the nested session; physical
  seat composition/popup placement remains manual release QA.
- **Terminal (`FR-TERM-017`):** nested release `foxycat-terminal` with a mock
  input method enabled Wayland text input (`Purpose::Terminal` requested via
  the iced UI API), displayed composing preedit `にほ` in the iced preedit
  overlay at the active pane cursor, committed `日本` as UTF-8 into the PTY
  (verified through a `stty -icanon` reader), and created the input-method
  popup above the terminal. Unit tests cover preedit open/preedit/commit/close
  clear transitions, wrong-window filtering, unfocus clearing, and cursor
  rectangle geometry across pane layout offsets below the tab bar.
- **Known dependency caveat:** `iced_exwlshell`/`exwlshellev` 0.21.4 forwards
  `zwp_text_input_v3.set_content_type` purpose as `Normal` (0) instead of
  `Terminal` (13) because `exwlshellev::set_ime_purpose` updates the unused
  legacy `text_input` field rather than `text_inputs`. FoxyCat still requests
  `Purpose::Terminal` through the iced API; preedit, commit, cursor rectangle,
  and keyboard grab work. Recheck on a future iced_exwlshell/exwlshellev
  update.

### Visual/interaction state coverage (nested X11 + XTEST, PNG capture)

All 18 scripted states rendered and the flow completed (`VISUAL VERIFY PASS`):
desktop wallpaper + panel (workspaces, focused title, clock, session button),
launcher (open, filtered search, launch), terminal (render, command input, two
tabs, one tab), file manager, notification toast, portal Screenshot overlay,
FileChooser dialog, Access dialog, session menu, settings-selected session
menu, settings window (Shell/Input & Keybindings/About), logout confirmation,
focused cancel confirmation, and lock screen.

### HIG-aligned shell and WM UI pass

- **Shell (`foxycat-shell#14`):** compact menu-bar-style panel height derived
  from theme tokens (34px minimum), HIG desktop icon layout, grouped
  session/power menu rows/separators with destructive confirmation styling,
  HIG quick-panel/lock/notification styling, and embedded icons via the shared
  bundled asset set. The floating rounded Dock, session menu, and quick panels
  draw over opaque backdrop crops sampled from the desktop background behind
  each layer-shell surface so the CPU tiny-skia/softbuffer XRGB8888 path shows
  rounded corners without black transparent corners or square outer panels.
  Nested X11/XTEST capture verified the rounded Dock reveal, rounded session
  menu and Wi-Fi quick panel blending into the wallpaper, and desktop states.
- **Settings window (`foxycat-shell#14`):** localized short title
  `Settings`/`設定`, macOS-style sidebar (Shell / Input & Keybindings /
  About), grouped scrollable cards with the Shell card shrink-to-content
  height, segmented panel-position control, fixed footer Cancel/Save actions,
  app name in About, and sidebar tab switching verified across all three
  sections via nested screenshots.
- **WM (`foxycat-wm#22`):** server-side decorations use leading macOS-HIG
  traffic-light circular Close/Minimize/Maximize controls (error/warning/
  success tokens with bundled symbolic glyphs), centered title with CJK
  fallback, muted inactive controls that brighten on hover, and active state
  propagated on focus changes. Nested visual checks confirmed active colored
  traffic lights and the centered `設定` title on the settings window.
- **Checks:** shell and WM both passed `cargo fmt --all -- --check`,
  `cargo clippy --all-targets -- -D warnings`, `cargo test`, and
  `cargo build --release`; nested X11 visual checks used disposable
  runtime/bus/config/home with no host session changes.

### xdg-decoration compatibility

| Client | Requested/negotiated | Result |
| --- | --- | --- |
| Chrome (Wayland, temporary profile; fresh empty config with compiled `90_foxycat.gschema.override`) | `ClientSide` request honored → `ClientSide`; GSettings default `icon:minimize,maximize,close` | Single integrated Chrome frame with minimize/maximize/close (no FoxyCat titlebar/double titlebar). Chrome's CSD surface (1050×680 with 16/10 shadow margins and visible geometry 1018×638) now renders and hit-tests with the visible window rect aligned; clicking the painted close-button center closes Chrome. Explicit user dconf/GSettings values keep precedence via the schema override. |
| iced/FoxyCat clients (terminal/files/portal/shell/settings) | `ServerSide` | FoxyCat theme-token titlebar with HIG leading traffic-light Close/Minimize/Maximize controls and centered title renders; localized Japanese titles such as `設定` render via per-glyph CJK fallback fonts (no tofu). |
| XWayland clients | always `ServerSide` | FoxyCat titlebar renders. |

Bugs found and fixed during this verification:

- `foxycat-wm#17` / `FoxyCat#28`: honor client-side `xdg-decoration`
  requests (fixes Chrome double titlebar).
- `foxycat-files#7`: cache system icon lookup per MIME while listing a
  directory (10k-entry listing 4.37 s → 0.106 s).
- `foxycat-portal#11`: run Screenshot overlay and FileChooser/Access dialogs
  in one shared `iced_exwlshell` runtime (fixes a panic when both UI kinds are
  used in one portal process).
- `foxycat-shell#12` / `FoxyCat#30`: install
  `90_foxycat.gschema.override` (`FR-SHELL-021`) defaulting GTK/Chrome CSD
  button layout to `icon:minimize,maximize,close` for fresh environments, with
  isolated schema compile/query tests and explicit user-value precedence.
- `foxycat-wm#18` / `FoxyCat#32`: add `zwp_text_input_manager_v3` and
  `zwp_input_method_manager_v2` support with focus-following text input,
  input-method keyboard grabs, and input-method popup tracking/reposition/
  dismissal (`FR-WM-026`).
- `foxycat-wm#20` / `FoxyCat#37`: add per-glyph CJK fallback fonts for
  server-side titlebars (fixes Japanese tofu), respect CSD `xdg_surface`
  geometry offsets and full surface bounds so Chrome shadow margins render
  around the visible window with aligned hit-testing/close button, and
  advertise `zwp_virtual_keyboard_manager_v1` so real fcitx5 initializes
  native input-method-v2 and Japanese composition works.
- `foxycat-shell#14`: replace transparent-rounded layer-shell roots (which
  produced black corners on opaque XRGB8888 tiny-skia/softbuffer) with opaque
  background-sampled backdrop crops under rounded Dock/popover panels, and
  wrap the Shell settings card so it shrinks to content instead of stretching
  to the scroll viewport.
- `foxycat-terminal#6` / `FoxyCat#33`: request IME text input with the active
  pane cursor rectangle, render/clear preedit via the iced overlay, and commit
  IME text to the PTY (`FR-TERM-017`).


### Dock, desktop icons, system status, and media controls (FR-SHELL-022..028)

- **Unit/integration tests:** `cargo test` covers dock pinned-entry resolution
  (built-ins + pinned desktop IDs + unknown skip), hidden bottom-left top-layer
  layer-shell geometry without exclusive zone, reveal-slide/leave-grace/slide-
  down transitions with stale tick rejection, fixed 40/48px icon geometry (no
  hover magnification), focus-existing or launch entry activation, desktop
  directory resolution (`user-dirs.dirs`/`$HOME/Desktop`), scanning/sorting/
  hidden filtering/localized `.desktop` shortcuts/symlink handling, click
  selection/double-click open and failure toast, 2-second polling refresh,
  quick-panel single-overlay/open/close/switch/Escape/lock/launcher/menu rules,
  Wi-Fi password redaction/clear and NetworkManager command dispatch,
  Bluetooth device actions/prompt state/cancel/discovery stop on close, volume
  slider/mute commands, and media control dispatch while locked.
- **Private mock system-bus tests (`tests/status_dbus.rs`):**
  NetworkManager mock verified device/AP query, dedupe-by-SSID strongest,
  active/connected SSID and secured flags, enable toggle, scan, disconnect, and
  open/WPA-PSK `AddAndActivateConnection` settings; BlueZ mock verified
  ObjectManager snapshot/ordering, AgentManager1 registration/default request,
  power discovery/pair/connect/disconnect commands, and Agent1
  confirmation/passkey/PIN/display/cancel flows; logind mock verified
  `GetSessionByPID` + `Session.SetBrightness("backlight", device, value)` with
  ~5% steps/no-op at limits.
- **Fake `wpctl` tests:** get-volume parsing, 5%± adjust, absolute slider set,
  mute toggle, worker snapshots, and unavailable/error paths.
- **Nested visual/interaction checks (private mock services + isolated
  runtime/config/home, X11 winit + PNG capture):** confirmed the primary-output
  desktop icon grid (crisp 96px bundled folder/shortcut icons, centered labels,
  double-click marker launch via a `.desktop` shortcut), panel status buttons
  (active Wi-Fi SSID summary, Bluetooth state, volume percentage/muted icon),
  dock reveal-strip hover slide-up with fixed-size icon hover highlight and
  slide-down hide, Wi-Fi quick panel (connected SSID and virtual AP list with
  security/strength/active state; password prompt and scan/connect/disconnect
  command dispatch covered by UI/mock tests), Bluetooth quick panel (power/
  scan controls and connected/paired/available device list; command and agent
  prompt flows covered by UI/mock tests), and volume quick panel (percentage,
  0-100 slider, muted icon/text). CLI `--volume-up`/`--volume-mute` reached fake
  `wpctl` (`5%+`, `toggle`) and `--brightness-down` reached mock logind
  `SetBrightness` without touching the host display. Follow-up visual fixes
  verified: redrew the malformed Bluetooth rune, added 96x96 bundled icons for
  large dock/desktop renders, and centered desktop icon labels under their
  icons. Panel/quick-panel corner overlays were also tightened to sit directly
  below/above the panel without double panel-height spacing.

### Real-seat live-session follow-up (2026-12-31)

The PC is installed as a real FoxyCat login/desktop (`greetd` + `foxycat-dm`,
default FoxyCat session, udev/DRM backend) and was used interactively during
this verification. Findings and fixes:

- **Session priorities (`ananicy-cpp`):** `greetd`'s `Launcher` rule assigned
  nice 16 to the session and was inherited by every FoxyCat process. Changed
  the greetd rule to `IN_DIFF` and added FoxyCat latency-sensitive/foreground
  rules (`/etc/ananicy.d/00-default/DEs-and-WMs/{greetd,foxycat}.rules`).
  Verified in the live session: `foxycat-wm` nice -12, `foxycat-shell` -6,
  `foxycat-terminal`/`fcitx5`/`opencode` -4, `discord-phoenix` -3, and
  `llama-server` SCHED_IDLE/low priority. These persist across relogins.
- **KWallet / Discord keychain recovery:** PAM (`/etc/pam.d/greetd`) now
  includes `pam_kwallet5.so` auth and `auto_start` session lines matching
  Plasma Login Manager. The session helper bug was that
  `pgrep -x ksecretd` matched the PAM helper `ksecretd --pam-login 9 10`, so
  the no-arg Secret Service daemon was never started at login and Discord
  reported the OS keychain unavailable. Fixed `/usr/local/bin/foxycat-session-services`
  to run `/usr/lib/pam_kwallet_init` (when `PAM_KWALLET5_LOGIN` is present),
  start `/usr/bin/ksecretd` only when the exact no-arg command is absent
  (`pgrep -f -x '/usr/bin/ksecretd'`), and enabled a user systemd unit
  (`~/.config/systemd/user/foxycat-secret-service.service`) so the Secret
  Service daemon starts with the user manager. Verified in the live session:
  `org.freedesktop.secrets` is owned by no-arg `ksecretd`, the Discord token is
  present in KWallet, and Discord logged `signed in: READY` and registered its
  SNI tray item. Next-relogin keychain startup remains to be re-checked on the
  next login.
- **Terminal responsiveness (`foxycat-terminal#7`):** the existing iced canvas
  renderer emitted one canvas `fill_text` per style run per row; on the
  tiny-skia CPU backend each canvas text primitive rebuilt a full-window clip
  mask, and a ~1366×768 terminal redrawing on TUI updates consumed ~46–80% of
  a core. Replaced it with a CPU row-tile RGBA renderer (cached by visual row
  content, cached cosmic-text shaped runs and glyph rasters, merged
  background/selection runs) drawn as cached iced image handles. Also fixed an
  empty-workspace panic when the last pane/window exited before runtime
  shutdown. Measurements with the release binary: idle 0.0% CPU (previously
  ~1%), an 80×24 full-screen 50 fps update smoke test ~7% of one core (an
  earlier whole-frame image prototype was ~18%; the original canvas path was
  ~21% on a lower-rate wakeup flood), and natural child exit returns rc 0
  without panic. `cargo fmt --all -- --check`, `cargo clippy --all-targets --
  -D warnings`, `cargo test` (unit + CLI/packaging integration), and
  `cargo build --release` pass; the new `/usr/bin/foxycat-terminal` is
  installed.
- **Shell redraw scoping:** PR `foxycat-common#18` re-exports
  `iced_exwlshell::redraw::Scope` through `foxycat_ui::shell::RedrawScope`;
  `foxycat-shell#16` now scopes redraws per surface (`RedrawIds` + message
  mapping) and pins foxycat-common to the merged revision. Live idle shell CPU
  is ~2%.
- **Dock running apps (`FR-SHELL-029`, `foxycat-shell#16`):** `foxycat-shell` derives grouped,
  deterministically ordered running-application entries from WM toplevels,
  deduplicates them against built-in/pinned desktop IDs/stems, highlights the
  focused app, focuses the focused-or-lowest toplevel on click, updates dock
  width via `LayoutChange`, and removes entries on last-toplevel close. UI
  state tests cover grouping/dedupe/focus/removal/layout action; live WM IPC
  snapshot showed `com.discord.libdiscord`, `google-chrome`, and
  `com.microsoft.VSCode` toplevels matching the installed catalog.
- **Panel system tray (`FR-SHELL-030`, `foxycat-shell#16`):** implemented and verified by a
  private-bus integration test (`tests/tray_dbus.rs`) covering watcher
  properties, host/object registration, IconPixmap network-order ARGB32
  decoding, icon selection, command dispatch (Activate/SecondaryActivate/
  ContextMenu/Scroll), property refresh, owner-exit cleanup, and watcher name
  conflict. In the live session the new shell owns
  `org.kde.StatusNotifierWatcher`; registered items include Discord
  (`org.kde.StatusNotifierItem-37279-1`, 24×24 IconPixmap), Unity Hub
  (`org.kde.StatusNotifierItem-81122-1`), and Fcitx (`:1.163`, IconName
  `input-keyboard-symbolic`). `RegisteredStatusNotifierItems` reports all
  three items and Discord remains signed in.
- **ARGB rounded corners (`FR-SHELL-031` + `foxycat-shell#16` + `foxycat-wm#23`):**
  `foxycat-shell` vendors softbuffer 0.4.8 with the Wayland `wl_shm` buffer
  format changed from hardcoded `Xrgb8888` to `Argb8888` (same MIT/Apache-2.0
  license lineage; note in `vendor/softbuffer/FOXYCAT_PATCH.md`), removes all
  opaque backdrop crops, and relies on real alpha for rounded dock/quick-panel/
  session-menu corners and the launcher scrim. `foxycat-wm` advertises and
  renders ARGB8888 shm formats (Gles/pixman, and now winit nested backend too)
  and honors xdg-shell maximize/unmaximize/minimize requests with work-area
  drag clamping (Chrome maximize confirmed fixed by the user). Shell tests
  cover dock running entries, tray rendering/redraw scoping, and ARGB pixmap
  decoding; `integration/nested-session.sh` passes with the new release
  binaries; the live session was restarted shell runtime verified claiming
  the watcher and keeping ~2% idle CPU. `cargo fmt`/`clippy`/`test`/release
  build pass for shell and WM. The previous `foxycat-shell#14` backdrop-crop
  workaround is superseded by this real ARGB path.

- **Dock ordering, pinning, and context-menu window list (`FR-SHELL-032/033`,
  `FoxyCat#41`, `foxycat-common#19`, `foxycat-shell#17`):** `foxycat-common`
  adds the bundled `pin` icon token/asset; `foxycat-shell` adds `[dock] order`
  with canonical fallback/duplicate/unknown handling, drag-reorder for
  built-in/pinned entries with threshold, target highlight, click-vs-drag, and
  non-draggable running entries, launcher pin toggles, dock-common menu
  Pin/Remove actions, atomic user-layer `shell.toml` `[dock] pinned`/`order`
  persistence via `toml_edit` preserving unrelated keys/comments with rollback
  on write failure, and a right-click dock context menu overlay with
  transparent click-catching scrim, anchored rounded card above the dock,
  per-window preview rows (title/workspace, focused-first, click to
  `focus_toplevel`, bundled `close` icon to `close_toplevel`), Open for closed
  static entries, live WM updates, empty state, close on Escape/scrim/other
  overlays/lock/output-removal/target-disappearance, and dock visibility held
  while open. Pixel window thumbnails remain deferred (out of scope per
  SPEC-SHELL-001 non-goals). Verification: `cargo fmt --all`, `cargo clippy
  --all-targets -- -D warnings`, `cargo test` (73 UI/unit + CLI/D-Bus
  integration tests including new config ordering, drag/pin/dock-menu tests,
  and persistence rollback), `cargo build --release`,
  `integration/nested-session.sh` release smoke PASS. The new release
  `/usr/bin/foxycat-shell` was installed and the live shell restarted; it owns
  `org.kde.StatusNotifierWatcher`, reports all three tray items, and idles at
  ~2% CPU. Live visual confirmation of drag reorder/pin/menu interactions by
  the user remains pending. Spec PR `FoxyCat#41` was merged before
  implementation.

- **Dock/tray/switcher/Unity live-session bug fixes (`FoxyCat#43`,
  `foxycat-common#20`, `foxycat-wm#24`, `foxycat-shell#18`):** addressed live
  desktop findings after the first dock menu release:
  - Dock context menu X coordinate now includes the dock surface's centered
    left margin (`dock_slot_center_in_output_x`), so menus anchor above the
    clicked icon instead of near the screen's left edge; covered by UI state
    test.
  - Dock drag reorder applies to every displayed entry including running
    applications and the rightmost slot, with a session runtime order mixed
    with static entries; dragging running-only entries preserves persisted
    `[dock] order`, while static relative-order changes persist atomically as
    before; pin/unpin clears runtime order.
  - Running-entry metadata resolves installed `NoDisplay=true` desktop entries
    (still skipping `Hidden=true`) and matches `StartupWMClass` in addition to
    desktop ID/stem, so Discord/Unity-style background apps show proper
    localized names/icons in the dock and window switcher while remaining
    excluded from launcher search; pinned hidden entries resolve to static dock
    icons. Launcher search is limited to the visible catalog prefix.
  - Tray right-click fallback: `StatusNotifierItem.ContextMenu(0,0)` errors
    (Discord returns UnknownMethod "Not supported, please use `menu`") now
    trigger asynchronous `com.canonical.dbusmenu` `AboutToShow`/`GetLayout`
    parsing (`standard`/`separator`/`check`/`radio`/`nested`/`disabled`),
    rendered as a themed keyboard-exclusive tray context menu overlay near the
    panel with transparent scrim; selecting dispatches
    `com.canonical.dbusmenu.Event(id, "clicked", variant 0, timestamp)`, and
    Escape/outside/overlays/lock close it. Private-bus mock covers
    UnknownMethod fallback, nested layout parsing and click dispatch; live
    Discord layout was inspected via D-Bus (`Open Discord`, separator, credits,
    separator, `Quit`).
  - Alt+Tab window switcher (`FR-WM-027`/`FR-COMMON-026`/`FR-SHELL-034`):
    compositor keeps a frozen MRU switcher session while Alt is held, cycles
    all active-workspace toplevels (including minimized) both directions with
    wrap, commits stable MRU on Alt release, cancels/restores original focus on
    Escape, and broadcasts `window_switcher_updated`; shell renders a
    non-interactive overlay-layer centered ARGB card with candidate app
    icons/titles/workspace and selected highlight. Tests cover protocol
    round-trip/broadcast, switcher index wrapping all candidates, shell overlay
    reconciliation/hide paths, and nested release smoke.
  - IME candidate popup overlap (`FR-WM-026`): input-method popups are now
    positioned below the text-input cursor rectangle with a gap when fitting
    the focused window/layer/output bounds, else above, horizontally clamped,
    recomputed on cursor/popup commits, and the `text_input_rectangle` event is
    sent relative to the popup surface (matching Sway behavior) so
    fcitx5 candidates no longer cover the input field; pure placement unit test
    covers below/above/clamp math.
  - Unity Editor launch: project's Hub launch args had `-force-vulkan`; under
    FoxyCat's current XWayland there is no DRI3 (`MESA: vulkan: No DRI3 support
    detected - required for presentation`), so Unity exited with code 1 after
    loading. Verified direct launch with `-force-glcore` creates the
    `Unity-6000.7.1f1` toplevel and runs (software GLX llvmpipe); updated
    `~/.config/unityhub/projectsInfo.json` cliArgs to `-force-glcore` (backup in
    `/tmp/opencode/projectsInfo.json.bak`).
  Verification: common `cargo fmt`/`clippy --all-targets -D warnings`/`test`
  pass incl. switcher protocol/server tests; WM `cargo fmt`/`clippy`/`test`
  (61 unit + packaging)/release pass; shell `cargo fmt`/`clippy`/`test` (77
  unit + private-bus DBusMenu/CLI/status integration)/release pass;
  `integration/nested-session.sh` release smoke PASS. New `/usr/bin/foxycat-shell`
  and `/usr/bin/foxycat-wm` installed; live shell restarted (owns watcher,
  ~2% idle CPU). WM fixes (Alt+Tab/IME) require next login to replace the
  running compositor process; live visual confirmation of dock menu/tray
  menu/dock reorder/window switcher/IME and Unity launch via Hub remains
  pending.

- **XWayland DRI3 / linux-dmabuf support (`FoxyCat#45`, `foxycat-wm#25`):**
  addressed X11 client presentation lacking DRI3, which prevented Unity from
  using Vulkan (`MESA: vulkan: No DRI3 support detected - required for
  presentation`):
  - New `FR-WM-028` requires `zwp_linux_dmabuf_v1` v4+ default feedback naming
    a render-capable DRM main device with renderer-supported formats/modifiers,
    backend renderer dmabuf import preserving node association, and safe v3/no
    dmabuf/XWayland SHM fallback.
  - `foxycat-wm` now owns `DmabufState`/`DmabufHandler` with a type-erased
    renderer dmabuf importer (`Rc<dyn DmabufImporter>`); the udev backend
    creates a v5 dmabuf global with `DmabufFeedbackBuilder` using the primary
    DRM node dev_t + GL/pixman renderer formats (GL imports dmabufs into the
    cached EGL image and preserves the DRM node; pixman imports linear mapped
    buffers), and the nested winit backend derives a DRM render node from the
    EGL device when available, falling back to a v3 global (or disabling dmabuf
    when no formats are reported). Failed imports reject the buffer cleanly via
    `ImportNotifier::failed` without crashing.
  - XWayland can now initialize Glamor through EGL/GBM on the render node and
    expose DRI3 and Present to X11 clients, enabling GPU-backed Vulkan/OpenGL
    presentation (Unity `-force-vulkan`).
  - `~/.config/unityhub/projectsInfo.json` was restored to `-force-vulkan`
    (backup of the earlier `-force-glcore` workaround remains at
    `/tmp/opencode/projectsInfo.json.bak`).
  Verification: `foxycat-wm` `cargo fmt --all`, `cargo clippy --all-targets --
  -D warnings`, `cargo test` (62 unit incl. dmabuf feedback build test + 1
  packaging), `cargo build --release`, and `integration/nested-session.sh`
  release smoke PASS (X11 smoke client maps via safe v3/SHM fallback under the
  software nested host). New `/usr/bin/foxycat-wm` installed; the running live
  WM process is still the pre-DRI3 binary, so live DRI3/Present and Unity
  Vulkan launch verification require the next logout/login (same for the
  previously installed Alt+Tab/IME fixes).

- **Terminal Left Shift switching keyboard mode:** Fcitx5's default global
  `Hotkey/AltTriggerKeys=Shift_L` temporarily switched the active input method
  to the keyboard layout on modifier-only Left Shift press/release. Cleared
  `AltTriggerKeys` in `~/.config/fcitx5/config` atomically through the Fcitx5
  D-Bus `GetConfig`/`SetConfig`/`Save` API and reloaded with
  `fcitx5-remote -r`; the live controller reports `AltTriggerKeys=<''>` and
  current input method `meltype`, and the persisted config contains
  `[Hotkey] AltTriggerKeys=`. Applies immediately and across relogins.

- **Dock running-window dot indicators (`FoxyCat#48`, `foxycat-shell#19`):**
  made it clear which dock entries currently own open windows, GNOME-dock
  style:
  - Every built-in, pinned, and running dock entry now tracks the number of
    matching WM toplevels across workspaces using the shared
    `app_id`/desktop ID/stem/`StartupWMClass` rules and renders a centered row
    of small theme-primary circular dots beneath its fixed 40 px icon — one
    dot per open window, capped at four (so open pinned/built-in apps are
    visibly distinct from closed favorites while focused entries keep their
    secondary-blue tint).
  - The dot row occupies a fixed-height indicator slot below the icon
    (`column(icon, indicator)`) so icon geometry never scans/shifts/scales or
    overlaps dots, and dock width/drag hit-test extents stay unchanged as
    dot counts change; entries with no matching toplevel render no dots and
    the running-only entry still disappears when its last window closes.
  - Tests cover built-in/pinned/running open-window counts, case-insensitive
    built-in matching, four-dot cap, live opened/closed transitions, pinned
    hidden-app replacement, fixed dock width/icon extent, and rendering the
    dock view with dots.
  Verification: `foxycat-shell` `cargo fmt --all`, `cargo clippy --all-targets
  -- -D warnings`, `cargo test` (78 unit + packaging/status/tray/WM IPC
  integration tests), `cargo build --release`, and
  `integration/nested-session.sh` release smoke PASS. New
  `/usr/bin/foxycat-shell` installed and the live shell restarted. Live visual
  confirmation of dot counts on the user's desktop remains pending.

## Remaining manual release QA

- **Reference Hardware B:** repeat session idle PSS (`foxycat-wm` +
  `foxycat-shell` ≤300 MiB), auth-to-usable time (≤3 s), terminal startup/PSS
  (`≤80 MiB`), files 10k directory (≤1.5 s, ≤100 MiB), portal idle PSS
  (≤40 MiB), and high-load responsiveness benchmarks on the 2 GB machine.
- **Real seat/VM:** udev/DRM/libseat/libinput startup, GPU renderer and
  pixman fallback, physical keyboard/pointer/touchpad, real greetd/PAM login
  and lock-screen PAM success/prompt, logind power actions, physical-seat
  visual/interaction checks, real Wi-Fi association/scanning through
  NetworkManager, real Bluetooth adapter pairing/agent prompts, PipeWire
  volume/mute through `wpctl`, and brightness media keys through logind on
  physical backlight hardware.
- **Physical seat integration:** external Wayland clipboard exchange, real
  IME framework (fcitx5/ibus) composition and candidate popup placement on a
  physical seat (nested protocol fixtures plus a real nested fcitx5-mozc →
  foxycat-terminal run cover compositor/terminal IME behavior; revisit the
  exwlshellev content-purpose caveat above on dependency updates), XWayland
  Glamor/DRI3/Present live verification after relogin (e.g. `xdpyinfo -ext
  DRI3`/Unity `-force-vulkan` renderer uses Vulkan on the Intel GPU), and
  external Wayland drag-and-drop with real applications.
- **Fresh-session schema compile integration:** distribution packages/install
  hooks must run `glib-compile-schemas` after installing
  `90_foxycat.gschema.override` (`FR-SHELL-021`); manual tarball installs must
  run it explicitly. Nested Chrome verification used a compiled isolated
  schema directory via `GSETTINGS_SCHEMA_DIR`.
