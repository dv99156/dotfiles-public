#!/usr/bin/env python3
"""
Single-connection multiplexed SSH client + Windows clipboard FIFO bridge using AsyncSSH.
Compatible with Python 3.8+ and AsyncSSH 2.x.
Supports automatic password retrieval via Windows Credential Manager (keyring),
RSSH_PASSWORD env var, or interactive prompt fallback.
"""

import asyncio
import base64
import ctypes
import getpass
import msvcrt
import os
import shutil
import signal
import sys
import time
import traceback
from typing import Any, Dict, List, Optional, Sequence, Tuple

try:
    import asyncssh
except ImportError as exc:
    print(
        f"Error: asyncssh is not installed in {sys.executable}: {exc}", file=sys.stderr
    )
    sys.exit(1)

try:
    import keyring  # Optional: uses Windows Credential Manager when installed
except ImportError:
    keyring = None

SERVICE_NAME = "rssh_async"

REMOTE_FIFO_LOOP = r"""
set -eu
state_dir="$HOME/.local/state/winclip"
mkdir -p "$state_dir"
chmod 700 "$state_dir"

req="$state_dir/req.fifo"
res="$state_dir/res.fifo"
[ -p "$req" ] || mkfifo -m 600 "$req"
[ -p "$res" ] || mkfifo -m 600 "$res"

while true; do
  if IFS= read -r _ < "$req"; then
    printf "GET\n"
    if IFS= read -r b64; then
      printf "%s" "$b64" | base64 -d > "$res"
    fi
  fi
done
"""


def get_stored_password(account_key: str, reset: bool = False) -> Optional[str]:
    """Retrieve password from RSSH_PASSWORD env var or Windows Credential Manager."""
    env_pw = os.environ.get("RSSH_PASSWORD")
    if env_pw and not reset:
        return env_pw

    if keyring is not None:
        if reset:
            try:
                keyring.delete_password(SERVICE_NAME, account_key)
            except Exception:
                pass
            return None
        try:
            return keyring.get_password(SERVICE_NAME, account_key)
        except Exception:
            return None
    return None


def save_stored_password(account_key: str, password: str) -> None:
    """Persist password in Windows Credential Manager if keyring is available."""
    if keyring is not None and password:
        try:
            keyring.set_password(SERVICE_NAME, account_key, password)
        except Exception as exc:
            print(
                f"Warning: could not save password to Credential Manager: {exc}",
                file=sys.stderr,
            )


def read_secret_win32(prompt: str) -> str:
    """Read a secret line from the Windows console without echo."""
    sys.stdout.flush()
    sys.stderr.flush()
    return getpass.getpass(prompt)


def read_visible_win32(prompt: str) -> str:
    """Read an echoed line cleanly from the Windows console."""
    sys.stdout.write(prompt)
    sys.stdout.flush()
    return sys.stdin.readline().rstrip("\r\n")


def get_windows_clipboard_utf8() -> bytes:
    """Read CF_UNICODETEXT from the Win32 clipboard and normalize CRLF -> LF."""
    user32 = ctypes.windll.user32
    kernel32 = ctypes.windll.kernel32

    user32.OpenClipboard.argtypes = [ctypes.c_void_p]
    user32.OpenClipboard.restype = ctypes.c_bool
    user32.GetClipboardData.argtypes = [ctypes.c_uint]
    user32.GetClipboardData.restype = ctypes.c_void_p
    user32.CloseClipboard.restype = ctypes.c_bool
    kernel32.GlobalLock.argtypes = [ctypes.c_void_p]
    kernel32.GlobalLock.restype = ctypes.c_void_p
    kernel32.GlobalUnlock.argtypes = [ctypes.c_void_p]
    kernel32.GlobalUnlock.restype = ctypes.c_bool

    CF_UNICODETEXT = 13
    for _ in range(10):
        if user32.OpenClipboard(None):
            try:
                handle = user32.GetClipboardData(CF_UNICODETEXT)
                if not handle:
                    return b""
                ptr = kernel32.GlobalLock(handle)
                if not ptr:
                    return b""
                try:
                    text = ctypes.wstring_at(ptr)
                    return text.replace("\r\n", "\n").encode("utf-8")
                finally:
                    kernel32.GlobalUnlock(handle)
            finally:
                user32.CloseClipboard()
        time.sleep(0.02)
    return b""


