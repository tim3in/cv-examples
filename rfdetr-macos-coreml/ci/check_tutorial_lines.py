"""Check every excerpt of the blog post against the code that ran.

For each excerpt (a code block whose first line names a file):
1. Every line must appear in that file, in the same order (the excerpt may leave lines out).
2. Python and Swift lines: the coverage data of the run says whether the line ran.
   Python comes from coverage.py (every Python process of the tutorial's venv), Swift from an
   instrumented build of the app that ran the same self-test (llvm-cov).
   Swift uses the code regions of `llvm-cov export`, not the line counts of `llvm-cov show`: a line such as
   `case .neuralEngine: return 2` gets the count of its switch in `show`, even when that case never ran.
   A Swift line "ran" only when every region that covers its code ran, and "partly ran" when some did not,
   for example the `else { return }` of a guard whose error case never happened.
   Comments, closing braces and the continuation lines of a statement are not executable on their own.
3. python/requirements.txt: the versions pip installed in the tutorial's venv.
4. macos/project.yml: each value shows up in the built app (Info.plist, entitlements, signature) or as a file.

Usage:
    python ci/check_tutorial_lines.py --blocks ci/tutorial_blocks.json --root <reader folder> \
        --python-coverage python-coverage.json --swift-export swift-coverage.json \
        --pip-freeze pip-freeze.txt --output ci-output/coverage
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
from pathlib import Path

HEADER = re.compile(r"^\s*(?:#|//)\s*(\S+\.(?:py|swift|yml|yaml|txt))(\s*\(.*\))?\s*$")
APP = Path("macos/build/Build/Products/Release/PCBInspector.app")
CASE_LABEL = re.compile(r"^(case\b.*|default|@unknown default):$")


def locate(root: Path, name: str) -> Path | None:
    for candidate in (root / name, root / "python" / name, root / "macos" / "PCBInspector" / name, root / "macos" / name):
        if candidate.is_file():
            return candidate
    return None


def match_lines(excerpt: list[str], file_lines: list[str]) -> list[tuple[str, int | None]]:
    """Line number (1-based) in the file for each non-blank excerpt line, matched in order."""
    stripped = [line.strip() for line in file_lines]
    position, matched = 0, []
    for line in excerpt:
        text = line.strip()
        if not text:
            continue
        try:
            index = stripped.index(text, position)
            matched.append((text, index + 1))
            position = index + 1
        except ValueError:
            matched.append((text, None))
    return matched


def swift_segments(path: Path) -> dict[str, list[list]]:
    """Coverage segments per Swift file from `llvm-cov export -format=text`.

    Each segment is [line, column, count, has count, region entry, gap region]. A segment's count holds
    from its position up to the next segment.
    """
    files = {}
    for export in json.loads(path.read_text()).get("data", []):
        for item in export.get("files", []):
            files[Path(item["filename"]).name] = item["segments"]
    return files


def swift_pieces(segments: list[list], number: int, text: str) -> list[tuple[float, str]]:
    """(count, code) for each region that covers visible code on one source line."""
    wrapped, on_line = None, []
    for segment in segments:
        if segment[0] < number:
            wrapped = segment
        elif segment[0] == number:
            on_line.append(segment)
        else:
            break
    spans, start, active = [], 1, wrapped
    for segment in on_line:
        spans.append((start, segment[1], active))
        start, active = segment[1], segment
    spans.append((start, len(text) + 1, active))
    pieces = []
    for begin, end, segment in spans:
        code = text[begin - 1:end - 1].strip()
        if segment is None or not segment[3] or segment[5] or not code:
            continue  # unmapped, a gap region, or only spaces
        pieces.append((segment[2], code))
    # The label of a switch case (`case .gpu:`) carries the count of the switch, not of the case.
    # When the case body sits on the same line, the body alone says whether the case ran.
    body = [piece for piece in pieces if not CASE_LABEL.match(piece[1])]
    return body or pieces


def python_status(report: dict) -> dict[str, dict[str, set[int]]]:
    files = {}
    for name, data in report.get("files", {}).items():
        files[Path(name).name] = {"executed": set(data["executed_lines"]), "missing": set(data["missing_lines"])}
    return files


def version_tuple(text: str) -> tuple[int, ...]:
    return tuple(int(part) for part in re.findall(r"\d+", text)[:4])


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--blocks", type=Path, required=True)
    parser.add_argument("--root", type=Path, required=True, help="The reader's rfdetr-macos-coreml folder")
    parser.add_argument("--python-coverage", type=Path, required=True)
    parser.add_argument("--swift-export", type=Path, required=True, help="llvm-cov export -format=text")
    parser.add_argument("--pip-freeze", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)

    blocks = json.loads(args.blocks.read_text())
    py_cov = python_status(json.loads(args.python_coverage.read_text())) if args.python_coverage.exists() else {}
    sw_cov = swift_segments(args.swift_export) if args.swift_export.exists() else {}
    freeze = {}
    for line in args.pip_freeze.read_text().splitlines() if args.pip_freeze.exists() else []:
        if "==" in line:
            name, version = line.split("==", 1)
            freeze[name.lower().replace("_", "-")] = version

    app = args.root / APP
    evidence = ""
    for command in (["codesign", "-dvv", str(app)], ["plutil", "-p", str(app / "Contents/Info.plist")]):
        try:
            result = subprocess.run(command, capture_output=True, text=True)
            evidence += result.stdout + result.stderr
        except FileNotFoundError:  # not on macOS
            pass
    entitlements = subprocess.run(
        f"codesign -d --entitlements - --xml '{app}' | plutil -p -", shell=True, capture_output=True, text=True)
    evidence += entitlements.stdout

    report, lines_out = [], []
    totals = {"excerpts": 0, "lines": 0, "executable": 0, "ran": 0, "partly": 0, "not_run": 0, "not_found": 0,
              "verified": 0}
    for block in blocks:
        code_lines = block["code"].splitlines()
        header = HEADER.match(code_lines[0]) if code_lines else None
        if not header:
            continue
        totals["excerpts"] += 1
        path = locate(args.root, header.group(1))
        entry = {"index": block["index"], "label": code_lines[0].strip(), "file": str(path.relative_to(args.root)) if path else None,
                 "lines": []}
        report.append(entry)
        if path is None:
            entry["error"] = "file not found"
            totals["not_found"] += 1
            continue
        file_lines = path.read_text().splitlines()
        matched = match_lines(code_lines[1:], file_lines)
        suffix = path.suffix
        for text, number in matched:
            totals["lines"] += 1
            status = "not found in the file"
            if number is None:
                totals["not_found"] += 1
            elif suffix == ".py":
                data = py_cov.get(path.name, {"executed": set(), "missing": set()})
                if number in data["executed"]:
                    status = "ran"
                elif number in data["missing"]:
                    status = "did not run"
                else:
                    status = "not executable on its own"
            elif suffix == ".swift":
                source = file_lines[number - 1]
                pieces = swift_pieces(sw_cov.get(path.name, []), number, source)
                if path.name not in sw_cov:
                    status = "no Swift coverage data"
                elif text.startswith("//") or not pieces or not text.strip("{}()[],; "):
                    status = "not executable on its own"
                elif all(count > 0 for count, _ in pieces):
                    status = "ran"
                elif all(count == 0 for count, _ in pieces):
                    status = "did not run"
                else:
                    missed = " ".join(code for count, code in pieces if count == 0)
                    status = f"partly ran (`{missed}` did not run)"
            elif suffix == ".txt":  # requirements.txt
                requirement = re.match(r"^([A-Za-z0-9_.-]+)(\[[^\]]+\])?\s*(==|>=)\s*([0-9.]+)$", text)
                if requirement:
                    name = requirement.group(1).lower().replace("_", "-")
                    installed = freeze.get(name)
                    wanted, op = requirement.group(4), requirement.group(3)
                    ok = installed is not None and (
                        installed == wanted if op == "==" else version_tuple(installed) >= version_tuple(wanted))
                    status = f"installed {installed}" + ("" if ok else ", does NOT satisfy the pin")
                    totals["verified"] += ok
            elif suffix in (".yml", ".yaml"):
                pair = re.match(r"^-?\s*([A-Za-z0-9_.-]+):\s*(.*)$", text)
                if not pair or not pair.group(2):
                    status = "structure"
                else:
                    key, value = pair.group(1), pair.group(2).strip().strip('"')
                    checks = {
                        "ENABLE_HARDENED_RUNTIME": "runtime" in evidence and "flags=" in evidence,
                        "type": value == "application" and app.is_dir(),
                        "platform": value == "macOS" and "Mach-O" in evidence,
                        "path": (args.root / "macos" / value).exists(),
                    }
                    found = checks[key] if key in checks else (value in evidence or (value == "true" and key in evidence))
                    status = "found in the built app" if found else "NOT found in the built app"
                    totals["verified"] += bool(found)
            if status in ("ran", "did not run") or status.startswith("partly ran"):
                totals["executable"] += 1
                key = "ran" if status == "ran" else "not_run" if status == "did not run" else "partly"
                totals[key] += 1
            entry["lines"].append({"line": number, "text": text, "status": status})

    # Markdown report.
    lines_out.append(f"Excerpts in the post: {totals['excerpts']}. Lines shown: {totals['lines']}.")
    lines_out.append(f"Executable Python and Swift lines: {totals['executable']}, ran: {totals['ran']}, "
                     f"partly ran: {totals['partly']}, did not run: {totals['not_run']}. "
                     f"Lines not found in their file: {totals['not_found']}.")
    lines_out.append("")
    for entry in report:
        statuses = [line["status"] for line in entry["lines"]]
        ran = statuses.count("ran")
        executable = ran + statuses.count("did not run") + sum(s.startswith("partly ran") for s in statuses)
        lines_out.append(f"## [{entry['index']}] {entry['label']}  ({entry['file']})")
        if executable:
            lines_out.append(f"{ran} of {executable} executable lines ran.")
        for line in entry["lines"]:
            if line["status"] not in ("ran", "not executable on its own", "structure"):
                lines_out.append(f"- line {line['line']}: {line['status']}: `{line['text']}`")
        lines_out.append("")
    (args.output / "report.md").write_text("\n".join(lines_out) + "\n")
    (args.output / "report.json").write_text(json.dumps({"totals": totals, "excerpts": report}, indent=2))
    print("\n".join(lines_out))
    if totals["not_found"]:
        raise SystemExit(f"{totals['not_found']} excerpt line(s) are not in their file")


if __name__ == "__main__":
    main()
