---
spec: SPEC-DM-001
title: Display Manager Greeter
status: accepted
area: DM
adrs: [ADR-0002, ADR-0004, ADR-0005]
supersedes: []
superseded_by: []
---

# SPEC-DM-001: Display Manager Greeter

## Summary

This specification defines FoxyCat's display-manager experience: `foxycat-dm`, a graphical greeter running as an unprivileged client under `greetd` and hosted by `foxycat-wm` in greeter mode. It covers user selection, session discovery and selection, greetd IPC and authentication prompts, error handling, state persistence, and the greeter's initial configuration surface. It does not define authentication or session-launch mechanics, which belong to greetd.

## Motivation and goals

- Provide a clear, attractive, keyboard-friendly login screen consistent with the FoxyCat desktop (same compositor, UI toolkit, and theme tokens).
- Let users choose among installed Wayland sessions, with the FoxyCat session selected by default when appropriate.
- Support arbitrary PAM prompt flows (password, OTP, expired-password prompts, informational messages) without assuming a fixed sequence.
- Keep the security surface small by staying an unprivileged greetd greeter and never handling credentials beyond passing them to greetd.
- Work on Reference Hardware B, including software-rendering fallback.

## Non-goals

- Implementing PAM, credential verification, logind sessions, or VT management (owned by greetd, ADR-0005).
- An X11 greeter or listing X11 sessions from `/usr/share/xsessions` (Wayland only, ADR-0002).
- A standalone FoxyCat login daemon replacing greetd.
- Avatar images, AccountsService integration, fingerprint-specific UI, or on-screen keyboard in this version. Arbitrary PAM prompts are handled generically through greetd auth messages.
- The final theme system; only theme tokens are used.

## Scenarios

- **S1 — Standard login:** On boot greetd starts the FoxyCat greeter. The user selects their account, enters a password, and picks the FoxyCat session (default). The session starts after authentication.
- **S2 — Wrong password:** greetd reports an authentication error. The greeter shows a clear error, clears the secret input, and lets the user retry.
- **S3 — Multi-step authentication:** PAM asks a visible question, then a secret question, or shows an informational message before succeeding. The greeter handles each prompt as sent.
- **S4 — Other session:** The user picks another installed Wayland session from the session picker; it starts with the appropriate environment variables.
- **S5 — Other user:** The user chooses "Other user" and types a username not shown in the account list.
- **S6 — Cancel / switch user:** While an authentication prompt is pending, the user cancels or selects a different user; the pending greetd session is cancelled.
- **S7 — greetd unavailable:** `GREETD_SOCK` is missing or the connection drops; the greeter shows an error state with a retry option instead of hanging or crashing.
- **S8 — Logout:** After logging out of a FoxyCat session, greetd restarts the greeter and the login screen appears again.
- **S9 — Power action:** The user chooses Shut Down, Restart, or Suspend on the greeter, confirms, and logind performs the action.
- **S10 — Multiple outputs:** The interactive login UI appears only on the primary output while every other output shows the background.
- **S11 — System locale:** A Japanese-locale system shows the greeter chrome in Japanese (with English fallback for untranslated strings); session names use localized `Name[locale]` entries.

## Requirements

### Functional requirements

