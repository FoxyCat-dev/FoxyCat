#!/usr/bin/env python3
"""Nested greetd -> foxycat-dm -> session request smoke test.

Implements a private mock greetd socket and drives the real greeter under
`foxycat-wm --greeter --winit` on a host X11 display (XTest pointer/keyboard),
covering SPEC-SYS-001 FR-SYS-001/FR-SYS-004, SPEC-DM-001 FR-DM-001/FR-DM-009..014,
and FR-WM-007.

Environment overrides:
  FOXYCAT_REPO_ROOT  parent directory containing foxycat-* repositories
  FOXYCAT_PROFILE    target profile (release by default; debug for local runs)
  FOXYCAT_TEST_DIR   scratch directory base (default $TMPDIR or /tmp)
  FOXYCAT_KEEP=1     keep the scratch directory after the run
"""
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from Xlib import X, XK, display
from Xlib.ext import xtest

META_DIR = Path(__file__).resolve().parent.parent
REPO_ROOT = Path(os.environ.get("FOXYCAT_REPO_ROOT", META_DIR.parent))
PROFILE = os.environ.get("FOXYCAT_PROFILE", "release")
TEST_BASE = os.environ.get("FOXYCAT_TEST_DIR", os.environ.get("TMPDIR", "/tmp"))
KEEP = os.environ.get("FOXYCAT_KEEP", "0") == "1"

WM = REPO_ROOT / "foxycat-wm" / "target" / PROFILE / "foxycat-wm"
DM = REPO_ROOT / "foxycat-dm" / "target" / PROFILE / "foxycat-dm"
SESSION_ENTRY = REPO_ROOT / "foxycat-dm" / "packaging" / "foxycat.desktop"

PRIMARY = (255, 138, 31)


def recv_exact(conn, n):
    data = b""
    while len(data) < n:
        chunk = conn.recv(n - len(data))
        if not chunk:
            raise EOFError
        data += chunk
    return data


