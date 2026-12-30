#!/usr/bin/env bash
# Nested FoxyCat session smoke test (`SPEC-SYS-001` FR-SYS-002/003/005/010,
# `SPEC-PORTAL-001` FR-PORTAL-001).
#
# Starts foxycat-wm --winit inside a private XDG_RUNTIME_DIR with a private
# D-Bus session bus and isolated config/state/data/home directories. It checks
# that the real shell claims its D-Bus names, receives the FoxyCat session
# environment, D-Bus-activates the staged portal backend, launches the
# first-party apps as managed toplevels, and stops cleanly on SIGTERM.
#
# Requirements: a host Wayland display (nested winit backend), built binaries
# in sibling repositories (`cargo build`/`make build`), and dbus-daemon, gdbus,
# make, python3. No host session/system configuration is modified.
#
# Environment overrides:
#   FOXYCAT_REPO_ROOT  parent directory containing foxycat-* repositories
#   FOXYCAT_PROFILE    target profile (release by default; set debug for local runs)
#   FOXYCAT_TEST_DIR   scratch directory base (default $TMPDIR or /tmp)
#   FOXYCAT_KEEP=1     keep the scratch directory after success/failure
set -euo pipefail

META_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
REPO_ROOT=${FOXYCAT_REPO_ROOT:-$(cd "$META_DIR/.." && pwd)}
PROFILE=${FOXYCAT_PROFILE:-release}
TEST_BASE=${FOXYCAT_TEST_DIR:-${TMPDIR:-/tmp}}
KEEP=${FOXYCAT_KEEP:-0}

BIN_PATH="$REPO_ROOT/foxycat-wm/target/$PROFILE/foxycat-wm"
SHELL_BIN="$REPO_ROOT/foxycat-shell/target/$PROFILE/foxycat-shell"
PORTAL_BIN="$REPO_ROOT/foxycat-portal/target/$PROFILE/foxycat-portal"
FILES_BIN="$REPO_ROOT/foxycat-files/target/$PROFILE/foxycat-files"
TERMINAL_BIN="$REPO_ROOT/foxycat-terminal/target/$PROFILE/foxycat-terminal"

for bin in "$BIN_PATH" "$SHELL_BIN" "$PORTAL_BIN" "$FILES_BIN" "$TERMINAL_BIN"; do
    if [[ ! -x "$bin" ]]; then
        echo "nested-session: missing binary: $bin" >&2
        echo "build the sibling repositories first or set FOXYCAT_PROFILE=debug" >&2
        exit 1
    fi
done

