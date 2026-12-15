#!/usr/bin/env python3
"""
AsyncSSH client for RHEL hosts enforcing MaxSessions 1:
  - Interactive PTY shell (`rssh user@host`)
  - Single persistent per-host background clipboard FIFO daemon (`--clip-daemon`)
    spawned automatically via pythonw.exe (no extra terminal window)
  - Direct SFTP upload/download (`--put` / `--get`)
  - Credential caching via Windows Credential Manager (`keyring`)

Compatible with Python 3.8+ and AsyncSSH 2.x.
"""

import asyncio
import base64
import ctypes
import getpass
import msvcrt
import os
import re
import shutil
import signal
import subprocess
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

EXT_KEYMAP = {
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


def get_state_dir() -> str:
    base = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    path = os.path.join(base, "rssh_async")
    os.makedirs(path, exist_ok=True)
    return path


def get_pid_file(account_key: str) -> str:
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", account_key.lower())
    return os.path.join(get_state_dir(), f"clip_{safe}.pid")


def is_pid_running(pid: int) -> bool:
    if pid <= 0:
        return False
    kernel32 = ctypes.windll.kernel32
    PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
    STILL_ACTIVE = 259
    handle = kernel32.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
    if not handle:
        return False
    try:
        exit_code = ctypes.c_ulong()
        if kernel32.GetExitCodeProcess(handle, ctypes.byref(exit_code)):
            return exit_code.value == STILL_ACTIVE
        return False
    finally:
        kernel32.CloseHandle(handle)


def read_running_daemon_pid(account_key: str) -> Optional[int]:
    pid_file = get_pid_file(account_key)
    if not os.path.exists(pid_file):
        return None
    try:
        with open(pid_file, "r", encoding="utf-8") as fh:
            pid = int(fh.read().strip())
        if is_pid_running(pid):
            return pid
    except Exception:
        pass
    try:
        os.remove(pid_file)
    except OSError:
        pass
    return None


def stop_clip_daemon(account_key: str) -> None:
    pid = read_running_daemon_pid(account_key)
    pid_file = get_pid_file(account_key)
    if pid is None:
        print(f"No clipboard daemon running for {account_key}.")
        return
    kernel32 = ctypes.windll.kernel32
    PROCESS_TERMINATE = 0x0001
    handle = kernel32.OpenProcess(PROCESS_TERMINATE, False, pid)
    if handle:
        try:
            kernel32.TerminateProcess(handle, 0)
        finally:
            kernel32.CloseHandle(handle)
    try:
        os.remove(pid_file)
    except OSError:
        pass
    print(f"Stopped clipboard daemon for {account_key} (PID {pid}).")


def ensure_clip_daemon(target: str, account_key: str, has_secret: bool) -> None:
    """Spawn one detached background pythonw.exe clipboard daemon per host if not running."""
    if not has_secret:
        # Wait until password has been cached at least once so a windowless daemon won't hang on prompt
        return

    if read_running_daemon_pid(account_key) is not None:
        return

    py_exe = sys.executable
    py_dir = os.path.dirname(py_exe)
    pythonw = os.path.join(py_dir, "pythonw.exe")
    runner = pythonw if os.path.exists(pythonw) else py_exe
    script_path = os.path.abspath(__file__)

    DETACHED_PROCESS = 0x00000008
    CREATE_NEW_PROCESS_GROUP = 0x00000200
    CREATE_NO_WINDOW = 0x08000000

    try:
        proc = subprocess.Popen(
            [runner, script_path, "--clip-daemon", target],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=DETACHED_PROCESS
            | CREATE_NEW_PROCESS_GROUP
            | CREATE_NO_WINDOW,
            close_fds=True,
        )
        with open(get_pid_file(account_key), "w", encoding="utf-8") as fh:
            fh.write(str(proc.pid))
    except Exception as exc:
        print(
            f"Warning: could not start background clipboard daemon: {exc}",
            file=sys.stderr,
        )


def get_stored_password(account_key: str, reset: bool = False) -> Optional[str]:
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
    if keyring is not None and password:
        try:
            keyring.set_password(SERVICE_NAME, account_key, password)
        except Exception as exc:
            print(
                f"Warning: could not save password to Credential Manager: {exc}",
                file=sys.stderr,
            )


def read_secret_win32(prompt: str) -> str:
    sys.stdout.flush()
    sys.stderr.flush()
    return getpass.getpass(prompt)


def read_visible_win32(prompt: str) -> str:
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


def make_client_factory(
    account_key: str,
    initial_secret: Optional[str],
    headless: bool = False,
    on_authenticated: Optional[Any] = None,
):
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
            if on_authenticated is not None:
                on_authenticated(bool(self._secret))

        def _resolve_secret(self, prompt: str) -> Optional[str]:
            if self._secret is None:
                if headless:
                    return None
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
            if not headless:
                if name:
                    print(name, flush=True)
                if instructions:
                    print(instructions, flush=True)
            if not prompts:
                return []

            responses: List[str] = []
            for prompt, echo in prompts:
                if echo:
                    if headless:
                        return []
                    responses.append(read_visible_win32(prompt))
                else:
                    if self._kbdint_attempts > 1 and not self._prompted_new:
                        self._secret = None
                    sec = self._resolve_secret(prompt)
                    if sec is None:
                        return []
                    responses.append(sec)
            return responses

        def password_auth_requested(self) -> Optional[str]:
            if self._password_attempts >= 2:
                return None
            self._password_attempts += 1
            if self._password_attempts > 1 and not self._prompted_new:
                self._secret = None
            return self._resolve_secret("Password: ")

    return InteractiveClient


async def run_clip_daemon(target: str) -> None:
    """Dedicated single-channel background SSH connection serving the remote clipboard FIFO."""
    host, account_key, connect_kwargs, _ = build_connect_params(
        target, reset_pw=False, headless=True
    )
    pid_file = get_pid_file(account_key)
    with open(pid_file, "w", encoding="utf-8") as fh:
        fh.write(str(os.getpid()))

    try:
        while True:
            try:
                # Reload secret each reconnect cycle in case Credential Manager was updated
                _, _, connect_kwargs, has_secret = build_connect_params(
                    target, reset_pw=False, headless=True
                )
                if not has_secret:
                    return

                async with asyncssh.connect(host, **connect_kwargs) as conn:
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
            except asyncssh.PermissionDenied:
                # Password likely expired/changed; exit cleanly so next interactive login updates it
                return
            except Exception:
                await asyncio.sleep(5.0)
    finally:
        try:
            if os.path.exists(pid_file):
                with open(pid_file, "r", encoding="utf-8") as fh:
                    if fh.read().strip() == str(os.getpid()):
                        os.remove(pid_file)
        except OSError:
            pass


async def interactive_shell(conn: asyncssh.SSHClientConnection) -> None:
    """Single-channel interactive PTY shell with dynamic resize tracking."""
    cols, rows = shutil.get_terminal_size((120, 30))
    term = os.environ.get("TERM", "")
    if not term or term == "ms-terminal":
        term = "xterm-256color"

    console = ConsoleState()
    console.enter_raw()

    try:
        async with conn.create_process(
            term_type=term,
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
                while not stop_event.is_set():
                    if msvcrt.kbhit():
                        ch = msvcrt.getch()
                        if ch in (b"\x00", b"\xe0") and msvcrt.kbhit():
                            seq = EXT_KEYMAP.get(msvcrt.getch())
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


async def run_sftp(
    host: str,
    connect_kwargs: Dict[str, Any],
    op: str,
    src: str,
    dst: str,
) -> None:
    """Run SFTP put/get over a dedicated single-channel connection using stored credentials."""
    local_path = os.path.abspath(os.path.expanduser(src if op == "put" else dst))
    remote_path = dst if op == "put" else src

    async with asyncssh.connect(host, **connect_kwargs) as conn:
        async with conn.start_sftp_client() as sftp:
            if op == "put":
                if not os.path.exists(local_path):
                    raise FileNotFoundError(f"Local file not found: {local_path}")
                if remote_path.endswith("/"):
                    remote_path = remote_path + os.path.basename(local_path)
                await sftp.put(local_path, remote_path, preserve=True)
                print(f"Uploaded {local_path} -> {remote_path}")
            else:
                if os.path.isdir(local_path):
                    local_path = os.path.join(local_path, os.path.basename(remote_path))
                await sftp.get(remote_path, local_path, preserve=True)
                print(f"Downloaded {remote_path} -> {local_path}")


def build_connect_params(
    target: str,
    reset_pw: bool = False,
    headless: bool = False,
    on_authenticated: Optional[Any] = None,
) -> Tuple[str, str, Dict[str, Any], bool]:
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
        "client_factory": make_client_factory(
            account_key,
            stored_secret,
            headless=headless,
            on_authenticated=on_authenticated,
        ),
        "keepalive_interval": 30,
        "known_hosts": None,
    }
    if os.path.exists(ssh_config_path):
        connect_kwargs["config"] = ssh_config_path
    if user:
        connect_kwargs["username"] = user
    if port:
        connect_kwargs["port"] = port

    return host, account_key, connect_kwargs, bool(stored_secret)


async def run(argv: List[str]) -> None:
    debug_flag = "--debug" in argv
    reset_flag = "--reset-pw" in argv
    daemon_flag = "--clip-daemon" in argv
    stop_flag = "--clip-stop" in argv
    no_clip_flag = "--no-clip" in argv

    if debug_flag:
        asyncssh.set_debug_level(2)

    sftp_op: Optional[str] = None
    sftp_src: Optional[str] = None
    sftp_dst: Optional[str] = None
    positional: List[str] = []

    i = 0
    while i < len(argv):
        tok = argv[i]
        if tok in (
            "--debug",
            "--reset-pw",
            "--clip-daemon",
            "--clip-stop",
            "--no-clip",
        ):
            i += 1
        elif tok in ("--put", "--get"):
            if i + 2 >= len(argv):
                print(
                    f"Usage: rssh_async.py {tok} <src> <dst> [user@]host[:port]",
                    file=sys.stderr,
                )
                sys.exit(1)
            sftp_op = tok[2:]
            sftp_src = argv[i + 1]
            sftp_dst = argv[i + 2]
            i += 3
        else:
            positional.append(tok)
            i += 1

    if not positional:
        print(
            "Usage:\n"
            "  python rssh_async.py [--debug] [--reset-pw] [--no-clip] [user@]host[:port]\n"
            "  python rssh_async.py --clip-stop [user@]host[:port]\n"
            "  python rssh_async.py --put <local> <remote> [user@]host[:port]\n"
            "  python rssh_async.py --get <remote> <local> [user@]host[:port]",
            file=sys.stderr,
        )
        sys.exit(1)

    target = positional[0]

    if daemon_flag:
        await run_clip_daemon(target)
        return

    _, account_key, _, _ = build_connect_params(target, reset_pw=False)
    if stop_flag:
        stop_clip_daemon(account_key)
        return

    if reset_flag:
        stop_clip_daemon(account_key)

    def after_auth(has_secret: bool) -> None:
        if not no_clip_flag:
            ensure_clip_daemon(target, account_key, has_secret)

    host, account_key, connect_kwargs, has_secret = build_connect_params(
        target,
        reset_pw=reset_flag,
        on_authenticated=after_auth,
    )

    if sftp_op and sftp_src and sftp_dst:
        await run_sftp(host, connect_kwargs, sftp_op, sftp_src, sftp_dst)
        return

    if not no_clip_flag and has_secret:
        ensure_clip_daemon(target, account_key, has_secret)

    print(f"Connecting to {account_key}...", flush=True)
    async with asyncssh.connect(host, **connect_kwargs) as conn:
        await interactive_shell(conn)


def main() -> None:
    signal.signal(signal.SIGINT, signal.SIG_IGN)
    try:
        asyncio.run(run(sys.argv[1:]))
    except asyncssh.PermissionDenied as exc:
        print(f"\nAuthentication rejected: {exc}", file=sys.stderr)
        sys.exit(1)
    except Exception:
        traceback.print_exc()
        sys.exit(1)


if __name__ == "__main__":
    main()
