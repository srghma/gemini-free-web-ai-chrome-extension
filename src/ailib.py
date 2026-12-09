from __future__ import annotations

import asyncio
import difflib
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import traceback
from collections.abc import Iterable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

_USE_COLOR = sys.stdout.isatty() and not os.environ.get("NO_COLOR")
RESET = "\033[0m" if _USE_COLOR else ""
BOLD = "\033[1m" if _USE_COLOR else ""
CYAN = "\033[36m" if _USE_COLOR else ""
GREEN = "\033[32m" if _USE_COLOR else ""
YELLOW = "\033[33m" if _USE_COLOR else ""
RED = "\033[31m" if _USE_COLOR else ""
DIM = "\033[2m" if _USE_COLOR else ""

_ANSI_RE = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
_RTK_GIT_CMDS = {"status", "log", "diff", "commit", "push", "pull", "fetch"}
_AILIB_LOGS_DIR = Path("/tmp/ailib_logs")
_MAX_OUTPUT_CHARS = 8000
_MAX_KEPT_LOGS = 30


def log_section(title: str) -> None:
    print(f"\n{BOLD}{CYAN}=== {title} ==={RESET}", flush=True)


def log_ok(msg: str) -> None:
    print(f"{GREEN}✓ {msg}{RESET}", flush=True)


def log_warn(msg: str) -> None:
    print(f"{YELLOW}! {msg}{RESET}", flush=True)


def log_err(msg: str) -> None:
    print(f"{RED}✗ {msg}{RESET}", flush=True)


def _save_tmp_log(prefix: str, text: str) -> Path | None:
    try:
        _AILIB_LOGS_DIR.mkdir(parents=True, exist_ok=True)
        ts = time.strftime("%Y%m%d_%H%M%S")
        ms = int((time.time() % 1) * 1000)
        log_path = _AILIB_LOGS_DIR / f"{prefix}_{ts}_{ms:03d}.log"
        log_path.write_text(text, encoding="utf-8")
        files = sorted(
            (p for p in _AILIB_LOGS_DIR.glob("*.log") if p.is_file()),
            key=lambda p: p.stat().st_mtime,
        )
        while len(files) > _MAX_KEPT_LOGS:
            files.pop(0).unlink(missing_ok=True)
        return log_path
    except Exception:
        return None


def _truncate_with_log(prefix: str, text: str, max_chars: int = _MAX_OUTPUT_CHARS) -> str:
    if len(text) <= max_chars:
        return text
    log_path = _save_tmp_log(prefix, text)
    head = text[:3500]
    tail = text[-3500:]
    loc = f"Full output is at: {log_path}" if log_path else "Full output could not be saved"
    return (
        f"{head}\n\n"
        f"... [TRUNCATED: {len(text)} chars total. {loc}] ...\n\n"
        f"{tail}"
    )


def _read_lines(path: str | Path) -> list[str]:
    return Path(path).read_text(encoding="utf-8").splitlines(keepends=True)


def _write_and_diff(path: Path, old_lines: list[str], new_lines: list[str], label: str) -> str:
    if old_lines == new_lines:
        log_warn(f"{path}: no changes ({label})")
        return f"{path}: no changes ({label})"
    path.write_text("".join(new_lines), encoding="utf-8")
    diff = "".join(
        difflib.unified_diff(
            old_lines,
            new_lines,
            fromfile=f"a/{path}",
            tofile=f"b/{path}",
            n=2,
        )
    )
    print(f"{DIM}{diff}{RESET}", end="" if diff.endswith("\n") else "\n", flush=True)
    log_ok(f"Updated {path} ({label})")
    return diff.strip()


def find_lines(path: str | Path, pattern: str, regex: bool = False) -> list[int]:
    rx = re.compile(pattern) if regex else None
    hits: list[int] = []
    for idx, line in enumerate(_read_lines(path), start=1):
        if rx.search(line) if rx else (pattern in line):
            hits.append(idx)
    return hits


def find_line(path: str | Path, pattern: str, regex: bool = False, unique: bool = True) -> int:
    hits = find_lines(path, pattern, regex=regex)
    if not hits or (unique and len(hits) != 1):
        raise AssertionError(
            f"{path}: expected {'1' if unique else '>=1'} match for {pattern!r}, found {hits}"
        )
    return hits[0]


