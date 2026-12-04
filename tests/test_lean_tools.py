from pathlib import Path

from gemini_bridge.executor import get_execution_env
from gemini_bridge.lean_beam_ctl import build_base_args, is_live_status
from gemini_bridge.lean_lsp_cli import build_parser, build_tool_request, format_tool_result


def test_execution_env_contains_lean_paths_and_threads(monkeypatch):
    monkeypatch.delenv("LEAN_NUM_THREADS", raising=False)
    env = get_execution_env()
    assert env["LEAN_NUM_THREADS"] == "3"
    path_parts = env["PATH"].split(":")
    assert any(p.endswith("/.elan/bin") for p in path_parts)
    assert any(p.endswith("/.local/bin") for p in path_parts)


def test_lean_beam_ctl_helpers(monkeypatch, tmp_path):
    monkeypatch.setattr(
        "gemini_bridge.lean_beam_ctl.resolve_lean_beam_bin", lambda: "/bin/lean-beam"
    )
    args = build_base_args(tmp_path, tmp_path / ".beam")
    assert args == [
        "/bin/lean-beam",
        "--root",
        str(tmp_path.resolve()),
        "--session-dir",
        str((tmp_path / ".beam").resolve()),
    ]
    assert is_live_status({"ok": True, "result": {"status": "ready"}}) is True
    assert is_live_status({"ok": False}) is False
    assert is_live_status("raw error") is False


def test_lean_lsp_cli_argument_building(tmp_path):
    parser = build_parser()
    args = parser.parse_args(["--root", str(tmp_path), "loogle", "Nat.add_comm", "--num", "4"])
    tool_name, tool_args = build_tool_request(args)
    assert tool_name == "lean_loogle"
    assert tool_args == {"query": "Nat.add_comm", "num_results": 4}

    args_call = parser.parse_args(["call", "lean_completions", '{"file_path": "A.lean"}'])
    name2, args2 = build_tool_request(args_call)
    assert name2 == "lean_completions"
    assert args2 == {"file_path": "A.lean"}


def test_lean_lsp_format_result():
    code, out = format_tool_result(
        {"result": {"isError": False, "structuredContent": {"items": [1, 2]}}}
    )
    assert code == 0
    assert '"items": [' in out

    err_code, err_out = format_tool_result({"error": {"code": -1, "message": "boom"}})
    assert err_code == 1
    assert "boom" in err_out
    assert isinstance(Path.home(), Path)