class MockGreetd(threading.Thread):
    def __init__(self, path):
        super().__init__(daemon=True)
        self.path = Path(path)
        self.messages = []
        self.lock = threading.Lock()
        self.stop_event = threading.Event()
        self.server = None

    def run(self):
        try:
            self.path.unlink()
        except FileNotFoundError:
            pass
        self.server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.server.bind(str(self.path))
        self.server.listen(4)
        self.server.settimeout(0.2)
        while not self.stop_event.is_set():
            try:
                conn, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            try:
                while not self.stop_event.is_set():
                    length = struct.unpack("=I", recv_exact(conn, 4))[0]
                    raw = recv_exact(conn, length)
                    msg = json.loads(raw)
                    with self.lock:
                        self.messages.append(msg)

                    def send(obj):
                        payload = json.dumps(obj).encode()
                        conn.sendall(struct.pack("=I", len(payload)) + payload)

                    kind = msg.get("type")
                    if kind == "create_session":
                        send(
                            {
                                "type": "auth_message",
                                "auth_message_type": "secret",
                                "auth_message": "Password:",
                            }
                        )
                    elif kind in ("post_auth_message_response", "start_session", "cancel_session"):
                        send({"type": "success"})
                    else:
                        send(
                            {
                                "type": "error",
                                "error_type": "error",
                                "description": "unsupported mock request",
                            }
                        )
            except (EOFError, OSError):
                try:
                    conn.close()
                except Exception:
                    pass
            finally:
                try:
                    conn.close()
                except Exception:
                    pass

    def close(self):
        self.stop_event.set()
        if self.server is not None:
            try:
                self.server.close()
            except Exception:
                pass

    def has(self, kind, timeout=8.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            with self.lock:
                for msg in self.messages:
                    if msg.get("type") == kind:
                        return msg
            time.sleep(0.05)
        return None


def find_window_with_pid(dpy, root, pid):
    def walk(window):
        try:
            prop = window.get_full_property(
                dpy.intern_atom("_NET_WM_PID"), X.AnyPropertyType
            )
            if prop is not None and len(prop.value) > 0 and prop.value[0] == pid:
                return window
        except Exception:
            pass
        try:
            children = window.query_tree().children
        except Exception:
            return None
        for child in children:
            found = walk(child)
            if found is not None:
                return found
        return None

    return walk(root)


def capture_image(win, width, height):
    raw = win.get_image(0, 0, width, height, X.ZPixmap, 0xFFFFFFFF)
    return bytes(raw.data)


def orange_boxes(data, width, height):
    """Find contiguous orange (primary accent) button regions below the chrome."""
    points = []
    for y in range(120, height, 2):
        base = y * width * 4
        for x in range(0, width, 2):
            offset = base + x * 4
            b = data[offset]
            g = data[offset + 1]
            r = data[offset + 2]
            if r > 220 and 100 < g < 170 and b < 80:
                points.append((x, y))
    if not points:
        return []
    rows = sorted({y for _, y in points})
    groups = []
    start = prev = rows[0]
    for row in rows[1:]:
        if row > prev + 3:
            groups.append((start, prev))
            start = row
        prev = row
    groups.append((start, prev))
    boxes = []
    for top, bottom in groups:
        xs = [x for x, y in points if top <= y <= bottom]
        if len(xs) >= 25:
            boxes.append((min(xs), top, max(xs), bottom, len(xs)))
    return boxes


def find_input_field(data, width, height):
    """Locate the inset dark text input field (background token color)."""
    center = width // 2
    best = None
    y = 120
    while y < height:
        offset = (y * width + center) * 4
        b, g, r = data[offset], data[offset + 1], data[offset + 2]
        if abs(r - 11) <= 1 and abs(g - 13) <= 1 and abs(b - 18) <= 1:
            start = y
            while y < height:
                offset = (y * width + center) * 4
                b, g, r = data[offset], data[offset + 1], data[offset + 2]
                if not (abs(r - 11) <= 1 and abs(g - 13) <= 1 and abs(b - 18) <= 1):
                    break
                y += 1
            if y - start >= 12 and (best is None or y - start > best[1] - best[0]):
                best = (start, y)
        else:
            y += 1
    if best is None:
        return None
    return (center, (best[0] + best[1]) // 2)


def main():
    for binary in (WM, DM):
        if not binary.is_file() or not os.access(binary, os.X_OK):
            raise SystemExit(
                f"nested-greeter: missing binary {binary}; build the sibling repositories "
                "first or set FOXYCAT_PROFILE=debug"
            )
    if not SESSION_ENTRY.is_file():
        raise SystemExit(f"nested-greeter: missing session entry {SESSION_ENTRY}")
    if "DISPLAY" not in os.environ or not os.environ["DISPLAY"]:
        raise SystemExit("nested-greeter: DISPLAY is required for XTest input injection")

    base = Path(tempfile.mkdtemp(prefix="foxycat-nested-greeter.", dir=TEST_BASE))
    os.chmod(base, 0o700)
    runtime = base / "run"
    config = base / "config"
    state = base / "state"
    cache = base / "cache"
    data = base / "data"
    home = base / "home"
    sessions = data / "wayland-sessions"
    for directory in (runtime, config, state, cache, home, sessions):
        directory.mkdir(parents=True, exist_ok=True)
    os.chmod(runtime, 0o700)
    shutil.copy(SESSION_ENTRY, sessions / "foxycat.desktop")

    mock = MockGreetd(base / "greetd.sock")
    mock.start()
    wm_process = None
    dpy = None
    try:
        env = os.environ.copy()
        env.pop("WAYLAND_DISPLAY", None)
        env.update(
            {
                "XDG_RUNTIME_DIR": str(runtime),
                "DISPLAY": os.environ["DISPLAY"],
                "WINIT_UNIX_BACKEND": "x11",
                "XDG_SESSION_TYPE": "x11",
                "GREETD_SOCK": str(mock.path),
                "XDG_CONFIG_HOME": str(config),
                "XDG_STATE_HOME": str(state),
                "XDG_CACHE_HOME": str(cache),
                "XDG_DATA_HOME": str(data),
                "XDG_DATA_DIRS": "/usr/share",
                "XDG_CURRENT_DESKTOP": "FoxyCat",
                "LANG": "en_US.UTF-8",
                "HOME": str(home),
                "PATH": f"{DM.parent}:{env.get('PATH', '')}",
                "RUST_LOG": "info,foxycat_dm=warn,foxycat_wm=warn",
            }
        )
        wm_log = open(base / "wm.log", "w", encoding="utf-8")
        wm_process = subprocess.Popen(
            [str(WM), "--greeter", "--winit"],
            env=env,
            stdout=wm_log,
            stderr=subprocess.STDOUT,
        )

        deadline = time.monotonic() + 20
        wm_log_path = base / "wm.log"
        while time.monotonic() < deadline:
            if wm_log_path.exists() and "compositor listening" in wm_log_path.read_text(
                errors="replace"
            ):
                break
            if wm_process.poll() is not None:
                raise SystemExit(
                    f"nested-greeter: compositor exited early\n{wm_log_path.read_text(errors='replace')}"
                )
            time.sleep(0.1)
        else:
            raise SystemExit("nested-greeter: compositor did not become ready")

        dpy = display.Display()
        if not dpy.query_extension("XTEST"):
            raise SystemExit("nested-greeter: X11 XTEST extension unavailable")
        root = dpy.screen().root
        win = None
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline and win is None:
            win = find_window_with_pid(dpy, root, wm_process.pid)
            if win is None:
                time.sleep(0.1)
        if win is None:
            raise SystemExit("nested-greeter: winit window not found")
        time.sleep(0.6)
        win = find_window_with_pid(dpy, root, wm_process.pid) or win
        try:
            win.configure(stack_mode=X.Above)
            dpy.sync()
        except Exception:
            pass
        # Wait for the greeter UI to settle on the login card.
        time.sleep(2.2)
        geometry = win.get_geometry()
        width, height = geometry.width, geometry.height
        trans = root.translate_coords(win, 0, 0)
        ox, oy = trans.x, trans.y

        def move(x, y):
            xtest.fake_input(dpy, X.MotionNotify, x=ox + x, y=oy + y)
            dpy.sync()

        def click(x, y):
            move(x, y)
            time.sleep(0.08)
            xtest.fake_input(dpy, X.ButtonPress, 1)
            dpy.sync()
            time.sleep(0.05)
            xtest.fake_input(dpy, X.ButtonRelease, 1)
            dpy.sync()

        def focus():
            try:
                win.set_input_focus(X.RevertToParent, X.CurrentTime)
                dpy.sync()
            except Exception:
                pass

        def type_text(text):
            focus()
            for ch in text:
                keycode = dpy.keysym_to_keycode(XK.string_to_keysym(ch))
                xtest.fake_input(dpy, X.KeyPress, keycode)
                xtest.fake_input(dpy, X.KeyRelease, keycode)
                dpy.sync()
                time.sleep(0.03)

        # The nested test runs as the current login user, which the greeter
        # excludes from the account picker; use the manual "Other user" field.
        image = capture_image(win, width, height)
        field = find_input_field(image, width, height)
        if field is None:
            raise SystemExit("nested-greeter: username input field not found")
        click(*field)
        time.sleep(0.2)
        type_text("user")
        time.sleep(0.3)

        boxes = []
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            image = capture_image(win, width, height)
            boxes = [b for b in orange_boxes(image, width, height) if b[2] - b[0] > 320]
            if boxes:
                break
            time.sleep(0.15)
        if not boxes:
            raise SystemExit("nested-greeter: enabled Sign In button not found")
        sign_in = boxes[0]
        click((sign_in[0] + sign_in[2]) // 2, (sign_in[1] + sign_in[3]) // 2)

        create = mock.has("create_session", timeout=8)
        if create is None:
            raise SystemExit("nested-greeter: create_session was not sent to greetd")
        if create.get("username") != "user":
            raise SystemExit(f"nested-greeter: unexpected create_session: {create}")

        prompt_box = None
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            image = capture_image(win, width, height)
            boxes = [
                b
                for b in orange_boxes(image, width, height)
                if 150 <= b[2] - b[0] <= 320
            ]
            if boxes:
                prompt_box = boxes[0]
                break
            time.sleep(0.15)
        if prompt_box is None:
            raise SystemExit("nested-greeter: password prompt submit button not found")

        # Prompt input receives iced focus after the auth message; type a
        # password and submit it to exercise the secret-response path.
        time.sleep(0.25)
        type_text("secret")
        time.sleep(0.2)
        image = capture_image(win, width, height)
        boxes = [
            b
            for b in orange_boxes(image, width, height)
            if 150 <= b[2] - b[0] <= 320
        ]
        if not boxes:
            raise SystemExit("nested-greeter: submit button disappeared")
        submit = boxes[0]
        click((submit[0] + submit[2]) // 2, (submit[1] + submit[3]) // 2)

        response = mock.has("post_auth_message_response", timeout=8)
        if response is None or response.get("response") != "secret":
            raise SystemExit(f"nested-greeter: unexpected auth response: {response}")
        start = mock.has("start_session", timeout=8)
        if start is None:
            raise SystemExit("nested-greeter: start_session was not sent to greetd")
        expected_env = {
            "XDG_SESSION_TYPE=wayland",
            "XDG_SESSION_DESKTOP=foxycat",
            "DESKTOP_SESSION=foxycat",
            "XDG_CURRENT_DESKTOP=FoxyCat",
        }
        if start.get("cmd") != ["foxycat-wm"]:
            raise SystemExit(f"nested-greeter: unexpected start_session cmd: {start}")
        if not expected_env.issubset(set(start.get("env", []))):
            raise SystemExit(f"nested-greeter: incomplete start_session env: {start}")

        try:
            exit_code = wm_process.wait(timeout=8)
        except subprocess.TimeoutExpired:
            raise SystemExit("nested-greeter: compositor did not exit after start_session")
        if exit_code != 0:
            raise SystemExit(f"nested-greeter: greeter compositor exited with {exit_code}")
        print("NESTED GREETER LOGIN SMOKE PASS")
    finally:
        mock.close()
        if dpy is not None:
            try:
                dpy.close()
            except Exception:
                pass
        if wm_process is not None and wm_process.poll() is None:
            wm_process.terminate()
            try:
                wm_process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                wm_process.kill()
        if KEEP:
            print(f"nested-greeter: kept {base}")
        else:
            shutil.rmtree(base, ignore_errors=True)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(130)