def replace_lines(
    path: str | Path,
    from_line: int,
    to_line: int,
    new_text: str,
    expect_start: str | None = None,
    expect_end: str | None = None,
) -> str:
    p = Path(path)
    lines = _read_lines(p)
    if from_line < 1 or to_line < from_line or to_line > len(lines):
        raise ValueError(f"{p}: invalid line range {from_line}..={to_line} (total {len(lines)})")
    if expect_start is not None and expect_start not in lines[from_line - 1]:
        raise AssertionError(
            f"{p}:{from_line} mismatch: got {lines[from_line - 1]!r}, expected {expect_start!r}"
        )
    if expect_end is not None and expect_end not in lines[to_line - 1]:
        raise AssertionError(
            f"{p}:{to_line} mismatch: got {lines[to_line - 1]!r}, expected {expect_end!r}"
        )
    replacement = new_text.splitlines(keepends=True)
    if new_text and not new_text.endswith("\n"):
        replacement[-1] += "\n"
    new_lines = lines[: from_line - 1] + replacement + lines[to_line:]
    return _write_and_diff(p, lines, new_lines, f"lines {from_line}..={to_line}")


def remove_lines(
    path: str | Path,
    from_line: int,
    to_line: int,
    expect_start: str | None = None,
    expect_end: str | None = None,
) -> str:
    return replace_lines(path, from_line, to_line, "", expect_start, expect_end)


def rm(path: str | Path) -> str:
    p = Path(path)
    if not p.exists() and not p.is_symlink():
        log_warn(f"{p}: does not exist")
        return f"{p}: does not exist"
    if p.is_dir() and not p.is_symlink():
        raise IsADirectoryError(f"{p} is a directory; refusing directory removal")
    p.unlink()
    log_ok(f"Removed {p}")
    return f"Removed {p}"


def replace_between(
    path: str | Path,
    start_anchor: str,
    end_anchor: str,
    new_text: str,
    inclusive: bool = True,
) -> str:
    start_ln = find_line(path, start_anchor, unique=True)
    end_hits = [ln for ln in find_lines(path, end_anchor) if ln > start_ln]
    if len(end_hits) != 1:
        raise AssertionError(
            f"{path}: expected 1 match for {end_anchor!r} after line {start_ln}, found {end_hits}"
        )
    end_ln = end_hits[0]
    from_ln, to_ln = (start_ln, end_ln) if inclusive else (start_ln + 1, end_ln - 1)
    if to_ln < from_ln:
        raise ValueError(f"{path}: empty inner range between {start_ln} and {end_ln}")
    return replace_lines(path, from_ln, to_ln, new_text)


def replace_text(path: str | Path, old: str, new: str, count: int = 1) -> str:
    if len(old.splitlines()) > 5 or len(old) > 200:
        raise ValueError(
            "replace_text: old text is too large (>5 lines or >200 chars); "
            "prefer replace_lines or replace_between"
        )
    p = Path(path)
    content = p.read_text(encoding="utf-8")
    hits = content.count(old)
    if hits != count:
        raise AssertionError(f"{p}: expected {count} match(es) for snippet, found {hits}")
    updated = content.replace(old, new, count)
    return _write_and_diff(
        p,
        content.splitlines(keepends=True),
        updated.splitlines(keepends=True),
        f"replace_text x{count}",
    )


def ensure_text(path: str | Path, old: str, new: str, count: int = 1) -> str:
    content = Path(path).read_text(encoding="utf-8")
    if old not in content and new in content:
        log_ok(f"{path}: already applied")
        return f"{path}: already applied"
    return replace_text(path, old, new, count=count)


def replace_regex(path: str | Path, pattern: str, repl: str, count: int = 1) -> str:
    p = Path(path)
    content = p.read_text(encoding="utf-8")
    updated, hits = re.subn(pattern, repl, content, count=count, flags=re.MULTILINE)
    if hits != count:
        raise AssertionError(f"{p}: expected {count} regex match(es), found {hits}")
    return _write_and_diff(
        p,
        content.splitlines(keepends=True),
        updated.splitlines(keepends=True),
        f"replace_regex x{count}",
    )


def insert_before(path: str | Path, anchor: str, text: str) -> str:
    insert = text if text.endswith("\n") else text + "\n"
    return replace_text(path, anchor, insert + anchor, count=1)


def insert_after(path: str | Path, anchor: str, text: str) -> str:
    insert = text if text.endswith("\n") else text + "\n"
    return replace_text(path, anchor, anchor + insert, count=1)