if [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
    echo "nested-session: WAYLAND_DISPLAY is required for the nested winit backend" >&2
    exit 1
fi
HOST_RUNTIME=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
HOST_DISPLAY=${WAYLAND_DISPLAY}
HOST_WAYLAND="$HOST_DISPLAY"
if [[ "$HOST_DISPLAY" != /* ]]; then
    HOST_WAYLAND="$HOST_RUNTIME/$HOST_DISPLAY"
fi
if [[ ! -S "$HOST_WAYLAND" ]]; then
    echo "nested-session: host Wayland socket not found: $HOST_WAYLAND" >&2
    exit 1
fi

BASE=$(mktemp -d "$TEST_BASE/foxycat-nested-session.XXXXXX")
chmod 700 "$BASE"
RUNTIME="$BASE/run"
CONFIG="$BASE/config"
STATE="$BASE/state"
CACHE="$BASE/cache"
DATA="$BASE/data"
HOME_DIR="$BASE/home"
STAGE="$BASE/stage"
WRAPPER_BIN="$BASE/bin"
for dir in "$RUNTIME" "$CONFIG" "$STATE" "$CACHE" "$DATA" "$HOME_DIR" "$STAGE" "$WRAPPER_BIN"; do
    mkdir -p "$dir"
done
chmod 700 "$RUNTIME"
ln -s "$HOST_WAYLAND" "$RUNTIME/wayland-host"

WM_PID=""
BUS_PID=""
PORTAL_PID=""
FRONTEND_PID=""
APP_PIDS=()
cleanup() {
    local status=$?
    set +e
    for pid in "${APP_PIDS[@]:-}"; do
        kill "$pid" 2>/dev/null
    done
    if [[ -n "$FRONTEND_PID" ]]; then
        kill "$FRONTEND_PID" 2>/dev/null
    fi
    if [[ -n "$PORTAL_PID" ]]; then
        kill "$PORTAL_PID" 2>/dev/null
    fi
    if [[ -n "$WM_PID" ]]; then
        kill "$WM_PID" 2>/dev/null
    fi
    if [[ -n "$BUS_PID" ]]; then
        kill "$BUS_PID" 2>/dev/null
    fi
    wait 2>/dev/null
    if [[ "$KEEP" != "1" ]]; then
        rm -rf "$BASE"
    else
        echo "nested-session: kept $BASE"
    fi
    exit $status
}
trap cleanup EXIT INT TERM

# Stage portal packaging files so xdg-desktop-portal descriptors/configuration
# and D-Bus activation point at the packaged layout, with the transient Exec
# redirected to the staged binary for this unprivileged test.
make -s -C "$REPO_ROOT/foxycat-portal" install-files DESTDIR="$STAGE" PREFIX=/usr
install -Dm755 "$PORTAL_BIN" "$STAGE/usr/libexec/foxycat-portal"
sed -i "s|^Exec=.*|Exec=$STAGE/usr/libexec/foxycat-portal|" \
    "$STAGE/usr/share/dbus-1/services/org.freedesktop.impl.portal.desktop.foxycat.service"

cat > "$BASE/bus.conf" <<BUS
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=$(dirname "$BASE")</listen>
  <auth>EXTERNAL</auth>
  <servicedir>$STAGE/usr/share/dbus-1/services</servicedir>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
BUS
mapfile -t BUS_INFO < <(
    env HOME="$HOME_DIR" XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" \
        XDG_CACHE_HOME="$CACHE" XDG_DATA_HOME="$DATA" \
        XDG_DATA_DIRS="$STAGE/usr/share:/usr/share" \
        XDG_CURRENT_DESKTOP=FoxyCat XDG_SESSION_TYPE=wayland \
        dbus-daemon --fork --print-address=1 --print-pid=1 --config-file="$BASE/bus.conf"
)
BUS_ADDRESS=${BUS_INFO[0]}
BUS_PID=${BUS_INFO[1]}
if [[ -z "$BUS_ADDRESS" || -z "$BUS_PID" ]]; then
    echo "nested-session: failed to start private D-Bus daemon" >&2
    exit 1
fi

# Wrap the real shell so the test can inspect the environment the compositor
# exported to session children, then exec the real shell (preserving its PID
# for the logout/shutdown check).
cat > "$WRAPPER_BIN/foxycat-shell" <<WRAPPER
#!/bin/sh
{
    echo "XDG_SESSION_TYPE=\${XDG_SESSION_TYPE:-}"
    echo "XDG_CURRENT_DESKTOP=\${XDG_CURRENT_DESKTOP:-}"
    echo "WAYLAND_DISPLAY=\${WAYLAND_DISPLAY:-}"
    echo "DISPLAY=\${DISPLAY:-}"
    echo "XDG_RUNTIME_DIR=\${XDG_RUNTIME_DIR:-}"
} > "$BASE/shell-env.txt"
echo \$\$ > "$BASE/shell.pid"
exec "$SHELL_BIN" "\$@"
WRAPPER
chmod +x "$WRAPPER_BIN/foxycat-shell"
# Isolated fake audio helper so nested smoke runs never touch host PipeWire.
cat > "$WRAPPER_BIN/wpctl" <<'WPCTL'
#!/bin/sh
case "$1" in
    get-volume) echo "Volume: 0.50" ;;
esac
WPCTL
chmod +x "$WRAPPER_BIN/wpctl"
mkdir -p "$BASE/demo"
printf 'hello from nested FoxyCat session\n' > "$BASE/demo/notes.txt"

# Point the shell's optional system-bus status workers at a private unused
# socket so nested smoke runs never touch the host NetworkManager/BlueZ/logind.
SYSTEM_BUS_ADDRESS="unix:path=$BASE/no-system-bus"

# Intentionally inherit a non-FoxyCat desktop identity/session type to prove
# the compositor exports the correct session environment for normal sessions.
env -u DISPLAY \
    XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="wayland-host" DISPLAY= \
    DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
    DBUS_SYSTEM_BUS_ADDRESS="$SYSTEM_BUS_ADDRESS" \
    XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" XDG_CACHE_HOME="$CACHE" \
    XDG_DATA_HOME="$DATA" XDG_DATA_DIRS="$STAGE/usr/share:/usr/share" \
    HOME="$HOME_DIR" LANG=C.UTF-8 XDG_CURRENT_DESKTOP=OtherDesktop \
    XDG_SESSION_TYPE=x11 XDG_SESSION_DESKTOP=other DESKTOP_SESSION=other \
    PATH="$WRAPPER_BIN:$STAGE/usr/bin:$PATH" \
    RUST_LOG="info,foxycat_shell=error,foxycat_wm=warn" \
    "$BIN_PATH" --winit > "$BASE/wm.log" 2>&1 &
WM_PID=$!

for _ in $(seq 1 200); do
    if grep -q "compositor listening" "$BASE/wm.log" 2>/dev/null; then
        break
    fi
    if ! kill -0 "$WM_PID" 2>/dev/null; then
        echo "nested-session: compositor exited early" >&2
        cat "$BASE/wm.log" >&2
        exit 1
    fi
    sleep 0.1
done
grep -q "compositor listening" "$BASE/wm.log" || {
    echo "nested-session: compositor did not become ready" >&2
    cat "$BASE/wm.log" >&2
    exit 1
}

for _ in $(seq 1 200); do
    [[ -s "$BASE/shell-env.txt" && -s "$BASE/shell.pid" ]] && break
    sleep 0.1
done
if [[ ! -s "$BASE/shell-env.txt" ]]; then
    echo "nested-session: shell did not start" >&2
    cat "$BASE/wm.log" >&2
    exit 1
fi

env_from_shell() {
    sed -n "s/^$1=//p" "$BASE/shell-env.txt"
}
[[ "$(env_from_shell XDG_SESSION_TYPE)" == "wayland" ]] || {
    echo "nested-session: XDG_SESSION_TYPE=$(env_from_shell XDG_SESSION_TYPE)" >&2
    exit 1
}
[[ "$(env_from_shell XDG_CURRENT_DESKTOP)" == "FoxyCat" ]] || {
    echo "nested-session: XDG_CURRENT_DESKTOP=$(env_from_shell XDG_CURRENT_DESKTOP)" >&2
    exit 1
}
[[ "$(env_from_shell XDG_RUNTIME_DIR)" == "$RUNTIME" ]] || {
    echo "nested-session: XDG_RUNTIME_DIR mismatch" >&2
    exit 1
}
NESTED_DISPLAY=$(env_from_shell WAYLAND_DISPLAY)
[[ -S "$RUNTIME/$NESTED_DISPLAY" ]] || {
    echo "nested-session: nested WAYLAND_DISPLAY missing: $NESTED_DISPLAY" >&2
    exit 1
}
SHELL_PID=$(cat "$BASE/shell.pid")

bus_name_owner() {
    DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" gdbus call --session \
        --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.GetNameOwner "$1" 2>/dev/null
}
for name in org.foxycat.Shell1 org.freedesktop.Notifications; do
    ready=0
    for _ in $(seq 1 150); do
        if bus_name_owner "$name" >/dev/null; then
            ready=1
            break
        fi
        sleep 0.1
    done
    if [[ "$ready" != "1" ]]; then
        echo "nested-session: shell did not own $name" >&2
        cat "$BASE/wm.log" >&2
        exit 1
    fi
done

# Direct call to the backend name exercises the installed D-Bus activation
# service file: dbus-daemon starts the staged portal binary on demand.
SETTINGS_OUTPUT=$(env DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
    XDG_CURRENT_DESKTOP=FoxyCat XDG_SESSION_TYPE=wayland \
    XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="$NESTED_DISPLAY" \
    HOME="$HOME_DIR" XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" \
    XDG_CACHE_HOME="$CACHE" XDG_DATA_HOME="$DATA" \
    gdbus call --session \
    --dest org.freedesktop.impl.portal.desktop.foxycat \
    --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.impl.portal.Settings.Read \
    org.freedesktop.appearance color-scheme)
if [[ "$SETTINGS_OUTPUT" != *"uint32 1"* && "$SETTINGS_OUTPUT" != *"<1>"* ]]; then
    echo "nested-session: unexpected portal Settings.Read result: $SETTINGS_OUTPUT" >&2
    cat "$BASE/wm.log" >&2
    exit 1
fi
PORTAL_OWNER=$(bus_name_owner org.freedesktop.impl.portal.desktop.foxycat || true)
if [[ -n "$PORTAL_OWNER" ]]; then
    PORTAL_PID=$(DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" gdbus call --session \
        --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
        --method org.freedesktop.DBus.GetConnectionUnixProcessID \
        org.freedesktop.impl.portal.desktop.foxycat 2>/dev/null |
        grep -oE '[0-9]+' | head -1 || true)
fi

# Exercise the public xdg-desktop-portal frontend routing when installed:
# XDG_CURRENT_DESKTOP=FoxyCat must select foxycat-portals.conf / foxycat.portal
# and answer Settings through the D-Bus-activated FoxyCat backend.
FRONTEND_BIN=""
for candidate in /usr/libexec/xdg-desktop-portal /usr/lib/xdg-desktop-portal; do
    if [[ -x "$candidate" ]]; then
        FRONTEND_BIN="$candidate"
        break
    fi
done
if [[ -n "$FRONTEND_BIN" ]]; then
    mkdir -p "$BASE/config-dirs"
    env DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
        XDG_CURRENT_DESKTOP=FoxyCat XDG_SESSION_TYPE=wayland \
        XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="$NESTED_DISPLAY" \
        HOME="$HOME_DIR" XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" \
        XDG_CONFIG_DIRS="$BASE/config-dirs" \
        XDG_CACHE_HOME="$CACHE" XDG_DATA_HOME="$DATA" \
        XDG_DATA_DIRS="$STAGE/usr/share:/usr/share" \
        RUST_LOG="warn" \
        "$FRONTEND_BIN" > "$BASE/portal-frontend.log" 2>&1 &
    FRONTEND_PID=$!
    ready=0
    for _ in $(seq 1 100); do
        if bus_name_owner org.freedesktop.portal.Desktop >/dev/null; then
            ready=1
            break
        fi
        sleep 0.1
    done
    if [[ "$ready" != "1" ]]; then
        echo "nested-session: xdg-desktop-portal frontend did not start" >&2
        cat "$BASE/portal-frontend.log" >&2
        exit 1
    fi
    PUBLIC_SETTINGS=$(DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" gdbus call --session \
        --dest org.freedesktop.portal.Desktop \
        --object-path /org/freedesktop/portal/desktop \
        --method org.freedesktop.portal.Settings.Read \
        org.freedesktop.appearance color-scheme)
    if [[ "$PUBLIC_SETTINGS" != *"uint32 1"* && "$PUBLIC_SETTINGS" != *"<1>"* ]]; then
        echo "nested-session: unexpected frontend Settings.Read result: $PUBLIC_SETTINGS" >&2
        cat "$BASE/portal-frontend.log" >&2
        exit 1
    fi
fi

# Launch both first-party apps inside the nested session and confirm the
# compositor registers them as managed toplevels over IPC.
env XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="$NESTED_DISPLAY" \
    DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
    XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" XDG_CACHE_HOME="$CACHE" \
    XDG_DATA_HOME="$DATA" XDG_DATA_DIRS="$STAGE/usr/share:/usr/share" \
    HOME="$HOME_DIR" LANG=C.UTF-8 XDG_CURRENT_DESKTOP=FoxyCat \
    XDG_SESSION_TYPE=wayland FOXYCAT_FILES_OPENER=/bin/true \
    "$FILES_BIN" "$BASE/demo" > "$BASE/files.log" 2>&1 &
FILES_PID=$!
APP_PIDS+=("$FILES_PID")
env XDG_RUNTIME_DIR="$RUNTIME" WAYLAND_DISPLAY="$NESTED_DISPLAY" \
    DBUS_SESSION_BUS_ADDRESS="$BUS_ADDRESS" \
    XDG_CONFIG_HOME="$CONFIG" XDG_STATE_HOME="$STATE" XDG_CACHE_HOME="$CACHE" \
    XDG_DATA_HOME="$DATA" XDG_DATA_DIRS="$STAGE/usr/share:/usr/share" \
    HOME="$HOME_DIR" LANG=C.UTF-8 XDG_CURRENT_DESKTOP=FoxyCat \
    XDG_SESSION_TYPE=wayland \
    "$TERMINAL_BIN" -e /bin/sleep 30 > "$BASE/terminal.log" 2>&1 &
TERMINAL_PID=$!
APP_PIDS+=("$TERMINAL_PID")

# XWayland smoke (FR-SYS-009): map a real X11 client using the DISPLAY exported
# by the nested compositor and confirm it becomes a managed toplevel.
EXPECT_X11=0
NESTED_X11_DISPLAY=$(env_from_shell DISPLAY)
if [[ -n "$NESTED_X11_DISPLAY" ]] && python3 -c 'import Xlib' >/dev/null 2>&1; then
    env -u WAYLAND_DISPLAY -u XAUTHORITY XDG_RUNTIME_DIR="$RUNTIME" \
        DISPLAY="$NESTED_X11_DISPLAY" HOME="$HOME_DIR" \
        LANG=C.UTF-8 python3 - > "$BASE/x11.log" 2>&1 <<'PY' &
import sys
import time
from Xlib import X, display

d = display.Display(sys.argv[1] if len(sys.argv) > 1 else None)
screen = d.screen()
win = screen.root.create_window(
    100,
    100,
    320,
    200,
    0,
    screen.root_depth,
    X.InputOutput,
    X.CopyFromParent,
    background_pixel=screen.white_pixel,
    event_mask=X.StructureNotifyMask | X.ExposureMask,
)
win.set_wm_name("FoxyCat X11 smoke")
win.change_property(
    d.intern_atom("_NET_WM_NAME"),
    d.intern_atom("UTF8_STRING"),
    8,
    "FoxyCat X11 smoke".encode(),
)
win.set_wm_class("foxycat-x11-smoke", "Foxycat")
win.map()
d.sync()
time.sleep(30)
PY
    X11_PID=$!
    APP_PIDS+=("$X11_PID")
    EXPECT_X11=1
fi

EXPECT_X11="$EXPECT_X11" python3 - "$RUNTIME/foxycat/wm.sock" <<'PY'
import json, os, socket, struct, sys, time
sock_path = sys.argv[1]
deadline = time.monotonic() + 12
want = {"foxycat-files", "foxycat-terminal"}
want_titles = set()
if os.environ.get("EXPECT_X11") == "1":
    want_titles.add("FoxyCat X11 smoke")
seen = set()
seen_titles = set()
while time.monotonic() < deadline:
    try:
        sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        sock.settimeout(2.0)
        sock.connect(sock_path)
        def send(obj):
            payload = json.dumps(obj, separators=(",", ":")).encode()
            sock.sendall(struct.pack(">I", len(payload)) + payload)
        def recv_exact(n):
            data = b""
            while len(data) < n:
                chunk = sock.recv(n - len(data))
                if not chunk:
                    raise EOFError
                data += chunk
            return data
        send({"type": "hello", "protocol_version": 1,
              "client": "nested-session-test", "client_version": "0.1.0"})
        while True:
            (length,) = struct.unpack(">I", recv_exact(4))
            msg = json.loads(recv_exact(length))
            if msg.get("type") == "snapshot":
                toplevels = msg.get("toplevels", [])
                seen = {t.get("app_id", "") for t in toplevels}
                seen_titles = {t.get("title", "") for t in toplevels}
                break
        sock.close()
    except Exception:
        pass
    if want <= seen and want_titles <= seen_titles:
        break
    time.sleep(0.15)
if not want <= seen or not want_titles <= seen_titles:
    raise SystemExit(
        f"nested-session: missing toplevels, saw apps={sorted(seen)} titles={sorted(seen_titles)}"
    )
print("nested-session: toplevels", sorted(seen), "titles", sorted(seen_titles))
PY

for pid in "${APP_PIDS[@]}"; do
    kill "$pid" 2>/dev/null || true
done
wait "${APP_PIDS[@]}" 2>/dev/null || true
APP_PIDS=()

kill -TERM "$WM_PID"
WM_STATUS=0
wait "$WM_PID" || WM_STATUS=$?
WM_PID=""
if [[ "$WM_STATUS" -ne 0 ]]; then
    echo "nested-session: compositor SIGTERM exit status $WM_STATUS" >&2
    cat "$BASE/wm.log" >&2
    exit 1
fi
for _ in $(seq 1 30); do
    if ! kill -0 "$SHELL_PID" 2>/dev/null; then
        break
    fi
    sleep 0.1
done
if kill -0 "$SHELL_PID" 2>/dev/null; then
    echo "nested-session: shell child survived compositor shutdown" >&2
    exit 1
fi

echo "NESTED SESSION SMOKE PASS"