class ConsoleState:
    """Manage Win32 console VT processing and raw input mode safely."""

    def __init__(self) -> None:
        self.kernel32 = ctypes.windll.kernel32
        self.h_out = self.kernel32.GetStdHandle(-11)
        self.h_in = self.kernel32.GetStdHandle(-10)
        self.orig_out = ctypes.c_ulong()
        self.orig_in = ctypes.c_ulong()
        self.kernel32.GetConsoleMode(self.h_out, ctypes.byref(self.orig_out))
        self.kernel32.GetConsoleMode(self.h_in, ctypes.byref(self.orig_in))

    def enter_raw(self) -> None:
        self.kernel32.SetConsoleMode(self.h_out, self.orig_out.value | 0x0004)
        raw_in = (self.orig_in.value & ~(0x0001 | 0x0002 | 0x0004)) | 0x0200
        self.kernel32.SetConsoleMode(self.h_in, raw_in)

    def restore(self) -> None:
        self.kernel32.SetConsoleMode(self.h_out, self.orig_out.value)
        self.kernel32.SetConsoleMode(self.h_in, self.orig_in.value)


def make_client_factory(account_key: str, initial_secret: Optional[str]):
    """Bind the credential lookup key and preloaded secret into the SSHClient class."""

    class InteractiveClient(asyncssh.SSHClient):
        _kbdint_attempts: int = 0
        _password_attempts: int = 0
        _secret: Optional[str] = initial_secret
        _prompted_new: bool = False

        def connection_made(self, conn: asyncssh.SSHClientConnection) -> None:
            self._kbdint_attempts = 0
            self._password_attempts = 0
            self._secret = initial_secret
            self._prompted_new = False

        def auth_completed(self) -> None:
            if self._prompted_new and self._secret:
                save_stored_password(account_key, self._secret)

        def _resolve_secret(self, prompt: str) -> str:
            if self._secret is None:
                self._secret = read_secret_win32(prompt)
                self._prompted_new = True
            return self._secret

        def kbdint_auth_requested(self) -> Optional[str]:
            if self._kbdint_attempts >= 3:
                return None
            self._kbdint_attempts += 1
            return ""

        def kbdint_challenge_received(
            self,
            name: str,
            instructions: str,
            lang: str,
            prompts: Sequence[Tuple[str, bool]],
        ) -> List[str]:
            if name:
                print(name, flush=True)
            if instructions:
                print(instructions, flush=True)
            if not prompts:
                return []

            responses: List[str] = []
            for prompt, echo in prompts:
                if echo:
                    responses.append(read_visible_win32(prompt))
                else:
                    # If stored password failed on round 1, fall back to interactive prompt
                    if self._kbdint_attempts > 1 and not self._prompted_new:
                        self._secret = None
                    responses.append(self._resolve_secret(prompt))
            return responses

        def password_auth_requested(self) -> Optional[str]:
            if self._password_attempts >= 2:
                return None
            self._password_attempts += 1
            if self._password_attempts > 1 and not self._prompted_new:
                self._secret = None
            return self._resolve_secret("Password: ")

    return InteractiveClient


async def clipboard_worker(conn: asyncssh.SSHClientConnection) -> None:
    """Channel 2: Background FIFO bridge over the same authenticated AsyncSSH connection."""
    async with conn.create_process("sh -s", encoding=None) as proc:
        proc.stdin.write(REMOTE_FIFO_LOOP.encode("utf-8"))
        proc.stdin.write_eof()

        while True:
            line = await proc.stdout.readline()
            if not line:
                break
            if line.strip() == b"GET":
                clip_bytes = get_windows_clipboard_utf8()
                b64 = base64.b64encode(clip_bytes) + b"\n"
                proc.stdin.write(b64)
                await proc.stdin.drain()