def write_new_file(path: str | Path, content: str, skip_if_exists: bool = False) -> str:
    p = Path(path)
    if p.exists():
        if skip_if_exists:
            log_warn(f"{p}: already exists, skipping")
            return f"{p}: already exists (skipped)"
        raise FileExistsError(f"{p} already exists; refusing full-file overwrite")
    p.parent.mkdir(parents=True, exist_ok=True)
    text = content if content.endswith("\n") else content + "\n"
    p.write_text(text, encoding="utf-8")
    log_ok(f"Created {p} ({len(text.splitlines())} lines)")
    return f"Created {p}"


def show_lines(path: str | Path, from_line: int, to_line: int, numbered: bool = False) -> str:
    p = Path(path)
    lines = _read_lines(p)
    start = max(1, from_line)
    end = min(len(lines), to_line)
    body = [
        f"{i}: {lines[i - 1].rstrip()}" if numbered else lines[i - 1].rstrip()
        for i in range(start, end + 1)
    ]
    text = f"[{p}:{start}..{end}]\n" + "\n".join(body)
    print(text, flush=True)
    return text


def show_match(
    path: str | Path,
    pattern: str,
    before: int = 2,
    after: int = 10,
    regex: bool = False,
    numbered: bool = False,
) -> str:
    hits = find_lines(path, pattern, regex=regex)
    if not hits:
        msg = f"[{path}: no matches for {pattern!r}]"
        print(msg, flush=True)
        return msg
    windows: list[list[int]] = []
    for ln in hits:
        s, e = max(1, ln - before), ln + after
        if windows and s <= windows[-1][1] + 1:
            windows[-1][1] = max(windows[-1][1], e)
        else:
            windows.append([s, e])
    return "\n\n".join(show_lines(path, s, e, numbered=numbered) for s, e in windows)


def run(
    cmd: list[str] | str,
    timeout: int | None = 300,
    tail: int = 30,
    env: dict[str, str] | None = None,
    check: bool = False,
    strip_ansi: bool = True,
    quiet: bool = False,
) -> tuple[int, str]:
    shell = isinstance(cmd, str)
    display = cmd if isinstance(cmd, str) else " ".join(cmd)
    if not quiet:
        print(f"{BOLD}$ {display}{RESET}", flush=True)

    proc = subprocess.Popen(
        cmd,
        shell=shell,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        bufsize=1,
        env=env,
    )
    timed_out = False

    def _kill() -> None:
        nonlocal timed_out
        timed_out = True
        proc.kill()

    timer = threading.Timer(timeout, _kill) if timeout is not None else None
    if timer is not None:
        timer.start()

    captured: list[str] = []
    try:
        assert proc.stdout is not None
        for line in proc.stdout:
            if not quiet:
                sys.stdout.write(line)
                sys.stdout.flush()
            captured.append(line)
        rc = proc.wait()
    finally:
        if timer is not None:
            timer.cancel()

    if timed_out:
        log_err(f"Command timed out after {timeout}s: {display}")
        rc = 124
    elif not quiet:
        (log_ok if rc == 0 else log_err)(f"exit {rc}: {display}")

    text = "".join(captured)
    if strip_ansi:
        text = _ANSI_RE.sub("", text)
    text = re.sub(r"\n{3,}", "\n\n", text).strip()

    saved_log: Path | None = None
    lines = text.splitlines()
    if tail > 0 and len(lines) > tail:
        saved_log = _save_tmp_log("run", f"$ {display}\n\n{text}")
        loc = f" (full output is at: {saved_log})" if saved_log else ""
        text = f"... ({len(lines) - tail} earlier lines omitted{loc})\n" + "\n".join(lines[-tail:])

    if len(text) > _MAX_OUTPUT_CHARS:
        text = _truncate_with_log("run", f"$ {display}\n\n{text}")

    if check and rc != 0:
        raise subprocess.CalledProcessError(rc, display, output=text)
    return rc, text.strip()


def compress_cargo_output(raw: str, tail: int = 40) -> str:
    lines = raw.splitlines()
    kept: list[str] = []
    skip_block = False
    for line in lines:
        if line.startswith("warning: unused dependency "):
            skip_block = True
            continue
        if skip_block:
            if line.startswith("warning: `") and "generated" in line:
                skip_block = False
            continue
        kept.append(line)
    if tail > 0 and len(kept) > tail:
        saved_log = _save_tmp_log("cargo", "\n".join(kept))
        loc = f" (full output is at: {saved_log})" if saved_log else ""
        return f"... ({len(kept) - tail} lines omitted{loc})\n" + "\n".join(kept[-tail:])
    return "\n".join(kept)


