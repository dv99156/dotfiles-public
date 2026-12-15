#!/usr/bin/env python3
"""
Multi-tab multiplexed SSH client + Windows clipboard FIFO bridge + SFTP file transfer
using AsyncSSH over a single authenticated connection.
Compatible with Python 3.8+ and AsyncSSH 2.x.

Usage:
  Interactive shell (starts mux server if none running):
    python rssh_async.py [user@]host[:port]

  Upload / Download over the active multiplexed connection (no re-login):
    python rssh_async.py --put <local_path> <remote_path> [user@]host[:port]
    python rssh_async.py --get <remote_path> <local_path> [user@]host[:port]
"""

import asyncio
import base64
import ctypes
import getpass
import json
import msvcrt
import os
import re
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


def make_pipe_path(account_key: str) -> str:
    safe = re.sub(r"[^A-Za-z0-9_.-]", "_", account_key.lower())
    return rf"\\.\pipe\rssh_async_{safe}"


def encode_frame(ftype: bytes, payload: bytes = b"") -> bytes:
    return ftype + len(payload).to_bytes(4, "big") + payload


async def read_frame(reader: asyncio.StreamReader) -> Tuple[bytes, bytes]:
    ftype = await reader.readexactly(1)
    length = int.from_bytes(await reader.readexactly(4), "big")
    payload = await reader.readexactly(length) if length > 0 else b""
    return ftype, payload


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
    """Background SSH2 channel serving ~/.local/state/winclip/{req,res}.fifo."""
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
    """Primary foreground interactive PTY shell with dynamic resize tracking."""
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


async def handle_sftp_op(
    conn: asyncssh.SSHClientConnection,
    meta: Dict[str, Any],
    writer: asyncio.StreamWriter,
) -> None:
    """Execute SFTP put or get over the existing multiplexed SSH2 connection."""
    op = meta.get("op")
    local_path = os.path.abspath(os.path.expanduser(str(meta.get("local", ""))))
    remote_path = str(meta.get("remote", ""))

    try:
        async with conn.start_sftp_client() as sftp:
            if op == "put":
                if not os.path.exists(local_path):
                    raise FileNotFoundError(f"Local file not found: {local_path}")
                if remote_path.endswith("/"):
                    remote_path = remote_path + os.path.basename(local_path)
                await sftp.put(local_path, remote_path, preserve=True)
                resp = {"ok": True, "msg": f"Uploaded {local_path} -> {remote_path}"}
            elif op == "get":
                if os.path.isdir(local_path):
                    local_path = os.path.join(local_path, os.path.basename(remote_path))
                await sftp.get(remote_path, local_path, preserve=True)
                resp = {"ok": True, "msg": f"Downloaded {remote_path} -> {local_path}"}
            else:
                resp = {"ok": False, "msg": f"Unknown SFTP operation: {op}"}
    except Exception as exc:
        resp = {"ok": False, "msg": str(exc)}

    writer.write(encode_frame(b"J", json.dumps(resp).encode("utf-8")))
    await writer.drain()


async def handle_mux_client(
    conn: asyncssh.SSHClientConnection,
    reader: asyncio.StreamReader,
    writer: asyncio.StreamWriter,
) -> None:
    """Dispatch secondary Named Pipe requests (interactive PTY tab or SFTP transfer)."""
    try:
        ftype, payload = await read_frame(reader)
        if ftype != b"H":
            writer.write(encode_frame(b"E", b"Invalid mux handshake frame"))
            await writer.drain()
            return

        meta = json.loads(payload.decode("utf-8"))
        op = meta.get("op", "shell")

        if op in ("put", "get"):
            await handle_sftp_op(conn, meta, writer)
            return

        cols = int(meta.get("cols", 120))
        rows = int(meta.get("rows", 30))
        term = str(meta.get("term", "xterm-256color"))

        async with conn.create_process(
            term_type=term,
            term_size=(cols, rows),
            encoding=None,
        ) as proc:
            # Acknowledge PTY channel creation so secondary client knows attach succeeded
            writer.write(encode_frame(b"O"))
            await writer.drain()

            stop_event = asyncio.Event()

            async def ssh_to_pipe() -> None:
                try:
                    while not stop_event.is_set():
                        data = await proc.stdout.read(4096)
                        if not data:
                            break
                        writer.write(encode_frame(b"D", data))
                        await writer.drain()
                except Exception:
                    pass
                finally:
                    stop_event.set()

            async def pipe_to_ssh() -> None:
                try:
                    while not stop_event.is_set():
                        frame_type, frame_data = await read_frame(reader)
                        if frame_type == b"D":
                            proc.stdin.write(frame_data)
                            await proc.stdin.drain()
                        elif frame_type == b"R" and len(frame_data) == 4:
                            new_cols = int.from_bytes(frame_data[:2], "big")
                            new_rows = int.from_bytes(frame_data[2:], "big")
                            proc.change_terminal_size(new_cols, new_rows)
                        elif frame_type == b"Q":
                            break
                except Exception:
                    pass
                finally:
                    stop_event.set()

            t1 = asyncio.create_task(ssh_to_pipe())
            t2 = asyncio.create_task(pipe_to_ssh())
            await stop_event.wait()
            t1.cancel()
            t2.cancel()
    except Exception as exc:
        try:
            writer.write(encode_frame(b"E", str(exc).encode("utf-8")))
            await writer.drain()
        except Exception:
            pass
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


