"""One-shot CLI bridge to `lean-lsp-mcp` over stdio JSON-RPC."""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import shutil
import sys
from pathlib import Path
from typing import Any

DEFAULT_LEAN_LSP_DIR = Path.home() / "projects" / "lean-lsp-mcp"
READER_LIMIT = 10 * 1024 * 1024


def resolve_server_command(root: Path | None) -> list[str]:
    override = os.environ.get("LEAN_LSP_MCP_DIR")
    repo_dir = Path(override).expanduser() if override else DEFAULT_LEAN_LSP_DIR
    venv_bin = repo_dir / ".venv" / "bin" / "lean-lsp-mcp"

    if venv_bin.is_file():
        cmd = [str(venv_bin)]
    elif repo_dir.is_dir() and shutil.which("uv"):
        cmd = ["uv", "--project", str(repo_dir), "run", "--quiet", "lean-lsp-mcp"]
    elif shutil.which("lean-lsp-mcp"):
        cmd = ["lean-lsp-mcp"]
    else:
        raise FileNotFoundError(
            f"lean-lsp-mcp not found (checked {venv_bin} and PATH). Set LEAN_LSP_MCP_DIR."
        )

    if root is not None:
        cmd.extend(["--lean-project-path", str(root.resolve())])
    return cmd


def build_tool_request(args: argparse.Namespace) -> tuple[str, dict[str, Any]]:
    if args.cmd == "loogle":
        return "lean_loogle", {"query": args.query, "num_results": args.num}
    if args.cmd == "leansearch":
        return "lean_leansearch", {"query": args.query, "num_results": args.num}
    if args.cmd == "leanfinder":
        return "lean_leanfinder", {
            "query": args.query,
            "num_results": args.num,
            "version": args.version,
        }
    if args.cmd == "local-search":
        payload: dict[str, Any] = {"query": args.query, "limit": args.limit}
        if args.root is not None:
            payload["project_root"] = str(args.root.resolve())
        return "lean_local_search", payload
    if args.cmd == "hammer":
        return "lean_hammer_premise", {
            "file_path": args.file_path,
            "line": args.line,
            "column": args.column,
            "num_results": args.num,
        }
    if args.cmd == "verify":
        return "lean_verify", {
            "file_path": str(Path(args.file_path).resolve()),
            "theorem_name": args.theorem_name,
            "scan_source": not args.no_scan,
        }
    if args.cmd == "call":
        parsed = json.loads(args.arguments) if args.arguments else {}
        if not isinstance(parsed, dict):
            raise ValueError("Tool arguments must be a JSON object")
        return args.tool_name, parsed
    raise ValueError(f"Unsupported command: {args.cmd}")


async def rpc_roundtrip(
    cmd: list[str],
    method: str,
    params: dict[str, Any],
    timeout: float,
) -> dict[str, Any]:
    env = dict(os.environ)
    env.setdefault("LEAN_NUM_THREADS", "3")

    proc = await asyncio.create_subprocess_exec(
        *cmd,
        stdin=asyncio.subprocess.PIPE,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
        env=env,
        limit=READER_LIMIT,
    )
    assert proc.stdin is not None
    assert proc.stdout is not None

    async def send(msg: dict[str, Any]) -> None:
        line = json.dumps(msg, separators=(",", ":")) + "\n"
        proc.stdin.write(line.encode("utf-8"))
        await proc.stdin.drain()

    async def read_response(expected_id: int) -> dict[str, Any]:
        while True:
            raw = await proc.stdout.readline()
            if not raw:
                stderr = ""
                if proc.stderr is not None:
                    stderr = (await proc.stderr.read()).decode("utf-8", errors="replace")
                raise RuntimeError(f"lean-lsp-mcp closed stdout unexpectedly.\n{stderr}")
            msg = json.loads(raw.decode("utf-8"))
            if msg.get("id") == expected_id:
                return msg

    try:

        async def run() -> dict[str, Any]:
            await send(
                {
                    "jsonrpc": "2.0",
                    "id": 1,
                    "method": "initialize",
                    "params": {
                        "protocolVersion": "2024-11-05",
                        "capabilities": {},
                        "clientInfo": {"name": "gemini-bridge", "version": "0.2.0"},
                    },
                }
            )
            init_resp = await read_response(1)
            if "error" in init_resp:
                return init_resp

            await send({"jsonrpc": "2.0", "method": "notifications/initialized"})
            await send({"jsonrpc": "2.0", "id": 2, "method": method, "params": params})
            return await read_response(2)

        return await asyncio.wait_for(run(), timeout=timeout)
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


