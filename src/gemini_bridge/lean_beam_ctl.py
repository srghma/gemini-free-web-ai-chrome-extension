"""Detached session-owner helper for `lean-beam serve`."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path


def resolve_lean_beam_bin() -> str:
    found = shutil.which("lean-beam")
    if found:
        return found
    fallback = Path.home() / ".local" / "bin" / "lean-beam"
    if fallback.is_file():
        return str(fallback)
    raise FileNotFoundError("lean-beam executable not found on PATH or in ~/.local/bin")


def build_base_args(root: Path, session_dir: Path | None = None) -> list[str]:
    args = [resolve_lean_beam_bin(), "--root", str(root.resolve())]
    if session_dir is not None:
        args.extend(["--session-dir", str(session_dir.resolve())])
    return args


def query_status(root: Path, session_dir: Path | None = None) -> tuple[int, dict | str]:
    proc = subprocess.run(
        [*build_base_args(root, session_dir), "status"],
        capture_output=True,
        text=True,
        check=False,
    )
    raw = (proc.stdout or proc.stderr).strip()
    try:
        return proc.returncode, json.loads(raw)
    except json.JSONDecodeError:
        return proc.returncode, raw


def is_live_status(payload: dict | str) -> bool:
    if not isinstance(payload, dict):
        return False
    if not payload.get("ok"):
        return False
    result = payload.get("result") or payload
    if isinstance(result, dict):
        state = str(result.get("status") or result.get("state") or "").lower()
        return state in {"ready", "live", "running", "active"} or bool(result.get("pid"))
    return True


def serve_log_path(root: Path) -> Path:
    root_hash = hashlib.sha256(str(root.resolve()).encode("utf-8")).hexdigest()[:12]
    return Path(tempfile.gettempdir()) / f"lean-beam-serve-{root_hash}.log"


def ensure_serve(root: Path, session_dir: Path | None = None, timeout: float = 15.0) -> int:
    code, status = query_status(root, session_dir)
    if code == 0 and is_live_status(status):
        print(json.dumps({"ok": True, "action": "already_running", "status": status}))
        return 0

    resolved_root = root.resolve()
    log_path = serve_log_path(resolved_root)

    env = dict(os.environ)
    env.setdefault("LEAN_NUM_THREADS", "3")

    with open(log_path, "ab") as log_file:
        proc = subprocess.Popen(
            [*build_base_args(resolved_root, session_dir), "serve"],
            cwd=str(resolved_root),
            env=env,
            stdin=subprocess.DEVNULL,
            stdout=log_file,
            stderr=subprocess.STDOUT,
            start_new_session=True,
            close_fds=True,
        )

    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if proc.poll() is not None:
            tail = log_path.read_text(encoding="utf-8", errors="replace")[-1500:]
            print(
                json.dumps(
                    {
                        "ok": False,
                        "error": f"lean-beam serve exited early with code {proc.returncode}",
                        "log_tail": tail,
                    }
                ),
                file=sys.stderr,
            )
            return proc.returncode or 1

        code, status = query_status(resolved_root, session_dir)
        if code == 0 and is_live_status(status):
            print(
                json.dumps(
                    {
                        "ok": True,
                        "action": "started",
                        "pid": proc.pid,
                        "log": str(log_path),
                        "status": status,
                    }
                )
            )
            return 0
        time.sleep(0.25)

    print(
        json.dumps({"ok": False, "error": f"Timed out waiting {timeout}s for lean-beam serve"}),
        file=sys.stderr,
    )
    return 1


def stop_serve(root: Path, session_dir: Path | None = None) -> int:
    proc = subprocess.run(
        [*build_base_args(root, session_dir), "stop"],
        capture_output=True,
        text=True,
        check=False,
    )
    out = (proc.stdout or proc.stderr).strip()
    if out:
        print(out)
    return proc.returncode


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Manage detached lean-beam serve sessions.")
    parser.add_argument("action", choices=["ensure", "status", "stop"])
    parser.add_argument("--root", type=Path, default=Path.cwd(), help="Lean project root")
    parser.add_argument("--session-dir", type=Path, default=None, help="Optional Beam session dir")
    parser.add_argument("--timeout", type=float, default=15.0, help="Startup wait timeout (s)")
    args = parser.parse_args(argv)

    if args.action == "ensure":
        return ensure_serve(args.root, args.session_dir, timeout=args.timeout)
    if args.action == "stop":
        return stop_serve(args.root, args.session_dir)

    code, status = query_status(args.root, args.session_dir)
    print(json.dumps(status) if isinstance(status, dict) else status)
    return code


if __name__ == "__main__":
    raise SystemExit(main())