async def open_pipe_streams(
    pipe_path: str,
) -> Optional[Tuple[asyncio.StreamReader, asyncio.StreamWriter]]:
    loop = asyncio.get_running_loop()
    reader = asyncio.StreamReader()
    protocol = asyncio.StreamReaderProtocol(reader)
    try:
        transport, _ = await loop.create_pipe_connection(lambda: protocol, pipe_path)
    except (FileNotFoundError, OSError):
        return None
    writer = asyncio.StreamWriter(transport, protocol, reader, loop)
    return reader, writer


async def run_sftp_via_mux(
    pipe_path: str,
    op: str,
    src: str,
    dst: str,
    fallback_connect: Optional[Tuple[str, Dict[str, Any]]] = None,
) -> None:
    """Transfer a file over the active Named Pipe mux, or connect directly if none is open."""
    local_path = src if op == "put" else dst
    remote_path = dst if op == "put" else src

    streams = await open_pipe_streams(pipe_path)
    if streams is not None:
        reader, writer = streams
        try:
            hello = json.dumps(
                {"op": op, "local": local_path, "remote": remote_path}
            ).encode("utf-8")
            writer.write(encode_frame(b"H", hello))
            await writer.drain()
            ftype, payload = await read_frame(reader)
            if ftype != b"J":
                raise RuntimeError(
                    f"Unexpected SFTP mux response: {payload.decode('utf-8', 'replace')}"
                )
            resp = json.loads(payload.decode("utf-8"))
            if resp.get("ok"):
                print(resp.get("msg", "Transfer complete."))
                return
            print(f"SFTP error: {resp.get('msg')}", file=sys.stderr)
            sys.exit(1)
        finally:
            try:
                writer.close()
                await writer.wait_closed()
            except Exception:
                pass

    if fallback_connect is None:
        print(
            "No active multiplexed session found and fallback disabled.",
            file=sys.stderr,
        )
        sys.exit(1)

    host, connect_kwargs = fallback_connect
    async with asyncssh.connect(host, **connect_kwargs) as conn:
        async with conn.start_sftp_client() as sftp:
            abs_local = os.path.abspath(os.path.expanduser(local_path))
            if op == "put":
                if remote_path.endswith("/"):
                    remote_path = remote_path + os.path.basename(abs_local)
                await sftp.put(abs_local, remote_path, preserve=True)
                print(f"Uploaded {abs_local} -> {remote_path}")
            else:
                if os.path.isdir(abs_local):
                    abs_local = os.path.join(abs_local, os.path.basename(remote_path))
                await sftp.get(remote_path, abs_local, preserve=True)
                print(f"Downloaded {remote_path} -> {abs_local}")