def _cargo(
    subcmd: str,
    packages: Iterable[str],
    extra: list[str] | None = None,
    release: bool = False,
    timeout: int = 600,
    tail: int = 40,
) -> tuple[int, str]:
    cmd = ["rtk", "cargo", subcmd, "-j", "3"]
    if release:
        cmd.append("--release")
    for p in packages:
        cmd.extend(["-p", p])
    if extra:
        cmd.extend(extra)
    rc, raw = run(cmd, timeout=timeout, tail=0)
    return rc, compress_cargo_output(raw, tail=tail)


def cargo_test(
    packages: Iterable[str], extra: list[str] | None = None, timeout: int = 600
) -> tuple[int, str]:
    return _cargo("test", packages, extra=extra, timeout=timeout, tail=50)


def cargo_build(
    release: bool = True,
    packages: Iterable[str] = (),
    extra: list[str] | None = None,
    timeout: int = 900,
) -> tuple[int, str]:
    return _cargo("build", packages, extra=extra, release=release, timeout=timeout, tail=35)


def cargo_check(
    packages: Iterable[str], extra: list[str] | None = None, timeout: int = 600
) -> tuple[int, str]:
    return _cargo("check", packages, extra=extra, timeout=timeout, tail=35)


def cargo_clippy(
    packages: Iterable[str], extra: list[str] | None = None, timeout: int = 600
) -> tuple[int, str]:
    return _cargo("clippy", packages, extra=extra, timeout=timeout, tail=40)


def rustfmt_check(*paths: str | Path) -> tuple[int, str]:
    return run(["rustfmt", "--check", *(str(p) for p in paths)], check=True, tail=30)


def git(
    *args: str,
    tail: int = 30,
    check: bool = False,
    rtk: bool | None = None,
    quiet: bool = False,
) -> tuple[int, str]:
    use_rtk = (
        bool(args)
        and args[0] in _RTK_GIT_CMDS
        and tail != 0
        and "--graph" not in args
        if rtk is None
        else rtk
    )
    cmd = (["rtk", "git"] if use_rtk else ["git"]) + list(args)
    return run(cmd, tail=tail, check=check, quiet=quiet)


def git_branch() -> str:
    _, out = git("rev-parse", "--abbrev-ref", "HEAD", tail=0, check=True, rtk=False, quiet=True)
    return out


def git_rev(ref: str = "HEAD") -> str:
    _, out = git("rev-parse", ref, tail=0, check=True, rtk=False, quiet=True)
    return out


def git_is_clean() -> bool:
    rc, out = git("status", "--porcelain", tail=0, rtk=False, quiet=True)
    return rc == 0 and out == ""


def git_is_ancestor(ancestor: str, descendant: str) -> bool:
    rc, _ = git("merge-base", "--is-ancestor", ancestor, descendant, tail=0, rtk=False, quiet=True)
    return rc == 0


@contextmanager
def temp_checkout(ref: str) -> Iterator[None]:
    orig = git_branch()
    if orig == "HEAD":
        orig = git_rev("HEAD")
    changed = orig != ref
    if changed:
        git("checkout", ref, check=True, rtk=False)
    try:
        yield
    finally:
        if changed:
            git("checkout", orig, check=True, rtk=False)


def rg(*args: str, tail: int = 30, check: bool = False) -> tuple[int, str]:
    return run(["rtk", "rg", *args], tail=tail, check=check)


def fd(*args: str, tail: int = 30, check: bool = False) -> tuple[int, str]:
    return run(["fd", *args], tail=tail, check=check)


def gh(
    *args: str,
    tail: int = 30,
    check: bool = False,
    rtk: bool | None = None,
    json_out: bool = False,
) -> Any:
    use_rtk = (not json_out and "--json" not in args) if rtk is None else rtk
    cmd = (["rtk", "gh"] if use_rtk else ["gh"]) + list(args)
    rc, out = run(cmd, tail=0 if json_out else tail, check=check, quiet=json_out)
    return json.loads(out) if json_out else (rc, out)


