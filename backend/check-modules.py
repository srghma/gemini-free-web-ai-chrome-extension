#!/usr/bin/env python3
"""Generate/verify top-level Lean module barrel files and detect dead/unused .lean files."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

BACKEND_DIR = Path(__file__).resolve().parent
DIRS = [
    "AiResponseParser",
    "AiResponseParserSpec",
    "Common",
    "GenerateTs",
    "RawExecute",
    "Server",
    "ServerSpec",
    "TsJsonCodecExtra",
]

IMPORT_RE = re.compile(r"^\s*import\s+([A-Za-z0-9_.]+)", re.MULTILINE)
LIB_NAME_RE = re.compile(r'\[\[lean_lib\]\]\s*\nname\s*=\s*"([^"]+)"')
EXE_ROOT_RE = re.compile(r'\[\[lean_exe\]\][^\[]*?root\s*=\s*"([^"]+)"', re.DOTALL)


def module_to_path(mod: str) -> Path:
    return BACKEND_DIR / (mod.replace(".", "/") + ".lean")


def path_to_module(path: Path) -> str:
    rel = path.relative_to(BACKEND_DIR).with_suffix("")
    return ".".join(rel.parts)


def extract_imports(path: Path) -> list[str]:
    text = path.read_text(encoding="utf-8")
    return IMPORT_RE.findall(text)


def desired_barrel_content(dir_name: str) -> str:
    root_dir = BACKEND_DIR / dir_name
    if not root_dir.is_dir():
        return ""
    mods = sorted(
        path_to_module(p)
        for p in root_dir.rglob("*.lean")
        if not any(part.startswith(".") for part in p.relative_to(BACKEND_DIR).parts)
    )
    return "".join(f"import {m}\n" for m in mods)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--write", action="store_true", help="Generate/update top-level .lean barrel files")
    args = parser.parse_args()

    errors: list[str] = []

    # 1. Check or write top-level barrel files
    for dir_name in DIRS:
        barrel = BACKEND_DIR / f"{dir_name}.lean"
        expected = desired_barrel_content(dir_name)
        if args.write:
            if not barrel.exists() or barrel.read_text(encoding="utf-8") != expected:
                barrel.write_text(expected, encoding="utf-8")
                print(f"[write] {barrel.relative_to(BACKEND_DIR)}")
        else:
            if not barrel.exists():
                errors.append(f"Missing barrel file: {barrel.relative_to(BACKEND_DIR)} (run --write)")
            else:
                actual = barrel.read_text(encoding="utf-8")
                if actual != expected:
                    errors.append(
                        f"Out-of-date barrel file: {barrel.relative_to(BACKEND_DIR)} (run --write)"
                    )

    # 2. Check dead / unreachable .lean files from lakefile.toml targets
    lakefile_raw = (BACKEND_DIR / "lakefile.toml").read_text(encoding="utf-8")
    lakefile = "\n".join(
        line for line in lakefile_raw.splitlines()
        if not line.lstrip().startswith("#")
    )
    entry_mods = set(LIB_NAME_RE.findall(lakefile)) | set(EXE_ROOT_RE.findall(lakefile))

    visited: set[Path] = set()
    queue: list[Path] = []
    for mod in sorted(entry_mods):
        p = module_to_path(mod)
        if p.exists():
            queue.append(p)
        else:
            errors.append(f"lakefile.toml references missing module: {mod} ({p.relative_to(BACKEND_DIR)})")

    while queue:
        cur = queue.pop()
        if cur in visited:
            continue
        visited.add(cur)
        for imp in extract_imports(cur):
            imp_path = module_to_path(imp)
            if imp_path.exists() and imp_path not in visited:
                queue.append(imp_path)

    all_lean = {
        p for p in BACKEND_DIR.rglob("*.lean")
        if not any(part.startswith(".") for part in p.relative_to(BACKEND_DIR).parts)
    }
    # Top-level barrels for exe-only dirs are also considered entrypoints if present
    for d in DIRS:
        p = BACKEND_DIR / f"{d}.lean"
        if p.exists() and p not in visited:
            # Traverse from it so barrel itself isn't flagged if it's an exe-dir barrel
            sub_q = [p]
            while sub_q:
                cur = sub_q.pop()
                if cur in visited:
                    continue
                visited.add(cur)
                for imp in extract_imports(cur):
                    ip = module_to_path(imp)
                    if ip.exists() and ip not in visited:
                        sub_q.append(ip)

    dead = sorted(p.relative_to(BACKEND_DIR) for p in (all_lean - visited))
    if dead:
        for d in dead:
            errors.append(f"Dead/unused Lean file: {d}")

    if errors:
        for e in errors:
            print(f"ERROR: {e}", file=sys.stderr)
        return 1

    print(f"OK: {len(all_lean)} Lean files verified, 0 dead files.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
