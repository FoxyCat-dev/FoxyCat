---
spec: SPEC-FILES-001
title: File Manager
status: accepted
area: FILES
adrs: [ADR-0001, ADR-0004, ADR-0007]
supersedes: []
superseded_by: []
---

# SPEC-FILES-001: File Manager

## Summary

This specification defines `foxycat-files`, FoxyCat's first-party file manager: an iced application built with `foxycat-common` (`foxycat-ui`, `foxycat-theme`, `foxycat-config`) for browsing local files, managing files/folders, trash, and filename search. It runs as a normal Wayland toplevel managed by `foxycat-wm` and follows FoxyCat's theme tokens, bundled icons, and en/ja localization.

## Motivation and goals

- Offer a lightweight, pleasant file manager with FoxyCat's dark/fluorescent-orange/blue visual identity.
- Keep the UI responsive on Reference Hardware B, including the tiny-skia software-rendering path and large directories.
- Provide essential everyday file operations safely: copy/move, rename, new folder, trash, permanent delete, search, and conflict handling.
- Reuse Linux/XDG conventions (XDG user dirs, Freedesktop Trash spec, MIME associations, Wayland clipboard/opening via standard tools or portals).

## Non-goals

- Tabs, split views, or multi-window management inside one process (each invocation is one window; launching again opens another process/window).
- Network locations (SMB/NFS/WebDAV), SFTP, archive browsing, or mounting/unmounting disks in v1.
- Full-text/content search (filename search only).
- File previews/properties dialogs and batch rename in v1.
- Image/video thumbnails (v1 uses MIME/icon rendering only; confirmed).
- A GUI settings window; configuration is TOML (`files.toml`).
- Undo history beyond Trash.
- Running as root or supporting privileged file operations (polkit/admin://).

## Scenarios

- **S1 — Open:** `foxycat-files` launches from the launcher, panel, or `Super+E`; it opens the user's home directory in a FoxyCat-decorated window with sidebar, toolbar, and grid view; `foxycat-files ~/Downloads` opens that directory.
- **S2 — Navigate:** The user double-clicks folders, goes back/forward/up, types a path in the location bar (Ctrl+L), and toggles hidden files (Ctrl+H) and grid/list views (Ctrl+1/Ctrl+2).
- **S3 — Copy/paste:** The user copies files, enters another folder, pastes; a conflict appears for an existing name; choosing Replace overwrites, Keep Both renames; a progress dialog appears for large copies and can be cancelled.
- **S4 — Rename/new folder:** F2 renames a selected item; Ctrl+Shift+N creates a folder; invalid names or conflicts show clear errors.
- **S5 — Trash:** Delete moves selected items to Trash per the Freedesktop Trash spec; the sidebar Trash view lets the user restore an item or empty the trash (with confirmation).
- **S6 — Permanent delete:** Shift+Delete asks for confirmation and permanently deletes; cancellation leaves files untouched.
- **S7 — Search:** Ctrl+F searches the current folder recursively by filename, streams results without freezing the UI, and opens result locations on Enter.
- **S8 — Errors:** A folder without read permission, a vanished file, or a broken symlink produces a clear message without crashing the file manager.
- **S9 — Software rendering:** On a GPU-less environment the file manager renders and operates with tiny-skia.
- **S10 — Drag and drop:** The user drags selected files onto a folder (moves them; Ctrl copies) or onto Trash (moves to Trash). The user drags files from another Wayland app into FoxyCat files (copied into the hovered/current folder) and drags files out of FoxyCat files into another Wayland app (offered as `text/uri-list` copy).

## Requirements

### Functional requirements

- **FR-FILES-001 (MUST)** — `foxycat-files` MUST be an iced-based file manager built with `foxycat-common`, running as a normal xdg-shell toplevel with `app_id = "foxycat-files"` and requesting server-side decorations via `foxycat-ui`/xdg-decoration (`SPEC-WM-001` FR-WM-011). CLI: `foxycat-files [directory]` opens the given directory (expanding `~`); without an argument it opens the user's home directory. An invalid initial path MUST show a clear error and fall back to home (or an accessible ancestor) without crashing.
- **FR-FILES-002 (MUST)** — Window layout: toolbar (back, forward, up, breadcrumb path, editable location via Ctrl+L, search toggle, grid/list toggle, sort menu), sidebar (Home, XDG user directories from `$XDG_CONFIG_HOME/user-dirs.dirs` with standard fallbacks such as Desktop/Documents/Downloads/Pictures/Music/Videos, and Trash), main content view, and a status bar showing item count and selection count. All visuals use `foxycat-theme` tokens and the bundled icon set; the window title shows the current directory's display name (basename, `/` for root).
- **FR-FILES-003 (MUST)** — Navigation: history back/forward (Alt+Left/Alt+Right, toolbar buttons), up (Backspace/button), entering folders via double-click/Enter (symlinked directories navigate to their target), location entry (Ctrl+L) accepting absolute paths and `~`, and sidebar places. Navigation failures, missing directories, and permission errors MUST show a clear message, keep the window usable, and not corrupt history.
- **FR-FILES-004 (MUST)** — Directory listing MUST run asynchronously (never blocking the UI thread), MUST render large directories with virtualized/lazy item rendering, and MUST show loading/empty/error states. Hidden entries (dotfiles) are hidden unless toggled (Ctrl+H); hidden state is kept for the session and initialized from config. Symlinks and broken symlinks MUST be distinguishable and never crash listing or navigation. Sorting supports `name`, `size`, `modified`, and `type` in ascending/descending order with directories first when `folders_first = true` (default); name sorting is case-insensitive natural/locale-aware; sort/order/folders_first are session-toggleable and initialized from config.
- **FR-FILES-005 (MUST)** — Selection and keyboard navigation: single click selects, Ctrl+click toggles, Shift+click selects a range, Ctrl+A selects all, arrow keys/Home/End/PageUp/PageDown move the selection, Escape clears/cancels, Enter opens. The status bar reflects selection count; selection is cleared or adjusted when navigating or when entries disappear.
- **FR-FILES-006 (MUST)** — Opening: Enter or double-click on a folder navigates into it; on a regular file it opens the file with the default XDG MIME application (via XDG MIME association / `xdg-open` or equivalent standard XDG launch) without passing the path through a shell; launch failures and broken symlinks show a clear error dialog/banner and log a diagnostic.
- **FR-FILES-007 (MUST)** — Context menu and shortcuts: right-click on an item or empty area opens a context menu with applicable actions (Open, Cut, Copy, Paste, Rename, Move to Trash, Delete Permanently, New Folder, Refresh/Search as appropriate). Default shortcuts (fixed in v1, not user-configurable): Enter=open, Backspace=up, Alt+Left/Right=back/forward, Ctrl+L=location, Ctrl+H=hidden, Ctrl+F=search, Ctrl+1=grid, Ctrl+2=list, Ctrl+C/X/V=copy/cut/paste, Ctrl+A=select all, F2=rename, Delete=move to trash, Shift+Delete=permanent delete, Ctrl+Shift+N=new folder, F5=refresh, Escape=cancel. Actions on nonexistent/disappeared entries show an error and refresh state.
- **FR-FILES-008 (MUST)** — New folder and rename: new folder creates a uniquely named folder in the current directory (default name such as `New Folder` with numeric suffix if taken, localized) and immediately opens inline rename; rename supports inline editing or dialog with the current name selected. Names MUST be rejected with a clear message when empty, containing `/`, equal to `.`/`..`, or conflicting with an existing entry (unless user confirms replacement for files, not directories); failures leave filesystem unchanged.
- **FR-FILES-009 (MUST)** — Clipboard operations: the file manager maintains an internal clipboard for cut/copy of multiple items; paste copies/moves items into the current directory (or a selected folder if invoked on it). Cut items are visually marked and are removed from the source only after a successful move. Copying/moving a directory into itself or its own descendant MUST be rejected; copying an item onto itself is skipped; symlinks are copied/moved as symlinks (not followed); special files (sockets, FIFOs, device nodes) are rejected with a per-item error.
- **FR-FILES-010 (MUST)** — File operation engine: recursive directory copy/move with progress dialog and Cancel; preserves permissions and modification times where possible; same-filesystem moves use rename, cross-filesystem moves copy then delete the source. When a destination name exists, a conflict dialog offers Replace, Keep Both (numeric-suffix renamed copy), Skip, or Cancel (with optional apply-to-all for the current operation); existing directories are never silently merged (Replace on a directory is rejected with a clear message; Keep Both renames the incoming directory). Cancelled or failed operations MUST remove partial files/directories created by that operation, report per-item errors and a summary, and keep the UI responsive. Refresh views and status after operations complete.
- **FR-FILES-011 (MUST)** — Trash: Delete moves items to Trash following the Freedesktop Trash specification (using `$XDG_DATA_HOME/Trash` and per-filesystem top-directory trash where required). The sidebar Trash view lists trashed items with their original path and deletion time, supports Restore (conflict handling applies; original parent recreated if necessary), Delete Permanently (per-item confirmation), and Empty Trash (confirmation); permanent deletion outside Trash (Shift+Delete) also requires confirmation. Trash operations are asynchronous with progress/cancel where applicable and report errors without crashing.
- **FR-FILES-012 (MUST)** — Search: Ctrl+F opens a search field for the current folder; queries match filenames by case-insensitive substring (content search is out of scope). Search runs asynchronously in the background, streams results into the content view as they are found, does not follow directory symlinks (cycle safety), skips unreadable directories with a diagnostic, and respects the hidden-files setting. Escape or closing search cancels the scan; results show the entry name and parent path relative to the search root; Enter navigates to the containing folder and selects the item.
- **FR-FILES-013 (MUST)** — File types and icons: file type is detected via XDG MIME rules (extension/content), icons are resolved via the Freedesktop icon theme lookup with bundled fallback icons for folders, regular files, symlinks, and Trash; list view shows name, size (human-readable, localized), modified time (locale-formatted), and type; grid view shows icon and elided name. Broken/unreadable metadata is shown gracefully without crashing.
- **FR-FILES-014 (MUST)** — Configuration `files.toml` MUST load through `foxycat-config` per `SPEC-CFG-001` with at least: `view` (`"grid"` | `"list"`, default `"grid"`), `show_hidden` (bool, default false), `sort_by` (`"name"` | `"size"` | `"modified"` | `"type"`, default `"name"`), `sort_order` (`"ascending"` | `"descending"`, default `"ascending"`), `folders_first` (bool, default true). Missing keys use defaults; unknown keys are warnings; invalid values follow `SPEC-CFG-001` fallback and diagnostics. Session toggles (view/hidden/sort) do not need to be written back to disk in v1.
- **FR-FILES-015 (MUST)** — Localization: all user-facing strings MUST come from localizable catalogs with English (`en`) and Japanese (`ja`) catalogs; locale resolution and fallback follow `SPEC-DM-001` FR-DM-018. Dates, sizes, and standard XDG user-directory display names follow the effective locale where available; file names are shown verbatim.
- **FR-FILES-016 (MUST)** — Error handling and robustness: permission denied, vanished files, invalid paths, I/O failures, and cancellation must produce clear messages (dialog/banner/status) without crashing or leaving the window stuck; partial failures are summarized (succeeded/failed counts, per-item reasons); the view can be refreshed (F5) after external changes.
- **FR-FILES-017 (SHOULD)** — Keyboard operation and focus: all interactive controls (toolbar, sidebar, content view, dialogs/menus, search field) SHOULD be reachable and operable by keyboard with visible focus; arrow/Enter/Escape behavior is consistent across menus and dialogs.
- **FR-FILES-018 (MUST)** — Safety: opening files and launching helpers MUST NOT interpolate paths through a shell; recursive copy/search/delete MUST NOT follow directory symlinks into cycles; operations MUST validate destination relationships before starting; temporary/partial files created by cancelled or failed operations are cleaned up; file contents are never logged.
- **FR-FILES-019 (MUST)** — In-app drag and drop: dragging selected item(s) from the content view MUST move them when dropped onto a folder entry (in the content view or a sidebar place); dropping onto the Trash sidebar entry MUST move them to Trash; holding Ctrl while dropping onto a folder MUST copy instead of move. Dragging an unselected item selects and drags only that item; dragging any selected item drags the whole selection. Valid drop targets (folders, sidebar places, Trash) MUST be highlighted during hover; dropping onto the current directory or an invalid target is a no-op with feedback. In-app drops MUST use the FR-FILES-010/011 operation engine (conflict dialog, progress, cancel, error reporting), and invalid moves (for example a folder into its own subtree) MUST be rejected without starting an operation.
- **FR-FILES-020 (MUST)** — External Wayland drag and drop: as a drag source, dragging selected items out of a FoxyCat files window MUST offer `text/uri-list` containing percent-encoded `file://` URIs separated by CRLF for every selected item, and MUST negotiate only the copy action so originals are never deleted by external drops; drag feedback identifies the dragged items. As a drop destination, the file manager MUST accept `text/uri-list` drops, parse `file://` URIs (percent-decoded), and copy the referenced local files/directories into the hovered folder or sidebar place (or the current directory when dropped on empty content space) using the FR-FILES-010 operation engine (conflicts, progress, cancel, errors). Non-file URIs MUST be ignored with a diagnostic; sources offering only move MUST be rejected with feedback; Trash is not an external drop target. External drag and drop MUST work through Wayland data-device/DnD integration (implemented in `foxycat-common`/`foxycat-ui` where iced integration lacks it).

### Non-functional requirements

- **NFR-FILES-001 (MUST)** — `foxycat-files` MUST NOT link Qt or GTK and MUST use only MIT-compatible permissive dependencies; shared crates from `foxycat-common` are consumed via pinned git revisions/tags (FR-COMMON-023).
- **NFR-FILES-002 (MUST)** — The file manager MUST run with the tiny-skia software-rendering path via `foxycat-ui` on systems without GPU acceleration; browsing, opening, and dialogs MUST work without GPU support.
- **NFR-FILES-003 (SHOULD)** — On Reference Hardware B, a directory with 10,000 entries SHOULD become navigable within 1.5 seconds, large copy/trash operations SHOULD keep the UI responsive, and idle PSS SHOULD stay at or below 100 MiB.

## Design details

### Architecture

```text
foxycat-files (process per window; app_id = "foxycat-files")
  ├── CLI: [directory] | --help | --version
  ├── UI (iced + foxycat-ui + foxycat-theme tokens + bundled icons + en/ja catalogs)
  │     ├── Toolbar: back/forward/up, breadcrumb/path, search, view, sort
  │     ├── Sidebar: Home, XDG user dirs, Trash
  │     ├── Content: virtualized GridView / ListView; search results view
  │     └── Dialogs/menus: rename, new folder, link target, conflict, confirm, progress, error
  ├── Filesystem service (background workers)
  │     ├── Directory listing & metadata/MIME/icon resolution
  │     ├── Operations: copy/move/rename/trash/delete with progress + cancel
  │     ├── Trash per Freedesktop Trash spec (info files, restore, empty, topdir trash)
  │     └── Search scanner (filename substring, no symlink-dir follow)
  ├── Clipboard & drag-and-drop: internal clipboard, in-app DnD, external Wayland DnD (text/uri-list)
  ├── Config: files.toml via foxycat-config
```

- UI event loop never performs blocking filesystem I/O; listing, metadata/icon lookup, search, and file operations run on worker threads and report progress/results back to iced via messages.
- Opening files uses XDG MIME association/default application via standard XDG launch (`xdg-open`/portal when available); failure feedback goes to a dialog/banner.
- Icons: system Freedesktop icon theme lookup for MIME/application icons (if a loader is available) with bundled FoxyCat fallback icons for folder/file/symlink/trash.
- The Freedesktop Trash specification governs trash info files, same-filesystem moves, restore paths, and conflict handling.

### Drag and drop

- **In-app DnD:** A drag starts after a pointer motion threshold from a press on an item. The drag carries the selection (or just the pressed item if unselected). Hovering a folder/sidebar place/Trash highlights it as the drop target. Dropping on a folder moves the items into it; holding Ctrl copies; dropping on Trash calls the Trash operation (FR-FILES-011). Drops go through the same operation engine and conflict dialogs as paste (FR-FILES-010).
- **External DnD as source:** Use the Wayland data-device drag source with `text/uri-list` (RFC 2483/XDND-style): each selected item's absolute path as `file://` URI, percent-encoded per RFC 3986, separated by `\r\n`; supported DnD action is `copy` only. Rejected drags leave the filesystem untouched; drag icon/feedback uses the item icon/name.
- **External DnD as destination:** Accept `text/uri-list` offers; parse `file://` local URIs (skip other URI schemes with a diagnostic). Copy accepted files/directories into the hovered folder/sidebar place or the current folder on empty-space drops via the FR-FILES-010 engine. Select the copy action during negotiation; if the source offers only move, reject the drop with feedback. Trash does not accept external file drops. Dropped directories are copied recursively without following symlinked directories into cycles.
- **Wayland integration:** Wayland data-device/DnD (source/offer, MIME negotiation, drag icon, finish/cancel) is provided through the iced/`foxycat-ui` stack; if the chosen iced integration lacks source or destination DnD support, a thin FoxyCat layer in `foxycat-ui` fills the gap and is validated with real external Wayland clients in the integration spike/manual seat tests.

### Keyboard shortcuts (fixed v1)

| Shortcut | Action |
| --- | --- |
| Enter / double-click | Open folder or file |
| Backspace | Parent directory |
| Alt+Left / Alt+Right | Back / Forward |
| Ctrl+L | Editable location entry |
| Ctrl+H | Toggle hidden files |
| Ctrl+F / Escape | Search field / cancel |
| Ctrl+1 / Ctrl+2 | Grid view / List view |
| Ctrl+C / Ctrl+X / Ctrl+V | Copy / Cut / Paste |
| Ctrl+A | Select all |
| F2 | Rename |
| Delete / Shift+Delete | Move to Trash / Delete permanently (confirm) |
| Ctrl+Shift+N | New folder |
| F5 | Refresh |

### Configuration example

```toml
# /etc/foxycat/files.toml or ~/.config/foxycat/files.toml
view = "grid"               # "grid" | "list"
show_hidden = false
sort_by = "name"            # "name" | "size" | "modified" | "type"
sort_order = "ascending"    # "ascending" | "descending"
folders_first = true
```

### Operation states

- Copy/move/trash/delete operations expose states: queued → running (per-item progress) → completed / cancelled / failed; the progress dialog shows current item, counts, and Cancel; cancelling waits for the current item's safe cleanup then removes partial output.
- Conflict dialog per name: Replace / Keep Both (auto numeric suffix, e.g., `name (1).ext`) / Skip / Cancel, plus "apply to all remaining" checkbox. Existing directories are never merged: Replace on a directory is rejected with a clear message, and Keep Both renames the incoming directory.
- Trash restore conflicts use the same dialog rules (Replace on an existing directory is rejected; Keep Both renames the restored item).

## Verification

| Requirement | How it is verified |
| --- | --- |
| FR-FILES-001 | Launch smoke tests: app_id, decoration negotiation, CLI path/`~`/home default, invalid path fallback with error, window title |
| FR-FILES-002 | Layout/UI snapshot tests: toolbar/sidebar/content/status bar, theme token and bundled icon usage, XDG user dirs sidebar entries, window title updates |
| FR-FILES-003 | Navigation integration tests: back/forward/up history, folder double-click/Enter, symlinked folders, Ctrl+L paths and `~`, sidebar navigation, failure paths preserving history |
| FR-FILES-004 | Listing tests with temp directories: async loading, virtualization with large dirs, hidden toggle/default, symlink/broken symlink display, all sort keys/orders/folders-first, empty/error states |
| FR-FILES-005 | Selection state tests: click/Ctrl+click/Shift+click/Ctrl+A/keyboard navigation/status counts/Enter behavior and selection adjustments on navigation/refresh |
| FR-FILES-006 | Open tests with mock/default MIME launcher: folder vs file behavior, no shell interpolation, failure dialog, broken symlink error |
| FR-FILES-007 | Context menu and shortcut tests: action availability per target, each fixed shortcut, disappeared-entry error + refresh |
| FR-FILES-008 | Rename/new-folder tests: invalid names, conflicts, unique default names, filesystem unchanged on failure, inline/dialog behavior |
| FR-FILES-009 | Clipboard tests: multi-item cut/copy/paste, cut-after-move, self/descendant copy rejection, self-copy skip, symlink copy as symlink, special-file rejection |
| FR-FILES-010 | Operation engine tests with temp dirs: recursive copy/move, metadata preservation, cross-fs move simulation, conflict dialog options incl. apply-to-all, progress/cancel/partial cleanup, per-item errors/summary, refresh |
| FR-FILES-011 | Trash spec tests: move-to-trash info files, topdir trash on other filesystem, Trash view listing, restore (incl. recreated parent and conflicts), permanent delete confirmations, empty trash, errors |
| FR-FILES-012 | Search tests with fixture trees: substring matching, async streaming, hidden handling, unreadable dirs skipped, symlink-dir cycle safety, cancel on Escape, result open/navigate+select |
| FR-FILES-013 | MIME/icon resolution tests: known extensions/content types, fallback icons, list metadata formatting/localization, broken metadata handling |
| FR-FILES-014 | Config fixture tests: defaults, valid combinations, invalid enum/type fallback with diagnostics, unknown key warnings, session toggles |
| FR-FILES-015 | Locale tests (`en`, `ja`, `ja_JP.UTF-8`, `C`): UI strings, date/size formatting, XDG dir display names, verbatim filenames |
| FR-FILES-016, FR-FILES-018 | Fault/edge tests: permission denied, vanished files, invalid path, operation cancellation/partial cleanup, copy into itself, symlink loops, shell-injection strings treated literally, no file content in logs |
| FR-FILES-019 | In-app DnD tests on test backend: drag threshold, multi-selection vs unselected item, drop on folder/place/Trash, Ctrl-copy, hover highlight, invalid targets no-op, invalid subtree move rejected, conflicts/progress/cancel via operation engine |
| FR-FILES-020 | Wayland DnD tests: `text/uri-list` encoding (percent-encoding, CRLF, all selected items), copy-only action negotiation, external drop parsing/percent-decoding and copy into hovered/current folder, non-file URI ignore, move-only source rejection, Trash rejection, operation-engine integration; manual external Wayland app drag in/out on a seat |
| FR-FILES-017 | Keyboard-only UI tests: focus order in toolbar/sidebar/content/dialogs, visible focus, arrows/Enter/Escape |
| NFR-FILES-001 | Dependency/license audit; pinned foxycat-common git deps check |
| NFR-FILES-002 | tiny-skia-only build + GPU-less smoke test (browse, open, dialogs) |
| NFR-FILES-003 | Benchmarks on Reference Hardware B: 10k-entry directory load/navigation, operation responsiveness, idle PSS |

## Open questions

None. Thumbnails: icons/MIME icons only in v1. Drag and drop: in-app drag-and-drop and external Wayland drag-and-drop are in scope for v1 (FR-FILES-019, FR-FILES-020).

## References

- ADR-0001: Implement FoxyCat in Rust on Linux system components
- ADR-0004: Use iced as the GUI toolkit
- ADR-0007: Use TOML for configuration
- `SPEC-SYS-001`: FoxyCat Product Scope and Goals
- `SPEC-SHELL-001`: Desktop Shell (launch via panel/launcher/keybinding)
- `SPEC-CFG-001`: Configuration Loading and Validation
- `SPEC-COMMON-001`: Shared Common Crates (theme tokens, bundled icons, foxycat-ui, renderer features)
- `SPEC-WM-001`: Wayland Compositor and Window Manager (toplevels, server-side decorations)
- XDG Base Directory Specification; XDG User Directories; Freedesktop Trash Specification; Shared MIME-info Database; Freedesktop Desktop Notifications/Icon Theme specs where applicable