- **FR-DM-001 (MUST)** — `foxycat-dm` MUST act as a greetd greeter: connect to the Unix stream socket path from the `GREETD_SOCK` environment variable and speak the greetd IPC protocol (4-byte native-endian length prefix followed by UTF-8 JSON), supporting `create_session`, `post_auth_message_response`, `start_session`, and `cancel_session`.
- **FR-DM-002 (MUST)** — `foxycat-wm --greeter` MUST start the greeter client (`foxycat-dm greeter`) as a child process inside the minimal greeter compositor, inheriting `GREETD_SOCK`. The greeter UI runs on Wayland surfaces provided by `foxycat-wm` (layer-shell via `foxycat-common` UI integration).
- **FR-DM-003 (MUST)** — The greeter MUST discover Wayland sessions by reading `wayland-sessions/*.desktop` files from `$XDG_DATA_HOME` (default `~/.local/share`) and each directory in `$XDG_DATA_DIRS` (default `/usr/local/share:/usr/share`), in that order. Later directories MUST NOT override an earlier desktop file with the same file ID. Entries with `Hidden=true`, `NoDisplay=true`, a missing/unusable `TryExec`, or missing `Name`/`Exec` MUST be ignored. Only `[Desktop Entry]` groups are parsed.
- **FR-DM-004 (MUST)** — The session picker MUST list every valid discovered session by its display `Name` (localized `Name[locale]` when available, falling back to `Name`), and display the `Comment` when present. Sessions MUST be ordered deterministically (alphabetically by display name, then file ID) unless a default is selected.
- **FR-DM-005 (MUST)** — The default session selection MUST follow this precedence: (1) the configured `default_session` if valid, (2) the last successfully started session recorded in state if still available, (3) `foxycat` (the FoxyCat session) if available, (4) the first session in the sorted list.
- **FR-DM-006 (MUST)** — If no valid Wayland sessions are discovered, the greeter MUST show a clear "no sessions available" state and MUST NOT send `start_session`; an empty session list MUST NOT crash the greeter.
- **FR-DM-007 (MUST)** — The greeter MUST obtain the user list from NSS account enumeration (`getpwent`), filtered to human login accounts: UID at least 1000, excluding UID 0, excluding the greeter account, and excluding accounts whose login shell is not a usable interactive shell (`nologin`, `false`, or missing). Display name is the GECOS name when available, otherwise the username. Sorting MUST be deterministic.
- **FR-DM-008 (MUST)** — The login UI MUST always offer a way to enter an arbitrary username manually ("Other user"), even if the account list is empty or the target account is not listed.
- **FR-DM-009 (MUST)** — Submitting a username MUST send `create_session` to greetd. The greeter MUST handle an arbitrary sequence of `auth_message` responses with no assumption about their number or kind:
  - `secret` prompts with masked input that is never displayed in clear text;
  - `visible` prompts with plain input;
  - `info` and `error` messages displayed to the user and acknowledged by sending `post_auth_message_response` with a null response.