async def attach_existing_mux(pipe_path: str) -> bool:
    """Attach to an existing rssh_async Named Pipe server if one is active."""
    streams = await open_pipe_streams(pipe_path)
    if streams is None:
        return False

    stream_reader, stream_writer = streams
    cols, rows = shutil.get_terminal_size((120, 30))
    hello = json.dumps(
        {
            "op": "shell",
            "cols": cols,
            "rows": rows,
            "term": os.environ.get("TERM", "xterm-256color"),
        }
    ).encode("utf-8")

    try:
        stream_writer.write(encode_frame(b"H", hello))
        await stream_writer.drain()
        ack_type, ack_payload = await asyncio.wait_for(
            read_frame(stream_reader), timeout=5.0
        )
        if ack_type == b"E":
            print(
                f"Warning: mux attach rejected ({ack_payload.decode('utf-8', 'replace')}); opening new connection...",
                file=sys.stderr,
            )
            stream_writer.close()
            return False
        if ack_type != b"O":
            stream_writer.close()
            return False
    except Exception:
        try:
            stream_writer.close()
        except Exception:
            pass
        return False

    console = ConsoleState()
    console.enter_raw()
    stop_event = asyncio.Event()

    try:

        async def pipe_to_stdout() -> None:
            out = sys.stdout.buffer
            try:
                while not stop_event.is_set():
                    frame_type, data = await read_frame(stream_reader)
                    if frame_type == b"D":
                        out.write(data)
                        out.flush()
                    elif frame_type == b"E":
                        sys.stderr.write(
                            f"\r\n[mux error: {data.decode('utf-8', 'replace')}]\r\n"
                        )
                        sys.stderr.flush()
                        break
                    else:
                        break
            except asyncio.IncompleteReadError:
                pass
            except Exception as exc:
                sys.stderr.write(f"\r\n[mux read error: {exc}]\r\n")
                sys.stderr.flush()
            finally:
                stop_event.set()

        async def watch_resize() -> None:
            last_size = (cols, rows)
            while not stop_event.is_set():
                cur_size = shutil.get_terminal_size(last_size)
                if cur_size != last_size:
                    last_size = cur_size
                    payload = cur_size[0].to_bytes(2, "big") + cur_size[1].to_bytes(
                        2, "big"
                    )
                    stream_writer.write(encode_frame(b"R", payload))
                    await stream_writer.drain()
                await asyncio.sleep(0.25)

        async def stdin_to_pipe() -> None:
            while not stop_event.is_set():
                if msvcrt.kbhit():
                    ch = msvcrt.getch()
                    if ch in (b"\x00", b"\xe0") and msvcrt.kbhit():
                        seq = EXT_KEYMAP.get(msvcrt.getch())
                        if seq:
                            stream_writer.write(encode_frame(b"D", seq))
                            await stream_writer.drain()
                        continue
                    stream_writer.write(encode_frame(b"D", ch))
                    await stream_writer.drain()
                else:
                    await asyncio.sleep(0.005)

        tasks = [
            asyncio.create_task(pipe_to_stdout()),
            asyncio.create_task(watch_resize()),
            asyncio.create_task(stdin_to_pipe()),
        ]
        await stop_event.wait()
        for t in tasks:
            t.cancel()
    finally:
        console.restore()
        try:
            stream_writer.write(encode_frame(b"Q"))
            await stream_writer.drain()
            stream_writer.close()
        except Exception:
            pass

    return True


def build_connect_params(
    target: str, reset_pw: bool = False
) -> Tuple[str, str, str, Dict[str, Any]]:
    user: Optional[str] = None
    port: Optional[int] = None
    host = target

    if "@" in host:
        user, host = host.split("@", 1)
    if ":" in host:
        host, port_str = host.rsplit(":", 1)
        port = int(port_str)

    account_key = f"{user or os.environ.get('USERNAME', 'default')}@{host}"
    pipe_path = make_pipe_path(account_key)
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

    return host, account_key, pipe_path, connect_kwargs


async def run(argv: List[str]) -> None:
    debug_flag = "--debug" in argv
    reset_flag = "--reset-pw" in argv
    no_mux_flag = "--no-mux" in argv

    if debug_flag:
        asyncssh.set_debug_level(2)

    sftp_op: Optional[str] = None
    sftp_src: Optional[str] = None
    sftp_dst: Optional[str] = None
    positional: List[str] = []

    i = 0
    while i < len(argv):
        tok = argv[i]
        if tok in ("--debug", "--reset-pw", "--no-mux"):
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
            "  python rssh_async.py [--debug] [--reset-pw] [--no-mux] [user@]host[:port]\n"
            "  python rssh_async.py --put <local> <remote> [user@]host[:port]\n"
            "  python rssh_async.py --get <remote> <local> [user@]host[:port]",
            file=sys.stderr,
        )
        sys.exit(1)

    target = positional[0]
    host, account_key, pipe_path, connect_kwargs = build_connect_params(
        target, reset_pw=reset_flag
    )

    if sftp_op and sftp_src and sftp_dst:
        await run_sftp_via_mux(
            pipe_path,
            sftp_op,
            sftp_src,
            sftp_dst,
            fallback_connect=(host, connect_kwargs),
        )
        return

    if not no_mux_flag and not reset_flag:
        if await attach_existing_mux(pipe_path):
            return

    print(f"Connecting to {account_key}...", flush=True)

    loop = asyncio.get_running_loop()
    async with asyncssh.connect(host, **connect_kwargs) as conn:
        clip_task = asyncio.create_task(clipboard_worker(conn))
        pipe_servers = []
        if not no_mux_flag:
            try:
                pipe_servers = await loop.start_serving_pipe(
                    lambda: asyncio.StreamReaderProtocol(
                        asyncio.StreamReader(),
                        client_connected_cb=lambda r, w: asyncio.create_task(
                            handle_mux_client(conn, r, w)
                        ),
                    ),
                    pipe_path,
                )
            except OSError as exc:
                print(
                    f"Warning: could not start mux pipe ({exc}); continuing single-session.",
                    file=sys.stderr,
                )

        try:
            await interactive_shell(conn)
        finally:
            clip_task.cancel()
            for srv in pipe_servers:
                srv.close()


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
