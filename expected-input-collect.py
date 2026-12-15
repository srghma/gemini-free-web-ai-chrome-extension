import hashlib
import sys
from pathlib import Path

import ailib


r = ailib.Report()

fixtures_root = Path("server/ai-responses-golden-files")
output_path = Path("/tmp/ai-responses-golden-pairs.txt")


with r.step("Find all golden input/expected pairs") as s:
    if not fixtures_root.is_dir():
        s.add(f"ERROR: fixture directory not found: {fixtures_root}")
        pairs = []
        missing_expected = []
        missing_input = []
    else:
        input_files = sorted(
            p for p in fixtures_root.rglob("input")
            if p.is_file()
        )
        expected_files = sorted(
            p for p in fixtures_root.rglob("expected")
            if p.is_file()
        )

        expected_by_parent = {p.parent: p for p in expected_files}
        input_by_parent = {p.parent: p for p in input_files}

        pairs = []
        missing_expected = []
        missing_input = []

        for input_path in input_files:
            expected_path = expected_by_parent.get(input_path.parent)
            if expected_path is None:
                missing_expected.append(input_path)
                continue

            input_text = input_path.read_text(encoding="utf-8")
            expected_text = expected_path.read_text(encoding="utf-8")

            pairs.append({
                "name": input_path.parent.relative_to(fixtures_root).as_posix(),
                "input_path": input_path.as_posix(),
                "expected_path": expected_path.as_posix(),
                "input": input_text,
                "expected": expected_text,
            })

        for expected_path in expected_files:
            if expected_path.parent not in input_by_parent:
                missing_input.append(expected_path)

        s.add(f"Found {len(input_files)} input files.")
        s.add(f"Found {len(expected_files)} expected files.")
        s.add(f"Found {len(pairs)} complete pairs.")
        s.add(f"Missing expected partner: {len(missing_expected)}.")
        s.add(f"Missing input partner: {len(missing_input)}.")

        for item in pairs:
            s.add(
                f"PAIR {item['name']}: "
                f"input={len(item['input'])} chars, "
                f"expected={len(item['expected'])} chars"
            )

        for path in missing_expected:
            s.add(f"MISSING EXPECTED: {path}")

        for path in missing_input:
            s.add(f"MISSING INPUT: {path}")


with r.step("Export all pairs as text") as s:
    if not fixtures_root.is_dir():
        s.add("Skipped: fixture directory is missing.")
    elif missing_expected or missing_input:
        s.add("Exporting complete pairs, but reporting unmatched fixture files.")
    else:
        s.add("All discovered input and expected files have matching partners.")

    if fixtures_root.is_dir():
        sections = [
            f"=== {item['name']}\n"
            f"==== input\n"
            f"{item['input'].rstrip()}\n"
            f"==== expected\n"
            f"{item['expected'].rstrip()}"
            for item in pairs
        ]
        output_text = "\n\n".join(sections) + ("\n" if sections else "")
        output_bytes = output_text.encode("utf-8")

        output_path.parent.mkdir(parents=True, exist_ok=True)
        output_path.write_bytes(output_bytes)

        s.add(f"Output: {output_path}")
        s.add(f"Output bytes: {len(output_bytes)}")
        s.add(f"SHA-256: {hashlib.sha256(output_bytes).hexdigest()}")


r.finish()
sys.exit(
    0 if r.all_ok and fixtures_root.is_dir() and not missing_expected and not missing_input
    else 1
)