- **FR-DM-010 (MUST)** — On `auth_error`, the greeter MUST show a clear failure message, clear secret input, and allow retrying the same account or choosing another account/session without restarting. On a generic `error`, the greeter MUST show the description (without secrets) and return to an idle login state with retry possible.
- **FR-DM-011 (MUST)** — When the user cancels authentication, goes back to user/session selection, or switches accounts before a session has started, the greeter MUST send `cancel_session` for the pending greetd session.
- **FR-DM-012 (MUST)** — On authentication `success`, the greeter MUST send `start_session` with:
  - `cmd`: the selected desktop entry's `Exec` value after removing field codes per the Desktop Entry specification, passed as the command for greetd to execute (greetd joins `cmd` elements and runs them through `/bin/sh -c`);
  - `env`: `XDG_SESSION_TYPE=wayland`, `XDG_SESSION_DESKTOP=<file-id>` and `DESKTOP_SESSION=<file-id>` (the desktop file's basename without `.desktop`), and `XDG_CURRENT_DESKTOP=<DesktopNames with ';' replaced by ':'>` when `DesktopNames` is present (the FoxyCat session defines `DesktopNames=FoxyCat`).
- **FR-DM-013 (MUST)** — After greetd replies `success` to `start_session`, the greeter MUST exit successfully. `foxycat-wm --greeter` MUST terminate cleanly once the greeter exits so that greetd starts the selected session. If `start_session` returns an error, the greeter MUST NOT exit, MUST display the error, and MUST return to the login UI.
- **FR-DM-014 (MUST)** — If `GREETD_SOCK` is unset, the socket cannot be connected, or the connection closes unexpectedly, the greeter MUST show a diagnostic error state with a retry action and MUST NOT hang or crash-loop. Diagnostics MUST NOT contain credentials or auth responses.
- **FR-DM-015 (MUST)** — The greeter MUST persist TOML state in the greeter account's state directory (`$XDG_STATE_HOME/foxycat-dm/state.toml`, or `~/.local/state/foxycat-dm/state.toml` when `XDG_STATE_HOME` is unset) containing at least `last_session` (file ID) and `last_user` (username) after successful authentication or session start. Missing, unreadable, or malformed state MUST fall back to defaults without crashing.
- **FR-DM-016 (MUST)** — The greeter MUST load its configuration as TOML through `foxycat-config` (`foxycat-common`). The initial greeter keys are `default_session` (desktop file ID without `.desktop`) and `background` (absolute path to an optional background image). Missing or invalid background files MUST fall back to the default FoxyCat background and emit a diagnostic; invalid configuration MUST be reported clearly rather than silently ignored. Generic loading, paths, and precedence are defined by `CFG` specifications.
- **FR-DM-017 (SHOULD)** — All interactive controls SHOULD be operable by keyboard alone with visible focus: Tab/Shift+Tab move focus, Enter submits/acknowledges, and Escape cancels/returns to the previous step where applicable.
- **FR-DM-018 (MUST)** — All greeter user-facing strings MUST come from a localizable string catalog and MUST be displayed according to the effective locale resolved from `LC_ALL`, `LC_MESSAGES`, then `LANG` (normalizing forms such as `ja_JP.UTF-8` to `ja`, and falling back to English for `C`/`POSIX` or unsupported locales). English (`en`) and Japanese (`ja`) catalogs MUST be provided initially, and missing translations MUST fall back to English. Messages supplied by greetd/PAM are displayed as sent. Date and time text shown by the greeter MUST be formatted for the effective locale. Session names follow localized `Name[locale]` lookup per FR-DM-004.
- **FR-DM-019 (MUST)** — The greeter MUST provide Shut Down, Restart, and Suspend actions, each guarded by a confirmation step naming the action. Actions MUST be performed through logind's D-Bus methods (`org.freedesktop.login1.Manager` `PowerOff`, `Reboot`, `Suspend`). FoxyCat's `foxycat-dm` packaging MUST install a polkit rule authorizing only the greeter account for the corresponding logind actions (`org.freedesktop.login1.power-off`, `org.freedesktop.login1.reboot`, `org.freedesktop.login1.suspend`). If a request is denied or fails, the greeter MUST show a clear error and remain usable without crashing. Triggering a power action while an authentication flow is pending MUST cancel that pending greetd session first.
- **FR-DM-020 (MUST)** — The greeter MUST show its interactive login UI on exactly one output: the primary output determined by `foxycat-wm` (the configured primary output, or the first connected output when none is configured). Every other connected output MUST show the configured or default background without interactive controls. Output hotplug MUST NOT crash the greeter; if the primary output disappears, the interactive UI MUST move to the new primary (or the first remaining output).

### Non-functional requirements

- **NFR-DM-001 (MUST)** — FoxyCat GUI dependencies MUST NOT include Qt or GTK; the greeter uses iced through `foxycat-common` (ADR-0004).
- **NFR-DM-002 (MUST)** — The greeter MUST function with both the GPU renderer and the CPU software-rendering fallback (iced tiny-skia, Smithay pixman) on systems without usable GPU acceleration; lack of GPU acceleration MUST NOT prevent login.
- **NFR-DM-003 (SHOULD)** — The greeter UI MUST remain responsive while waiting for greetd responses (authentication IPC MUST NOT block UI rendering/input) and SHOULD show a busy/progress indication after credential submission.
- **NFR-DM-004 (SHOULD)** — Secret input and authentication response buffers SHOULD be zeroized when no longer needed, and secrets MUST NOT be written to logs, state, configuration, or crash reports.

## Design details

### Process model and greeter handoff

```text
greetd (system daemon, root)
  │  starts greeter command as unprivileged `greeter` user, sets GREETD_SOCK
  ▼
foxycat-wm --greeter  (minimal Smithay compositor, sends logs to journal)
  │  spawns child, inheriting GREETD_SOCK
  ▼
foxycat-dm greeter  (iced UI on layer-shell surface)
  │  greetd IPC over $GREETD_SOCK
  ▼
greetd -- on start_session success + greeter process exit 0 --> starts selected session
```

- The system greeter configuration in `/etc/greetd/config.toml` sets the greeter command to `foxycat-wm --greeter` (packaging/install docs provide the exact drop-in). `foxycat-wm` MUST NOT require shell or user-session services in this mode.
- When `foxycat-dm` exits after `start_session` succeeds, `foxycat-wm --greeter` tears down its Wayland state and exits with status 0. greetd then starts the session. If the greeter process crashes, greeter mode MUST exit non-zero rather than leaving a dead compositor on screen.

### greetd IPC

- Transport: Unix stream socket at `$GREETD_SOCK`; each message is a 4-byte native-endian `u32` length followed by that many bytes of UTF-8 JSON. `greetd_ipc`-compatible messages are expected.
- Requests used: `create_session { username }`, `post_auth_message_response { response }`, `start_session { cmd, env }`, `cancel_session`.
- Responses handled: `success`, `error { error_type: auth_error | error, description }`, `auth_message { auth_message_type: visible | secret | info | error, auth_message }`.
- State rules from greetd: only one pending auth flow per connection; `create_session` starts it; each `auth_message` must be answered with `post_auth_message_response` or `cancel_session`; `start_session` is only valid after `success`; closing the connection cancels an unstarted session.
- The greeter keeps login state in a small state machine: `Idle` → `Authenticating(prompt)` → `Authenticated` → `Starting` → exit, with error/cancel transitions back to `Idle` or a fatal error screen.

### Session discovery and launch

- Search order: `$XDG_DATA_HOME/wayland-sessions` (or `~/.local/share/wayland-sessions`) then `$XDG_DATA_DIRS` entries (default `/usr/local/share`, `/usr/share`) each followed by `/wayland-sessions`. Desktop file ID is the filename without the `.desktop` suffix; since the directory is flat, collisions are resolved by first-seen directory (earlier wins).
- Parsing follows the XDG Desktop Entry specification for `[Desktop Entry]`: `Name` (with locale-suffixed variants), `Comment`, `Exec`, `TryExec`, `DesktopNames`, `Hidden`, `NoDisplay`. Entries are application entries; invalid files and entries without a usable command are skipped with a logged diagnostic (never crashing the picker).
- `TryExec` is checked by resolving the command in `PATH` when relative; if not found, the entry is skipped.
- For the FoxyCat session entry (`/usr/share/wayland-sessions/foxycat.desktop`), the file contains at least `Name`, `Comment`, `Exec`, `DesktopNames=FoxyCat`, and launches the FoxyCat session command that starts `foxycat-wm` + `foxycat-shell`.
- `start_session.env` is passed as `NAME=value` strings. The session environment MUST set the variables listed in FR-DM-012 before PAM/logind opens the session so logind records the session type as Wayland.

### Login UI states

- **Account selection:** account list with display name and username, plus "Other user" manual entry; session selector showing current session name.
- **Prompt:** the current auth prompt text from greetd, an input field whose masking follows `auth_message_type`, and a busy/disabled state while waiting for a response. Info/error messages use a message view with a Continue/acknowledge action.
- **Error:** incorrect credentials show an inline error without wiping the chosen user/session; session/connection errors show a message and a retry action.
- **Fatal/connection error:** "Cannot contact greetd" style screen with Retry; retry reconnects to `$GREETD_SOCK`.
- **No sessions:** message that no Wayland sessions were found; login cannot start a session until one becomes available (greeter may be restarted by greetd).
- **Identity:** FoxyCat branding and clock/date (formatted for the effective locale), background from config or default token-based background; visual styling uses theme tokens.
- **Power actions:** Shut Down, Restart, and Suspend controls open a confirmation dialog; confirming cancels any pending authentication session and calls logind; canceling returns to the login state unchanged.
- **Localization:** resolved locale selects the message catalog (`en`, `ja` initially) and locale-specific date/time formatting; PAM/greetd prompt text is shown verbatim.
- **Outputs:** one interactive greeter surface on the primary output; background-only surfaces on all other outputs. `foxycat-wm` greeter mode provides output information and primary-output selection to the greeter UI through `foxycat-common`.

### Power actions and privilege model

- `foxycat-dm` calls `org.freedesktop.login1.Manager` methods `PowerOff(false)`, `Reboot(false)`, and `Suspend(false)` over the system bus (D-Bus).
- `foxycat-dm` packaging ships a polkit rule (for example `/etc/polkit-1/rules.d/50-foxycat-dm.rules`) that returns `YES` only for the greeter account (the account running greetd greeters, typically `greeter`) and only for `org.freedesktop.login1.power-off`, `org.freedesktop.login1.reboot`, and `org.freedesktop.login1.suspend`. It MUST NOT grant `*-multiple-sessions`, `*-ignore-inhibit`, or unrelated actions.
- If another session causes logind to require a broader action, or polkit denies the request, the greeter shows the returned error and stays on screen.
- The polkit rule is installed by packaging; the exact install path and distro integration are defined in packaging docs/specs.

### State file

```toml
# $XDG_STATE_HOME/foxycat-dm/state.toml (greeter user)
last_session = "foxycat"
last_user = "alice"
```

State is written atomically (temp file + rename) and only after successful authentication/session start. Malformed state is ignored with a logged warning.

### Configuration example

```toml
# Component keys for foxycat-dm (paths and precedence defined by CFG specs)
default_session = "foxycat"        # optional; desktop file ID without .desktop
background = "/usr/share/foxycat/backgrounds/default.png" # optional; absolute path
```

Theme tokens from `foxycat-common` define colors, typography, spacing, radii, and icon references; no theme system is introduced here.

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-DM-001, FR-DM-009, FR-DM-010, FR-DM-011, FR-DM-012 | Unit tests against a mock greetd IPC server (length-prefixed JSON over a temporary Unix socket), covering all prompt types, auth errors, cancel, and start_session payloads |
| FR-DM-002, FR-DM-013 | Integration test on a test seat/VM: greeter mode starts greeter client, no shell apps are launched; greeter exit makes compositor exit 0 and greetd starts the session; start_session failure keeps greeter alive |
| FR-DM-003, FR-DM-004, FR-DM-005, FR-DM-006 | Unit tests with temporary XDG directories and fixture `.desktop` files: ordering, precedence, shadowing, Hidden/NoDisplay/TryExec handling, default selection, empty session set |
| FR-DM-007, FR-DM-008, FR-DM-015 | Unit tests for account filtering and state load/save/corruption; UI test for manual username entry |
| FR-DM-014 | Unit/integration test with missing socket and closed socket; UI shows error with retry and no credentials appear in logs |
| FR-DM-016 | Unit tests with `foxycat-config` fixtures: valid, missing background, invalid keys |
| FR-DM-017 | Keyboard-only UI tests/manual check |
| FR-DM-018 | Locale fallback tests (`en_US`, `ja_JP.UTF-8`, `C`, unsupported, partial catalogs), date/time formatting, localized session names |
| FR-DM-019 | Unit tests against a mock logind D-Bus service; packaging test validating the polkit rule; integration test on a test seat/VM for each action and the denied/error path |
| FR-DM-020 | Multi-output integration test with the headless compositor backend: interactive surface on primary only, background on other outputs, primary removal hotplug |
| NFR-DM-002, NFR-DM-003 | Smoke test with software rendering in a GPU-less environment; async IPC responsiveness test |
| NFR-DM-001, NFR-DM-004 | Review/dependency audit (no Qt/GTK crates); log capture asserting secrets never appear; zeroization review/tests |

## Open questions

None. Power actions, localization, multi-output presentation, and account-list visibility are resolved by FR-DM-007, FR-DM-008, FR-DM-018, FR-DM-019, and FR-DM-020.

## References

- ADR-0002: Target Wayland only, with XWayland for X11 apps
- ADR-0004: Use iced as the GUI toolkit
- ADR-0005: Use greetd as the display manager backend
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- greetd IPC protocol (`greetd-ipc(7)`)
- XDG Desktop Entry Specification and XDG Base Directory Specification
