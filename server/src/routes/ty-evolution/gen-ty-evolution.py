#!/usr/bin/env python3
"""Extract the evolution of LeanScript.Ty across all git branches into server/static/ty-evolution.json."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

try:
    import ailib  # noqa: E402
except ImportError:
    sys.path.insert(0, str(Path.home() / ".dotfiles" / "python"))
    import ailib  # noqa: E402

LEANSCRIPT_DIR = Path(os.environ.get("LEANSCRIPT_DIR", "~/projects/leanscript")).expanduser().resolve()
OUT_PATH = Path(__file__).resolve().parent / "ty-evolution.json"

TY_FILES = [
    "LeanScript/Ty/Syntax/Ty.lean",
    "LeanScript/Ty/Ty.lean",
    "LeanScript/Nominal/Ty.lean",
    "LeanScript/Ty.lean",
]
EXTRA_TY_FILES = [
    "LeanScript/RTy.lean",
    "LeanScript/Ty/Shape.lean",
]
TOY_FILES = [
    "proposals/CovTyToy.lean",
    "proposals/AnfSplitToy.lean",
]


def git_out(args: list[str]) -> tuple[int, str]:
    proc = subprocess.run(
        ["git", *args],
        cwd=str(LEANSCRIPT_DIR),
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode, proc.stdout


def extract_block_from(lines: list[str], start_idx: int) -> tuple[str, int]:
    buf: list[str] = []
    i = start_idx
    if lines[i].strip() == "mutual":
        buf.append(lines[i])
        i += 1
        while i < len(lines):
            buf.append(lines[i])
            if lines[i].strip() == "end":
                i += 1
                break
            i += 1
        return "\n".join(buf).strip(), i

    buf.append(lines[i])
    i += 1
    while i < len(lines):
        line = lines[i]
        stripped = line.strip()
        if stripped == "":
            j = i + 1
            while j < len(lines) and lines[j].strip() == "":
                j += 1
            if j < len(lines) and re.match(
                r"^(inductive|structure|class|def|abbrev|theorem|instance|namespace|end|mutual|set_option|/--|/-!|deriving|#)",
                lines[j].strip(),
            ):
                break
        elif re.match(
            r"^(inductive|structure|class|def|abbrev|theorem|namespace|end|mutual|section|/-!)",
            stripped,
        ):
            break
        buf.append(line)
        i += 1
    return "\n".join(buf).strip(), i


def extract_ty_snippet(files: list[dict[str, str]]) -> str:
    chunks: list[str] = []
    for f in files:
        lines = f["content"].splitlines()
        file_chunks: list[str] = []
        i = 0
        while i < len(lines):
            s = lines[i].strip()
            if s == "mutual" and any(
                re.match(r"^inductive\s+(Ty|RTy)\b", lines[k].strip())
                for k in range(i + 1, min(i + 15, len(lines)))
            ):
                block, i = extract_block_from(lines, i)
                file_chunks.append(block)
                continue
            if re.match(r"^(class\s+inductive|class)\s+UnionShape\b", s):
                block, i = extract_block_from(lines, i)
                file_chunks.append(block)
                continue
            if re.match(r"^inductive\s+(Ref|BRef|Ty|RTy|TyShape)\b", s):
                block, i = extract_block_from(lines, i)
                file_chunks.append(block)
                continue
            if re.match(r"^def\s+Nondeg\b", s):
                block, i = extract_block_from(lines, i)
                file_chunks.append(block)
                continue
            if re.match(r"^abbrev\s+(option|nameComponent|leanName)\b", s):
                block, i = extract_block_from(lines, i)
                file_chunks.append(block)
                continue
            i += 1
        if file_chunks:
            header = f"-- [{f['path']}]" if len(files) > 1 else ""
            body = "\n\n".join(file_chunks)
            chunks.append(f"{header}\n{body}".strip())
    if not chunks and files:
        return "\n".join(files[0]["content"].splitlines()[:80]).strip()
    return "\n\n".join(chunks)


def branch_ancestry(ref: str) -> set[str]:
    rc, out = git_out(["rev-list", ref])
    if rc != 0:
        return set()
    return {line.strip() for line in out.splitlines() if line.strip()}


def get_commit_meta(commit_hash: str) -> dict | None:
    rc, out = git_out(["show", "-s", "--format=%H|%P|%ct|%cI|%s", commit_hash])
    if rc != 0 or not out.strip():
        return None
    parts = out.strip().split("|", 4)
    if len(parts) < 5:
        return None
    h, parents_str, ts_str, iso_date, subject = parts
    return {
        "hash": h,
        "parents": parents_str.split() if parents_str else [],
        "ts": int(ts_str),
        "date": iso_date,
        "subject": subject,
    }


def main() -> int:
    r = ailib.Report()

    with r.step("Collect branch ancestry & Ty commits") as s:
        if not LEANSCRIPT_DIR.is_dir():
            raise FileNotFoundError(f"Repo not found: {LEANSCRIPT_DIR}")

        main_set = branch_ancestry("main")
        approach2_set = branch_ancestry("approach2-lean-to-ab-nf-term-to-js-term")
        wip_set = branch_ancestry("remotes/origin/wip")

        rc, log_raw = git_out([
            "log",
            "--all",
            "--reverse",
            "--format=%H|%P|%ct|%cI|%s",
            "--",
            *TY_FILES,
            *EXTRA_TY_FILES,
            *TOY_FILES,
        ])
        if rc != 0:
            raise RuntimeError("git log failed")

        raw_commits: list[dict] = []
        seen_hashes: set[str] = set()
        for line in log_raw.splitlines():
            if not line.strip():
                continue
            parts = line.split("|", 4)
            if len(parts) < 5:
                continue
            h, parents_str, ts_str, iso_date, subject = parts
            seen_hashes.add(h)
            raw_commits.append({
                "hash": h,
                "parents": parents_str.split() if parents_str else [],
                "ts": int(ts_str),
                "date": iso_date,
                "subject": subject,
            })

        # Ensure wip tip is included even if wip only diverged on non-Ty.lean files
        rc_wip, wip_tip = git_out(["rev-parse", "remotes/origin/wip"])
        wip_tip = wip_tip.strip()
        if rc_wip == 0 and wip_tip and wip_tip not in seen_hashes:
            meta = get_commit_meta(wip_tip)
            if meta:
                raw_commits.append(meta)
                seen_hashes.add(wip_tip)

        raw_commits.sort(key=lambda c: c["ts"])
        s.add(f"Found {len(raw_commits)} candidate commits across all branches")

    nodes: list[dict] = []
    seen_state_by_branch: dict[str, tuple[tuple[str, ...], str]] = {}

    with r.step("Extract Ty files and snippets per commit") as s:
        for c in raw_commits:
            h = c["hash"]
            in_main = h in main_set
            in_app2 = h in approach2_set
            in_wip = h in wip_set

            if in_wip and not in_main and not in_app2:
                branch = "wip"
            elif in_app2 and not in_main:
                branch = "approach2"
            else:
                branch = "main"

            _, changed_raw = git_out(["diff-tree", "--no-commit-id", "--name-only", "-r", "--root", h])
            changed_files = set(changed_raw.splitlines())

            is_toy = bool(changed_files & set(TOY_FILES)) and not bool(changed_files & set(TY_FILES))
            files: list[dict[str, str]] = []

            if is_toy:
                for tf in TOY_FILES:
                    if tf in changed_files:
                        rc_src, src = git_out(["show", f"{h}:{tf}"])
                        if rc_src == 0 and src.strip():
                            files.append({"path": tf, "content": src})
            else:
                for f in [*TY_FILES, *EXTRA_TY_FILES]:
                    rc_src, src = git_out(["show", f"{h}:{f}"])
                    if rc_src == 0 and src.strip():
                        # Keep primary Ty file + any extra file containing inductive Ty/RTy/TyShape
                        if f in TY_FILES or re.search(r"^\s*inductive\s+(Ty|RTy|TyShape)\b", src, re.M):
                            files.append({"path": f, "content": src})

            if not files:
                continue

            code = extract_ty_snippet(files)
            node_branch = "proposal" if is_toy else branch
            state_key = (tuple(f["path"] for f in files), "\n".join(f["content"] for f in files))

            if not is_toy and h != wip_tip:
                if seen_state_by_branch.get(node_branch) == state_key:
                    continue
                seen_state_by_branch[node_branch] = state_key

            nodes.append({
                "hash": h,
                "shortHash": h[:7],
                "parents": c["parents"],
                "ts": c["ts"],
                "date": c["date"][:10],
                "subject": c["subject"],
                "branch": node_branch,
                "file": files[0]["path"],
                "files": files,
                "code": code,
            })

        s.add(f"Kept {len(nodes)} distinct Ty snapshots")

    edges: list[dict] = []
    with r.step("Build branch-inheritance continuity edges") as s:
        node_by_hash = {n["hash"]: n for n in nodes}
        non_proposal_hashes = {n["hash"] for n in nodes if n["branch"] != "proposal"}
        parent_cache: dict[str, list[str]] = {}

        def get_parents(commit_hash: str) -> list[str]:
            if commit_hash not in parent_cache:
                _, out = git_out(["rev-list", "--parents", "-n", "1", commit_hash])
                parts = out.strip().split()
                parent_cache[commit_hash] = parts[1:] if len(parts) > 1 else []
            return parent_cache[commit_hash]

        def find_nearest(start_parents: list[str], allowed: set[str]) -> list[str]:
            found: list[str] = []
            visited: set[str] = set()
            queue = list(start_parents)
            while queue:
                cur = queue.pop(0)
                if cur in visited:
                    continue
                visited.add(cur)
                if cur in allowed:
                    found.append(cur)
                else:
                    queue.extend(get_parents(cur))
            return found

        for n in nodes:
            # Both main/wip and proposal nodes inherit from non-proposal ancestors
            # so proposal nodes branch off main without interrupting main -> main edges.
            ancestors = find_nearest(n["parents"], non_proposal_hashes)
            for anc in ancestors:
                if anc in node_by_hash:
                    edges.append({
                        "from": anc,
                        "to": n["hash"],
                        "branch": n["branch"],
                    })

        s.add(f"Built {len(edges)} continuity edges")

    with r.step("Write server/static/ty-evolution.json") as s:
        OUT_PATH.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "repo": str(LEANSCRIPT_DIR),
            "nodes": nodes,
            "edges": edges,
        }
        OUT_PATH.write_text(json.dumps(payload, indent=2), encoding="utf-8")
        s.add(f"Wrote {OUT_PATH}")

    r.finish(clipboard=False)
    return 0 if r.all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