async def interactive_shell(conn: asyncssh.SSHClientConnection) -> None:
    """Channel 1: Foreground interactive PTY shell with dynamic resize tracking."""
    cols, rows = shutil.get_terminal_size((120, 30))
    console = ConsoleState()
    console.enter_raw()

    try:
        async with conn.create_process(
            term_type=os.environ.get("TERM", "xterm-256color"),
            term_size=(cols, rows),
            encoding=None,
        ) as proc:
            stop_event = asyncio.Event()

            async def pump_stdout() -> None:
                out = sys.stdout.buffer
                while not stop_event.is_set():
                    data = await proc.stdout.read(4096)
                    if not data:
                        break
                    out.write(data)
                    out.flush()
                stop_event.set()

            async def watch_resize() -> None:
                last_size = (cols, rows)
                while not stop_event.is_set():
                    cur_size = shutil.get_terminal_size(last_size)
                    if cur_size != last_size:
                        last_size = cur_size
                        proc.change_terminal_size(cur_size[0], cur_size[1])
                    await asyncio.sleep(0.25)

            async def pump_stdin() -> None:
                keymap = {
                    b"H": b"\x1b[A",  # Up
                    b"P": b"\x1b[B",  # Down
                    b"M": b"\x1b[C",  # Right
                    b"K": b"\x1b[D",  # Left
                    b"G": b"\x1b[H",  # Home
                    b"O": b"\x1b[F",  # End
                    b"S": b"\x1b[3~",  # Delete
                    b"I": b"\x1b[5~",  # PageUp
                    b"Q": b"\x1b[6~",  # PageDown
                }
                while not stop_event.is_set():
                    if msvcrt.kbhit():
                        ch = msvcrt.getch()
                        if ch in (b"\x00", b"\xe0") and msvcrt.kbhit():
                            seq = keymap.get(msvcrt.getch())
                            if seq:
                                proc.stdin.write(seq)
                                await proc.stdin.drain()
                            continue
                        proc.stdin.write(ch)
                        await proc.stdin.drain()
                    else:
                        await asyncio.sleep(0.005)

            tasks = [
                asyncio.create_task(pump_stdout()),
                asyncio.create_task(watch_resize()),
                asyncio.create_task(pump_stdin()),
            ]
            await stop_event.wait()
            for t in tasks:
                t.cancel()
    finally:
        console.restore()


async def run(target: str, debug: bool = False, reset_pw: bool = False) -> None:
    if debug:
        asyncssh.set_debug_level(2)

    user: Optional[str] = None
    port: Optional[int] = None
    host = target

    if "@" in host:
        user, host = host.split("@", 1)
    if ":" in host:
        host, port_str = host.rsplit(":", 1)
        port = int(port_str)

    account_key = f"{user or os.environ.get('USERNAME', 'default')}@{host}"
    stored_secret = get_stored_password(account_key, reset=reset_pw)

    ssh_config_path = os.path.expanduser("~/.ssh/config")
    connect_kwargs: Dict[str, Any] = {
        "client_factory": make_client_factory(account_key, stored_secret),
        "keepalive_interval": 30,
        "known_hosts": None,
    }
    if os.path.exists(ssh_config_path):
        connect_kwargs["config"] = ssh_config_path
    if user:
        connect_kwargs["username"] = user
    if port:
        connect_kwargs["port"] = port

    print(f"Connecting to {account_key}...", flush=True)

    async with asyncssh.connect(host, **connect_kwargs) as conn:
        clip_task = asyncio.create_task(clipboard_worker(conn))
        try:
            await interactive_shell(conn)
        finally:
            clip_task.cancel()


def main() -> None:
    flags = {"--debug", "--reset-pw"}
    args = [a for a in sys.argv[1:] if a not in flags]
    debug_flag = "--debug" in sys.argv[1:]
    reset_flag = "--reset-pw" in sys.argv[1:]

    if not args:
        print(
            "Usage: python rssh_async.py [--debug] [--reset-pw] [user@]host[:port]",
            file=sys.stderr,
        )
        sys.exit(1)

    signal.signal(signal.SIGINT, signal.SIG_IGN)
    try:
        asyncio.run(run(args[0], debug=debug_flag, reset_pw=reset_flag))
    except asyncssh.PermissionDenied as exc:
        print(f"\nAuthentication rejected: {exc}", file=sys.stderr)
        sys.exit(1)
    except Exception:
        traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()
