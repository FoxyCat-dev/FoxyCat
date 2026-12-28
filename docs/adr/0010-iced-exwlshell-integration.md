# ADR-0010: Use iced_exwlshell for iced Wayland shell integration

- Status: Accepted
- Date: 2026-12-27

## Context

ADR-0004 selected iced as the GUI toolkit and required a spike (SPEC-COMMON-001 FR-COMMON-021) to validate layer-shell/session-lock integration before `foxycat-dm`, `foxycat-shell`, `foxycat-files`, or `foxycat-portal` rely on it. iced does not natively support wlr-layer-shell, ext-session-lock, or extra Wayland shell surfaces.

## Decision

- Adopt **iced 0.14 + iced_exwlshell 0.21.4** (waycrate, MIT) as the Wayland shell integration underlying `foxycat-ui` (wrapped behind FoxyCat-owned APIs per FR-COMMON-018).
- Use iced features `wgpu` + `tiny-skia` (+ `wayland`; required for softbuffer platform selection when iced default features are disabled) so the fallback compositor uses wgpu first and tiny-skia as CPU fallback; `ICED_BACKEND=tiny-skia` forces the software renderer.
- Keep the edge-case gaps (external Wayland DnD, plus verification items below) inside `foxycat-ui` rather than exposing crate details to components.

## Evidence (spike `foxycat-common/spikes/iced-layer-shell`)

Environment: KDE Plasma 6 KWin Wayland (eDP-1 1366x768, scale 1), Rust 1.101, 4 cores.

- Clean debug build: 2m17s, 2.2 GB `target/`, 345 MB debug binary; incremental ~8s.
- Runtime with wgpu: a layer-shell top bar on all outputs (`StartMode::AllScreens`, Top, exclusive zone 32, keyboard None), an extra keyboard-interactive layer (`Exclusive`, bottom anchored), and a normal `XdgTopLevel` with `client_side_decorations = false` (xdg-decoration server-side) were all created; `on_new_shell` fired and output events delivered `eDP-1` with logical size/scale.
- Runtime with tiny-skia (`ICED_BACKEND=tiny-skia`): same surface creation/output events, no errors.
- API-level capabilities confirmed: anchors/margins/layers/exclusive zone/keyboard interactivity/output targeting, multiple surfaces, popup/menu APIs, session-lock actions (`Message::Lock`/`UnLock`, `ShellType::SessionLock`), output broadcast, clipboard module, IME preedit module.
- Known gap and resolution: iced_exwlshell 0.21.4 does not wire `wl_data_device` DnD events in its event loop (iced core has `FileDropped`, but no DnD handling was found in the crate). External `text/uri-list` DnD for `foxycat-files` (`SPEC-FILES-001` FR-FILES-020) is implemented as a thin FoxyCat layer in `foxycat-ui::dnd::{DndClient, DndEvent}` using a dedicated Wayland registry queue/worker thread on the shared iced_exwlshell connection (`get_wlconnection()`), with copy-only source/destination negotiation, pipe transfer, finish/cancel handling and iced `Subscription` delivery; live transport is covered by nested `foxycat-wm` runs with external Wayland peers.

## Consequences

- `foxycat-ui` wraps iced_exwlshell behind FoxyCat types; components never depend on it directly.
- Software-rendering path is available via tiny-skia and the fallback compositor.
- Build cost is significant (iced + wgpu + tiny-skia ≈ 2m17s clean debug); keep heavy crates out of headless CI jobs where possible and rely on Cargo caching.
- Follow-up runtime verification is required once `foxycat-wm` exists (KWin lacked these protocols in the test session):
  - `ext-session-lock-v1` lock/unlock (FR-COMMON-016, FR-WM-014);
  - popup/menu runtime behavior and pointer/keyboard interaction with keyboard-interactive layer surfaces;
  - multi-output hotplug and per-output surfaces.

External Wayland DnD (`FR-FILES-020`) is now implemented and nested-verified; manual physical-seat checks across third-party Wayland clients remain release QA.
- If iced_exwlshell proves unsuitable for those remaining capabilities, the isolation behind `foxycat-ui` limits the replacement scope (supersede this ADR if needed).

## References

- ADR-0004: Use iced as the GUI toolkit
- SPEC-COMMON-001 FR-COMMON-015–FR-COMMON-018, FR-COMMON-021
- SPEC-FILES-001 FR-FILES-020
- Spike: `foxycat-common/spikes/iced-layer-shell` (README includes run commands and logs)