def patchelf_gui(binary: str | Path = "target/release/wezterm-gui") -> str:
    lib_dirs = [Path(d) for d in os.environ.get("LD_LIBRARY_PATH", "").split(":") if d]
    egl = next((str(d / "libEGL.so.1") for d in lib_dirs if (d / "libEGL.so.1").exists()), None)
    vk = next((str(d / "libvulkan.so.1") for d in lib_dirs if (d / "libvulkan.so.1").exists()), None)
    if not egl or not vk:
        raise RuntimeError(f"Missing libEGL.so.1 ({egl}) or libvulkan.so.1 ({vk}) in LD_LIBRARY_PATH")
    run(["patchelf", "--add-needed", egl, "--add-needed", vk, str(binary)], check=True)
    _, needed = run(["patchelf", "--print-needed", str(binary)], tail=30)
    return needed


def _resolve_lean_beam() -> str:
    found = shutil.which("lean-beam")
    if found:
        return found
    fallback = Path.home() / ".local" / "bin" / "lean-beam"
    if fallback.is_file():
        return str(fallback)
    raise FileNotFoundError("lean-beam executable not found on PATH or in ~/.local/bin")


def lean_beam(
    *args: str,
    root: str | Path = ".",
    tail: int = 40,
    check: bool = False,
) -> tuple[int, str]:
    cmd = [_resolve_lean_beam(), "--root", str(Path(root).resolve()), *args]
    return run(cmd, tail=tail, check=check)


def _is_beam_live(raw: str) -> bool:
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError:
        return False
    if not isinstance(payload, dict) or not payload.get("ok"):
        return False
    result = payload.get("result") or payload
    if isinstance(result, dict):
        state = str(result.get("status") or result.get("state") or "").lower()
        return state in {"ready", "live", "running", "active"} or bool(result.get("pid"))
    return True


def lean_beam_ensure(root: str | Path = ".", timeout: float = 15.0) -> dict[str, Any]:
    resolved_root = Path(root).resolve()
    code, raw = lean_beam("status", root=resolved_root, tail=0)
    if code == 0 and _is_beam_live(raw):
        return {"ok": True, "action": "already_running", "status": json.loads(raw)}

    root_hash = hashlib.sha256(str(resolved_root).encode("utf-8")).hexdigest()[:12]
    log_path = Path(tempfile.gettempdir()) / f"lean-beam-serve-{root_hash}.log"
    env = dict(os.environ)
    env.setdefault("LEAN_NUM_THREADS", "3")

    with open(log_path, "ab") as log_file:
        proc = subprocess.Popen(
            [_resolve_lean_beam(), "--root", str(resolved_root), "serve"],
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
            raise RuntimeError(f"lean-beam serve exited early ({proc.returncode}):\n{tail}")
        code, raw = lean_beam("status", root=resolved_root, tail=0)
        if code == 0 and _is_beam_live(raw):
            return {"ok": True, "action": "started", "pid": proc.pid, "log": str(log_path)}
        time.sleep(0.25)

    raise TimeoutError(f"Timed out waiting {timeout}s for lean-beam serve")


def lean_beam_stop(root: str | Path = ".") -> tuple[int, str]:
    return lean_beam("stop", root=root, tail=20)


def _resolve_lean_lsp_cmd(root: str | Path | None) -> list[str]:
    override = os.environ.get("LEAN_LSP_MCP_DIR")
    repo_dir = Path(override).expanduser() if override else (Path.home() / "projects" / "lean-lsp-mcp")
    venv_bin = repo_dir / ".venv" / "bin" / "lean-lsp-mcp"
    if venv_bin.is_file():
        cmd = [str(venv_bin)]
    elif repo_dir.is_dir() and shutil.which("uv"):
        cmd = ["uv", "--project", str(repo_dir), "run", "--quiet", "lean-lsp-mcp"]
    elif shutil.which("lean-lsp-mcp"):
        cmd = ["lean-lsp-mcp"]
    else:
        raise FileNotFoundError(f"lean-lsp-mcp not found (checked {venv_bin} and PATH)")
    if root is not None:
        cmd.extend(["--lean-project-path", str(Path(root).resolve())])
    return cmd


def lean_lsp(
    tool: str | None = None,
    arguments: dict[str, Any] | None = None,
    root: str | Path | None = ".",
    timeout: float = 60.0,
) -> tuple[int, str]:
    cmd = _resolve_lean_lsp_cmd(root)

    async def _rpc() -> dict[str, Any]:
        env = dict(os.environ)
        env.setdefault("LEAN_NUM_THREADS", "3")
        proc = await asyncio.create_subprocess_exec(
            *cmd,
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE,
            env=env,
            limit=10 * 1024 * 1024,
        )
        assert proc.stdin is not None and proc.stdout is not None

        async def send(msg: dict[str, Any]) -> None:
            proc.stdin.write((json.dumps(msg, separators=(",", ":")) + "\n").encode("utf-8"))
            await proc.stdin.drain()

        async def read_resp(req_id: int) -> dict[str, Any]:
            while True:
                raw = await proc.stdout.readline()
                if not raw:
                    err = (await proc.stderr.read()).decode("utf-8", errors="replace") if proc.stderr else ""
                    raise RuntimeError(f"lean-lsp-mcp closed stdout unexpectedly.\n{err}")
                msg = json.loads(raw.decode("utf-8"))
                if msg.get("id") == req_id:
                    return msg

        try:
            async def _run() -> dict[str, Any]:
                await send({
                    "jsonrpc": "2.0",
                    "id": 1,
                    "method": "initialize",
                    "params": {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "ailib", "version": "1.0"}},
                })
                init_resp = await read_resp(1)
                if "error" in init_resp:
                    return init_resp
                await send({"jsonrpc": "2.0", "method": "notifications/initialized"})
                method = "tools/list" if tool is None else "tools/call"
                params = {} if tool is None else {"name": tool, "arguments": arguments or {}}
                await send({"jsonrpc": "2.0", "id": 2, "method": method, "params": params})
                return await read_resp(2)

            return await asyncio.wait_for(_run(), timeout=timeout)
        finally:
            try:
                if proc.stdin and not proc.stdin.is_closing():
                    proc.stdin.close()
                if proc.returncode is None:
                    proc.terminate()
                    await asyncio.wait_for(proc.wait(), timeout=2.0)
            except Exception:
                if proc.returncode is None:
                    proc.kill()
                    await proc.wait()

    resp = asyncio.run(_rpc())
    if "error" in resp:
        return 1, json.dumps(resp["error"], indent=2)
    result = resp.get("result", {})
    if tool is None:
        tools = [t.get("name", "") for t in result.get("tools", []) if isinstance(t, dict)]
        return 0, "\n".join(tools)
    if isinstance(result, dict):
        is_err = bool(result.get("isError"))
        if result.get("structuredContent") is not None:
            return (1 if is_err else 0), json.dumps(result["structuredContent"], indent=2)
        content = result.get("content")
        if isinstance(content, list):
            texts = [c.get("text", "") for c in content if isinstance(c, dict) and "text" in c]
            if texts:
                return (1 if is_err else 0), "\n".join(texts)
    return 0, json.dumps(result, indent=2)