def format_tool_result(resp: dict[str, Any]) -> tuple[int, str]:
    if "error" in resp:
        return 1, json.dumps(resp["error"], indent=2)
    result = resp.get("result", {})
    if isinstance(result, dict):
        is_err = bool(result.get("isError"))
        if "structuredContent" in result and result["structuredContent"] is not None:
            return (1 if is_err else 0), json.dumps(result["structuredContent"], indent=2)
        content = result.get("content")
        if isinstance(content, list):
            texts = [c.get("text", "") for c in content if isinstance(c, dict) and "text" in c]
            if texts:
                return (1 if is_err else 0), "\n".join(texts)
    return 0, json.dumps(result, indent=2)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="One-shot CLI wrapper over lean-lsp-mcp.")
    parser.add_argument("--root", type=Path, default=None, help="Lean project root path")
    parser.add_argument("--timeout", type=float, default=60.0, help="Request timeout (s)")

    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("tools", help="List available lean-lsp-mcp tools")

    p_loogle = sub.add_parser("loogle", help="Search Mathlib by type signature")
    p_loogle.add_argument("query")
    p_loogle.add_argument("--num", type=int, default=8)

    p_ls = sub.add_parser("leansearch", help="Natural language Mathlib search")
    p_ls.add_argument("query")
    p_ls.add_argument("--num", type=int, default=5)

    p_lf = sub.add_parser("leanfinder", help="Semantic Mathlib search")
    p_lf.add_argument("query")
    p_lf.add_argument("--num", type=int, default=5)
    p_lf.add_argument("--version", default="v4.28.0")

    p_loc = sub.add_parser("local-search", help="Fast local declaration search")
    p_loc.add_argument("query")
    p_loc.add_argument("--limit", type=int, default=16)

    p_ham = sub.add_parser("hammer", help="Premise suggestions at 1-indexed file:line:col")
    p_ham.add_argument("file_path")
    p_ham.add_argument("line", type=int)
    p_ham.add_argument("column", type=int)
    p_ham.add_argument("--num", type=int, default=32)

    p_ver = sub.add_parser("verify", help="Verify theorem axioms and source")
    p_ver.add_argument("file_path")
    p_ver.add_argument("theorem_name")
    p_ver.add_argument("--no-scan", action="store_true")

    p_call = sub.add_parser("call", help="Call any lean-lsp-mcp tool by name")
    p_call.add_argument("tool_name")
    p_call.add_argument("arguments", nargs="?", default="{}")

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    root = args.root
    if root is None and args.cmd in {"local-search", "hammer", "verify"}:
        root = Path.cwd()

    server_cmd = resolve_server_command(root)
    if args.cmd == "tools":
        resp = asyncio.run(rpc_roundtrip(server_cmd, "tools/list", {}, args.timeout))
        tools = resp.get("result", {}).get("tools", [])
        for t in tools:
            print(t.get("name", ""))
        return 0 if "error" not in resp else 1

    tool_name, tool_args = build_tool_request(args)
    resp = asyncio.run(
        rpc_roundtrip(
            server_cmd,
            "tools/call",
            {"name": tool_name, "arguments": tool_args},
            args.timeout,
        )
    )
    code, output = format_tool_result(resp)
    stream = sys.stderr if code != 0 else sys.stdout
    print(output, file=stream)
    return code


if __name__ == "__main__":
    raise SystemExit(main())
