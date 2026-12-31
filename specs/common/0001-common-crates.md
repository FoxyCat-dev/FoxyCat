---
spec: SPEC-COMMON-001
title: Shared Common Crates
status: accepted
area: COMMON
adrs: [ADR-0001, ADR-0004, ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-COMMON-001: Shared Common Crates

## Summary

This specification defines the `foxycat-common` repository: the shared Rust workspace containing `foxycat-config` (implementing `SPEC-CFG-001`), `foxycat-theme` (theme tokens and the default theme), `foxycat-ipc` (WM↔shell IPC protocol and codec), and `foxycat-ui` (iced + Wayland layer-shell/session-lock integration, theme-aware styling, and shared UI component builders). It is the contract that `foxycat-wm`, `foxycat-shell`, `foxycat-dm`, and the apps build on.

## Motivation and goals

- One implementation of configuration loading, theme tokens, IPC, and Wayland/iced glue shared by every component instead of duplicated per repository.
- A stable token layer now so the still-undecided theme system can be added later without rewriting UI code.
- A small, robust, runtime-agnostic IPC layer that lets the shell and apps observe and control the WM without blocking or destabilizing the compositor.
- Isolate the main technical risk of iced (wlr-layer-shell / ext-session-lock integration) behind FoxyCat-owned APIs, validated by a spike before components depend on it.

## Non-goals

- The final theme system, theme file format, theme editor, and downloadable themes (deferred; only tokens and a built-in default theme are in scope).
- Full per-component configuration schemas (`WM`, `SHELL`, `DM`, and app specs define them; `SPEC-CFG-001` defines loading/validation).
- A complete general-purpose widget library covering every possible control. `foxycat-ui` provides shared theme-aware primitives and common components incrementally; specialized app views (virtualized file canvas, terminal cell grid, panel chrome, screenshot overlays) remain component-local.
- Remote, cross-user, or network IPC. The IPC socket is session-local and accessible only to the same user.
- The full WM↔shell message catalog beyond the initial v1 messages in this spec; later specs may add messages following the versioning rules.
- Icon asset design and icon theme specification (see Open questions).

## Scenarios

- **S1 — Config:** A component calls `foxycat-config` with its typed schema and component identifier; layers, merging, validation, and diagnostics behave as specified in `SPEC-CFG-001`.
- **S2 — Shell attaches to WM:** `foxycat-shell` connects to `$XDG_RUNTIME_DIR/foxycat/wm.sock`, sends `hello`, receives `welcome` and a `snapshot`, then receives incremental workspace/toplevel/output/focus events.
- **S3 — Shell action:** The user activates another workspace from the panel; the shell sends an `activate_workspace` request and receives a response; resulting state events reach all attached clients.
- **S4 — Misbehaving client:** A client sends malformed JSON, an oversized frame, or stops reading events. Only that connection is closed; the WM event loop and other clients are unaffected.
- **S5 — Multi-output greeter:** The greeter creates an interactive layer-shell surface on the named primary output and background-only layer-shell surfaces on every other output via `foxycat-ui`.
- **S6 — Software rendering:** An iced-based component built with the tiny-skia renderer starts and renders without GPU acceleration.
- **S7 — Theme tokens:** A first-party UI uses theme tokens/helpers; changing the `Theme` value changes rendered colors/radii without touching component code.
- **S8 — Shared UI components:** The greeter and desktop shell build cards, action buttons, text inputs/form fields, status banners, headings, and icon+label menu rows from `foxycat-ui::components`, keeping visual states and interaction styling consistent across components and changing with the supplied `Theme` value.

## Requirements

### Functional requirements

- **FR-COMMON-001 (MUST)** — `foxycat-common` MUST be a Cargo workspace providing the crates `foxycat-config`, `foxycat-theme`, `foxycat-ipc`, and `foxycat-ui` under the MIT license, with no dependency on Qt or GTK.
- **FR-COMMON-002 (MUST)** — `foxycat-config`, `foxycat-theme`, and `foxycat-ipc` MUST be usable without iced, Wayland client libraries, a running compositor, or GPU acceleration; they MUST build and pass tests in headless CI environments.
- **FR-COMMON-003 (MUST)** — `foxycat-config` MUST implement `SPEC-CFG-001` and be the configuration mechanism used by every FoxyCat component.
- **FR-COMMON-004 (MUST)** — `foxycat-theme` MUST define typed semantic theme tokens covering at least:
  - colors as sRGB 8-bit-per-channel RGBA values (`background`, `surface`, `primary`, `on_primary`, `secondary`, `on_secondary`, `text`, `text_muted`, `border`, `focus_ring`, `error`, `warning`, `success`, `scrim`);
  - corner radii (`radius_small`, `radius_medium`, `radius_large`, `radius_pill`);
  - spacing scale (`space_xs`, `space_small`, `space_medium`, `space_large`, `space_xl`);
  - typography (UI and monospace font families, font size scale, font weight scale/line height);
  - icon references (semantic icon tokens for at least the icons used by the greeter and shell: power, reboot, suspend, search, launcher, terminal, files, settings, network, volume, battery, lock, logout, close, minimize, maximize, pin).
  Lengths and sizes are logical pixels (`f32`); icon tokens are semantic identifiers.
- **FR-COMMON-005 (MUST)** — `foxycat-theme` MUST provide a built-in default theme that defines a valid value for every token; no token may be missing or uninitialized.
- **FR-COMMON-006 (MUST)** — FoxyCat GUI components MUST consume a `Theme` value (directly or through `foxycat-ui` helpers) for colors, radii, spacing, typography, and icon references, and MUST NOT hardcode values that correspond to these tokens. GUI components MUST accept the theme as data (startup/state), not via a compile-time global, so a future theme system can swap themes without changing component APIs.
- **FR-COMMON-007 (SHOULD)** — The built-in default theme SHOULD meet WCAG 2.2 AA contrast for its primary pairings: normal text against background/surface at least 4.5:1, and large text, focus indicators, and UI component boundaries at least 3:1.
- **FR-COMMON-008 (MUST)** — `foxycat-ipc` transport MUST use a Unix stream socket at `$XDG_RUNTIME_DIR/foxycat/wm.sock`; the directory is created with mode `0700` and the socket with mode `0600`. If `$XDG_RUNTIME_DIR` is unset or unusable, the server MUST fail with a clear diagnostic and MUST NOT fall back to a world-writable or shared location. Starting a second server on an already active socket MUST fail cleanly; a stale socket (no listener) MUST be removed and rebound.
- **FR-COMMON-009 (MUST)** — `foxycat-ipc` framing MUST be a 4-byte big-endian unsigned length followed by that many bytes of UTF-8 JSON. Frames larger than 1 MiB MUST be rejected. The codec and message types MUST be runtime-agnostic (usable with blocking I/O, calloop, or async runtimes; no mandatory tokio dependency) and forward-compatible: unknown JSON fields MUST be ignored.
- **FR-COMMON-010 (MUST)** — Every connection MUST begin with a client `hello` message (`protocol_version`, `client` name, `client_version`). The server MUST reply with `welcome` (`protocol_version`, `server_version`) followed immediately by a full `snapshot` of current state. Messages before `hello`, invalid first messages, or a protocol-version mismatch MUST cause an error response and connection close; the server MUST remain healthy.
- **FR-COMMON-011 (MUST)** — The IPC state model and initial event catalog MUST provide: `WorkspaceInfo { id, name, active }`, `OutputInfo { id, name, primary, logical_width, logical_height, scale }`, `ToplevelInfo { id, app_id, title, workspace_id }`; snapshot fields `workspaces`, `outputs`, `toplevels`, `focused_toplevel` (optional ID). After the snapshot, the server MUST send `workspace_updated`, `workspace_removed`, `output_updated`, `output_removed`, `toplevel_updated`, `toplevel_removed`, and `focus_changed` events so that applying received events to the snapshot always reproduces the server's current state. Events for a connection MUST be delivered in state-transition order.
- **FR-COMMON-012 (MUST)** — Clients MUST be able to send `request { request_id, command }` and receive `response { request_id, ok, error? }`. The initial v1 commands are `activate_workspace { workspace_id }`, `focus_toplevel { toplevel_id }`, and `close_toplevel { toplevel_id }`. Valid commands MUST take effect and produce the corresponding state events broadcast to all attached clients (including the requester). Unknown commands or invalid IDs MUST return an error response without changing state or terminating the connection. Error codes include at least `unknown_command`, `invalid_id`, and `internal_error`.
- **FR-COMMON-013 (MUST)** — The IPC server MUST isolate faulty clients: malformed JSON/frames, oversized frames, handshake violations, abrupt disconnects, or a client that stops reading MUST NOT crash or block the server, delay other clients, or leak unbounded memory. Each client has a bounded outgoing buffer (maximum 1 MiB queued); a client exceeding the bound is disconnected with a logged diagnostic.
- **FR-COMMON-014 (MUST)** — Protocol versioning: the initial `protocol_version` is `1`; `hello` and `welcome` MUST carry equal versions. Adding optional fields, new event types, or new commands keeps the version; removing/renaming fields, changing required semantics, or changing existing behavior incompatibly MUST increment the version. Clients MUST ignore unknown event types and unknown fields within the same version.
- **FR-COMMON-015 (MUST)** — `foxycat-ui` MUST provide Wayland layer-shell (`wlr-layer-shell-unstable-v1`) surface support for iced-based components, including: targeting a named output or the default output; anchors; margins; layer selection (background, bottom, top, overlay); exclusive zone; keyboard interactivity (none, on-demand, exclusive); and rendering multiple independent surfaces/outputs as required by the greeter (interactive primary output + background surfaces on other outputs) and shell.
- **FR-COMMON-016 (MUST)** — `foxycat-ui` MUST provide client support for `ext-session-lock-v1` lock surfaces covering all outputs so `foxycat-shell`'s lock screen UI can render and receive input through the FoxyCat UI layer.
- **FR-COMMON-017 (MUST)** — `foxycat-ui` MUST expose connected output metadata (at least name, logical width/height, scale) to UI components, MUST allow targeting a specific output by name for a surface, and MUST handle output hotplug (add/remove) without panics or use-after-remove of surfaces.
- **FR-COMMON-018 (MUST)** — The layer-shell/session-lock integration MUST be isolated behind `foxycat-ui`'s own API. `foxycat-dm`, `foxycat-shell`, and other FoxyCat components MUST NOT depend directly on the underlying integration crate (for example `iced_exwlshell`/`exwlshelleventloop`) or raw Wayland client code for these roles.
- **FR-COMMON-019 (MUST)** — `foxycat-ui` MUST provide theme-aware iced styling helpers/primitives for at least text, surfaces/containers, buttons, and text inputs, deriving colors, radii, spacing, and text styles from the `Theme` token values.
- **FR-COMMON-020 (SHOULD)** — The iced renderer path MUST be selectable via Cargo features so builds can include GPU rendering (wgpu) and/or CPU software rendering (tiny-skia) independently; the tiny-skia-only build MUST render FoxyCat UI in a GPU-less environment.
- **FR-COMMON-021 (MUST)** — Before `foxycat-dm` or `foxycat-shell` relies on `foxycat-ui`'s layer-shell/session-lock integration for implementation, a spike MUST validate the chosen approach against the capability list in FR-COMMON-015/016/017, multiple surfaces/outputs, popups/menus where required, and both renderer paths. The outcome MUST be recorded in an ADR (accepting the integration crate or recording a replacement approach).
- **FR-COMMON-022 (MUST)** — `foxycat-common` MUST bundle a minimal FoxyCat-owned symbolic icon set (MIT-licensed, shipped in the workspace) covering every FoxyCat UI icon token, and `foxycat-ui` MUST render icon tokens from this bundled set by default so FoxyCat UI does not depend on an installed Freedesktop icon theme. Application icons and system tray icons are outside this set and come from the system icon theme or the application.
- **FR-COMMON-023 (MUST)** — During initial development, other FoxyCat repositories MUST consume the `foxycat-common` crates via pinned git revisions or tags (exact `rev` or `tag`) rather than floating branch references. Publishing to crates.io is deferred: no FoxyCat crate is published to crates.io until that decision is revisited.
- **FR-COMMON-024 (MUST)** — `foxycat-ui` MUST expose a reusable `components` module of theme-aware iced widget builders for common FoxyCat UI patterns, covering at least: primary/secondary/toggle action buttons, icon+label menu/list rows, themed text inputs and labeled form fields with inline errors, borderless cards/dialog surface containers, tinted status banners, and section headings. Every builder MUST accept the `Theme` value as data and derive colors, radii, spacing, and typography from those tokens without compile-time globals; icon-bearing component APIs MUST accept image handles or theme icon tokens and MUST NOT use text glyphs as icons.
- **FR-COMMON-025 (SHOULD)** — FoxyCat components SHOULD use `foxycat-ui::components` for these common patterns instead of duplicating local implementations, especially across `foxycat-dm` and `foxycat-shell`. Specialized app views (panel chrome, virtualized file canvas, terminal cell grid, screenshot overlays) MAY stay component-local while still using theme-aware style primitives.
- **FR-COMMON-026 (MUST)** — The IPC v1 event catalog MUST include an additive `window_switcher_updated { active, selected_toplevel, toplevels }` event (keeping protocol version 1 per FR-COMMON-014), where `active` indicates whether an Alt+Tab switcher session is open, `selected_toplevel` is the optional selected toplevel ID, and `toplevels` is the ordered candidate list of `ToplevelInfo` values (active-workspace MRU order). `active = false` carries an empty list and clears the switcher overlay; the event MUST NOT mutate snapshot state, and existing clients MUST ignore it through unknown-event/field tolerance. The server handle MUST expose a broadcast method for this event.

### Non-functional requirements

- **NFR-COMMON-001 (MUST)** — All dependencies MUST be distributable under MIT-compatible permissive licenses; the dependency footprint MUST stay deliberate (no Qt/GTK, no duplicated IPC/TOML stacks, no GPU/Wayland dependencies in the three headless crates).
- **NFR-COMMON-002 (SHOULD)** — IPC overhead SHOULD stay small: a snapshot for a typical session (100 toplevels, 10 workspaces, 4 outputs) should serialize under 64 KiB, and a local request/response round trip should add no more than 5 ms at the 95th percentile on Reference Hardware B at idle.

## Design details

### Workspace layout

```text
foxycat-common/
  crates/
    foxycat-config/   # implements SPEC-CFG-001; no GUI/Wayland dependencies
    foxycat-theme/    # token types + default theme; no GUI dependency
    foxycat-ipc/      # message types, framing codec, transport helpers; no GUI dependency
    foxycat-ui/       # iced + layer-shell/session-lock + theme styling/components + output metadata
```

Underlying integration crates (for example `iced_exwlshell`) are dependencies of `foxycat-ui` only and are not part of FoxyCat's public API for other repositories.

### Theme tokens (initial set)

| Category | Tokens | Notes |
| --- | --- | --- |
| Colors | `background`, `surface`, `primary`, `on_primary`, `secondary`, `on_secondary`, `text`, `text_muted`, `border`, `focus_ring`, `error`, `warning`, `success`, `scrim` | sRGB 8-bit RGBA |
| Radii | `radius_small`, `radius_medium`, `radius_large`, `radius_pill` | logical px |
| Spacing | `space_xs`, `space_small`, `space_medium`, `space_large`, `space_xl` | logical px scale |
| Typography | UI/mono font families, size scale (caption/body/label/title), weight scale, line height | logical px sizes |
| Icons | semantic icon tokens listed in FR-COMMON-004 | resolved to the bundled FoxyCat symbolic icon set (FR-COMMON-022) |

- The built-in default theme uses a dark base with **fluorescent orange** as `primary` and **fluorescent blue** as `secondary`. `on_primary`, `on_secondary`, surface, and text colors are chosen so the default theme satisfies FR-COMMON-007 (for example dark foreground on bright accents where needed). Exact palette values are implementation data, not normative here.
- FoxyCat UI icons come from the bundled MIT-licensed symbolic icon set (FR-COMMON-022); app/tray icons use the system icon theme or the application's own icon.
- Token names are the semantic contract; Rust struct/field naming may follow `snake_case` equivalents and iced style adapters.

### IPC protocol v1

Socket: `$XDG_RUNTIME_DIR/foxycat/wm.sock` (server: `foxycat-wm`; clients: `foxycat-shell`, later apps). Permissions and lifecycle follow FR-COMMON-008.

Additive v1 events include `window_switcher_updated { active, selected_toplevel, toplevels }` (FR-COMMON-026) for shell window-switcher overlays; it is broadcast alongside existing focus/toplevel events without changing snapshot state or protocol version.

Message examples:

```json
// client -> server (first frame)
{"type":"hello","protocol_version":1,"client":"foxycat-shell","client_version":"0.1.0"}

// server -> client
{"type":"welcome","protocol_version":1,"server_version":"0.1.0"}
{"type":"snapshot","workspaces":[{"id":1,"name":"1","active":true}],
 "outputs":[{"id":1,"name":"DP-1","primary":true,"logical_width":1920,"logical_height":1080,"scale":1.0}],
 "toplevels":[{"id":10,"app_id":"foxycat-terminal","title":"Terminal","workspace_id":1}],
 "focused_toplevel":10}

// server -> client event
{"type":"focus_changed","toplevel_id":11}

// client -> server command
{"type":"request","request_id":7,"command":{"type":"activate_workspace","workspace_id":2}}

// server -> client response
{"type":"response","request_id":7,"ok":true}
```

- Message `type` tags are snake_case; structs use the field names in FR-COMMON-011.
- `focus_changed` carries `toplevel_id: null` when no toplevel is focused.
- Event ordering: the server applies a state transition, queues resulting events for every attached client in transition order, and sends the `response` for a successful command after applying the transition. Clients reconstruct state by applying events to the snapshot; events for removed IDs are ignored if unknown.
- `response.ok = false` includes `error: { code, message }`. Unknown commands return `unknown_command`; references to unknown IDs return `invalid_id`; unexpected server failures return `internal_error` with a non-sensitive description.
- Handshake timeout: a client that does not complete the handshake within 5 seconds is disconnected.
- The server handles each client's reading/writing without blocking its event loop; a client exceeding the 1 MiB outgoing bound is disconnected (FR-COMMON-013).
- IPC messages never carry secrets; titles/app IDs are same-user session data. The server MUST validate lengths and IDs before acting.

### UI integration approach

- Candidate for iced layer-shell/session-lock integration: the waycrate `iced_exwlshell` / `exwlshelleventloop` stack (successor to `iced_layershell`/`iced_sessionlock`), wrapped by `foxycat-ui`. FR-COMMON-021 requires a spike before relying on it.
- Spike capability checklist:
  - layer-shell anchors, margins, layers, exclusive zone, keyboard interactivity, output targeting, multiple simultaneous surfaces and outputs;
  - `ext-session-lock-v1` surface creation and input;
  - popups/overlays for menus and tooltips used by the launcher/panel (or a clear fallback approach);
  - text input/caret and common keyboard shortcuts in the greeter (username/password fields);
  - wgpu and tiny-skia renderers; startup with software rendering.
- If the candidate fails required capabilities, implement a thin FoxyCat integration layer over iced's renderer/event loop or revisit the toolkit with a new ADR; the isolation requirement (FR-COMMON-018) keeps the blast radius limited to `foxycat-ui`.
- `foxycat-ui` exposes output metadata/targeting and accepts the primary output identifier (supplied by `foxycat-wm` greeter mode as defined in the `WM`/`DM` specs) so the greeter can build the FR-DM-020 surface layout.
- Shared style helpers map `Theme` tokens to iced styles; shared UI components (`foxycat-ui::components`) build on those helpers for common controls and layouts used by the greeter, shell, and apps.

### Shared UI components (`foxycat-ui::components`)

The initial shared component inventory is intentionally focused on common FoxyCat UI building blocks rather than app-specific views:

| Component builder | Purpose |
| --- | --- |
| Action buttons | Primary, secondary, and toggle/selected buttons with borderless state fills, token typography, compact radius, and caller-supplied label/message; returns a configurable iced button |
| Icon/label row | Full-width flat menu/list row with an image-handle icon, label, optional secondary line, selected state, and message |
| Text input / form field | Theme-styled inset line edit plus a labeled field wrapper with optional inline error text |
| Card / dialog surface | Borderless rounded surface container with token padding/background for cards and centered dialogs |
| Banner | Tinted flat status/error/notice container with semantic token color |
| Section heading | Theme-colored section title helper |

- Builders return standard iced widgets/elements using the default FoxyCat `Theme`/renderer so callers can configure width/height/id/callbacks without wrapper types.
- Icon-bearing builders take `iced::widget::image::Handle` (usually from theme icon tokens or component assets), following the cross-project rule that icon controls use image assets rather than text glyphs.
- Components pass `Theme` values explicitly as data so theme switching keeps working (FR-COMMON-006).
- App-specific presentation remains outside the shared inventory: panel chrome, virtualized content canvases, terminal cell rendering, and portal screenshot overlay/selection geometry stay component-local.

### Crate versioning and consumption

- All workspace crates share a version (semantic versioning; pre-1.0 conventions while APIs are unstable) and are consumed by other FoxyCat repositories through Cargo.
- During the initial development phase, dependent repositories depend on these crates via a pinned git revision or tag of `foxycat-common` (Cargo git dependency with an exact `rev` or `tag`), not via floating branch references (FR-COMMON-023).
- Publishing to crates.io is on hold/deferred (decided 2026-12-27). No FoxyCat crate is published to crates.io until this decision is revisited and this specification is updated.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-COMMON-001, FR-COMMON-002 | CI builds/tests the workspace; headless crate tests run without Wayland/GPU/iced features; dependency audit confirms separation |
| FR-COMMON-003 | `foxycat-config` unit tests implement the `SPEC-CFG-001` verification matrix; review confirms components use it |
| FR-COMMON-004, FR-COMMON-005 | Compile-time and unit tests assert every token exists and the default theme initializes all tokens with valid types |
| FR-COMMON-006 | Code review/lint check against hardcoded token-equivalent literals; UI test renders the same component with two themes and observes changed colors/radii |
| FR-COMMON-007 | Contrast-ratio unit test computed from default theme color tokens |
| FR-COMMON-008 | Socket tests: directory/socket permissions, missing `XDG_RUNTIME_DIR`, stale socket removal, active socket conflict |
| FR-COMMON-009 | Codec unit tests: big-endian framing, max 1 MiB rejection, unknown-field tolerance; builds without async runtime and with calloop/blocking I/O examples |
| FR-COMMON-010, FR-COMMON-014 | Handshake tests with mock streams: valid flow, wrong first message, version mismatch, unknown events/fields ignored, version rule review |
| FR-COMMON-011, FR-COMMON-012 | Server/client integration tests over a temporary socket: snapshot + event ordering, state reconstruction, all v1 commands, error responses, broadcast to all clients |
| FR-COMMON-013 | Fault-injection tests: malformed/oversized frames, handshake violations, abrupt disconnect, non-reading client; assert server survives and other clients stay responsive and memory bounded |
| FR-COMMON-015, FR-COMMON-016, FR-COMMON-017 | Headless compositor integration tests + manual seat tests using a Smithay test compositor: layer-shell properties, lock surfaces on all outputs, output metadata/targeting, output hotplug |
| FR-COMMON-018 | `cargo tree`/review check on `foxycat-dm` and `foxycat-shell` ensures no direct dependency on the underlying integration crate or raw Wayland role code |
| FR-COMMON-019 | UI tests/style checks confirming text, surface, button, and input styling derives from `Theme` |
| FR-COMMON-020 | CI matrix builds with wgpu-only, tiny-skia-only, and default features; software-rendering smoke test in a GPU-less environment |
| FR-COMMON-021 | Spike report and merged ADR recording the chosen integration approach before dependent component implementation |
| FR-COMMON-022 | Asset check: every FoxyCat UI icon token resolves to a bundled MIT-licensed icon asset; UI test renders all icon tokens with no system icon theme installed |
| FR-COMMON-023 | CI/dependency audit of FoxyCat repositories confirms `foxycat-common` git dependencies are pinned to exact rev/tag and no crates.io publication exists while deferred |
| FR-COMMON-024 | Component tests build every shared builder with the default and an alternate theme, verifying token-driven styles/radii/spacing and image-handle icon inputs; compile/tests cover tiny-skia-only and default renderer features |
| FR-COMMON-026 | Codec round-trip/serde tests for `window_switcher_updated` active/selected/toplevels and inactive clearing, unknown-event compatibility, and server broadcast dispatch to attached clients |
| FR-COMMON-025 | Review of `foxycat-dm`/`foxycat-shell` showing shared components used for common cards/buttons/fields/banners/rows/headings, with nested visual smoke tests |
| NFR-COMMON-001 | License/dependency audit in CI; review of dependency footprint |
| NFR-COMMON-002 | Benchmark on Reference Hardware B: snapshot size for the typical state and local request/response latency distribution |

## Open questions

None. Default theme direction, icon source, and crate distribution (pinned git revisions/tags now; crates.io publication deferred) are resolved.

## References

- ADR-0001: Implement FoxyCat in Rust on Linux system components
- ADR-0004: Use iced as the GUI toolkit
- ADR-0007: Use TOML for configuration
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-DM-001`: Display Manager Greeter (greeter surface, power icons, output layout, state)
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- wlr-layer-shell-unstable-v1 protocol; ext-session-lock-v1 protocol