def copy_to_copyq(text: str) -> None:
    subprocess.run(["copyq", "add", "-"], input=text, text=True, check=True)
    subprocess.run(["copyq", "select", "0"], check=True)
    log_ok("Copied compressed report to copyq (slot 0)")


class _StepContext:
    def __init__(self, report: Report, title: str) -> None:
        self.report = report
        self.title = title
        self.parts: list[str] = []

    def add(self, text: str) -> None:
        if text and text.strip():
            self.parts.append(text.strip())

    def __enter__(self) -> _StepContext:
        log_section(self.title)
        return self

    def __exit__(self, exc_type, exc, tb) -> bool:
        if exc is not None:
            frames = "".join(traceback.format_tb(tb)[-4:]).strip()
            log_err(f"Step '{self.title}' failed: {exc}")
            self.parts.append(f"FAILED: {exc}\n{frames}")
            self.report.failed.append(self.title)
        self.report.add(self.title, "\n\n".join(self.parts) if self.parts else "ok")
        return True


class Report:
    def __init__(self) -> None:
        self.sections: list[str] = []
        self.failed: list[str] = []

    @property
    def all_ok(self) -> bool:
        return len(self.failed) == 0

    def has_failed(self, title: str) -> bool:
        return title in self.failed

    def step(self, title: str) -> _StepContext:
        return _StepContext(self, title)

    def add(self, title: str, body: str) -> None:
        self.sections.append(f"=== {title} ===\n{body.strip()}")

    def finish(self, clipboard: bool = True, print_report: bool = True) -> str:
        if self.failed:
            self.add("FAILED STEPS", "\n".join(self.failed))
        full_text = "\n\n".join(self.sections)
        report_text = _truncate_with_log("report", full_text, max_chars=12000)
        if print_report and report_text:
            print(f"\n{report_text}", flush=True)
        if clipboard and shutil.which("copyq") and not os.environ.get("GEMINI_BRIDGE_NO_COPYQ"):
            try:
                copy_to_copyq(report_text)
            except Exception as err:
                log_warn(f"copyq unavailable: {err}")
        return report_text
