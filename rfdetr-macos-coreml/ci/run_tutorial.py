"""Run every code block of the blog post on this Mac, in order, the way a reader would.

The blocks come from ci/tutorial_blocks.json, which is exported from the post. Bash blocks run in one
shell session: the environment and the working folder carry over from one block to the next, as in a
terminal. Each block runs with `set -e -o pipefail`, so the first failing command stops the run.

Other blocks:
- an excerpt names its file in its first line (`# export_coreml.py (main part)`). check_tutorial_lines.py
  checks it against the file and reads the coverage data to see whether its lines ran;
- the Roboflow docs snippet in Step 1 runs with its placeholders filled in (API key, project, version);
- output, HTML and LaTeX blocks are compared with the run's logs after the run.

CI steps that a reader does not need are marked [ci] in the log:
- after the virtual environment exists, coverage.py is installed into it and started for every Python
  process (COVERAGE_PROCESS_START), so the coverage report shows which script lines ran;
- without an API key, Step 1's download block is replaced by a download with one-time links;
- after `open ...PCBInspector.app`, a screenshot of the screen is saved and the app is closed.

Usage (in the workflow):
    python ci/run_tutorial.py --blocks ci/tutorial_blocks.json --workdir "$RUNNER_TEMP/reader" \
        --logs ci-output/tutorial --secrets "$RUNNER_TEMP/secrets.json" --ci-dir ci
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

HEADER = re.compile(r"^\s*(?:#|//)\s*(\S+\.(?:py|swift|yml|yaml|txt))(\s*\(.*\))?\s*$")
PROJECT = "pcb-defect-detection-kfj7u"
VERSION = "3"


def kind_of(block: dict) -> str:
    first = block["code"].splitlines()[0] if block["code"] else ""
    if block["language"] == "bash":
        return "command"
    if HEADER.match(first):
        return "excerpt"
    if block["language"] == "python":
        return "snippet"
    if block["language"] == "text":
        return "output"
    return "reference"


def note(message: str) -> None:
    print(f"[ci] {message}", flush=True)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


class Shell:
    """One terminal session. The working folder and the exported variables carry over between blocks."""

    def __init__(self, cwd: Path, env: dict[str, str], state: Path) -> None:
        self.cwd = cwd
        self.env = env
        self.state = state
        state.mkdir(parents=True, exist_ok=True)

    def run(self, code: str, log_path: Path, timeout: int) -> int:
        script = self.state / "block.sh"
        script.write_text(
            "set -e -o pipefail\n"
            f"cd {shlex.quote(str(self.cwd))}\n"
            f"{code}\n"
            f"pwd > {shlex.quote(str(self.state / 'cwd'))}\n"
            f"env -0 > {shlex.quote(str(self.state / 'env'))}\n")
        with log_path.open("w") as log:
            process = subprocess.Popen(
                ["bash", str(script)], env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            timer = threading.Timer(timeout, process.kill)
            timer.start()
            try:
                for line in process.stdout:
                    sys.stdout.write(line)
                    log.write(line)
                status = process.wait()
            finally:
                timer.cancel()
        if status == 0:
            self.cwd = Path((self.state / "cwd").read_text().strip())
            pairs = (item.split("=", 1) for item in (self.state / "env").read_text().split("\0") if "=" in item)
            self.env = dict(pairs)
        return status

    def check(self, *args: str, **kwargs) -> subprocess.CompletedProcess:
        return subprocess.run(list(args), env=self.env, cwd=self.cwd, check=True, capture_output=True, text=True, **kwargs)


def start_coverage(shell: Shell, logs: Path) -> None:
    """[ci] Measure which lines of the tutorial's Python scripts run, in every Python process of the venv."""
    shell.check("python", "-m", "pip", "install", "--quiet", "coverage")
    site = shell.check("python", "-c", "import site; print(site.getsitepackages()[0])").stdout.strip()
    Path(site, "zz_tutorial_coverage.pth").write_text("import coverage; coverage.process_startup()\n")
    folder = logs / "python-coverage"
    folder.mkdir(parents=True, exist_ok=True)
    rc = folder / "coveragerc"
    rc.write_text(
        "[run]\n"
        "parallel = True\n"
        f"data_file = {folder / '.coverage'}\n"
        f"include = {shell.cwd / 'python'}/*\n")
    shell.env["COVERAGE_PROCESS_START"] = str(rc)
    freeze = shell.check("python", "-m", "pip", "freeze").stdout
    (logs / "pip-freeze.txt").write_text(freeze)
    note(f"coverage.py runs in every Python process of {shell.env.get('VIRTUAL_ENV', 'the venv')}")


def run_docs_snippet(block: dict, shell: Shell, logs: Path) -> dict:
    """The SDK code from the Roboflow docs, with its placeholders filled in."""
    code = block["code"]
    fills = [
        ('api_key="YOUR_API_KEY"', 'api_key=os.environ["ROBOFLOW_API_KEY"]'),
        ('.project("PROJECT_ID").version(1)', f'.project("{PROJECT}").version({VERSION})'),
    ]
    for old, new in fills:
        if old not in code:
            raise SystemExit(f"the docs snippet no longer contains {old}")
        code = code.replace(old, new)
    folder = logs / "docs-snippet"
    folder.mkdir(parents=True, exist_ok=True)
    script = folder / "snippet.py"
    script.write_text("import os\n" + code + "\n")
    note("docs snippet with the placeholders filled in:\n" + script.read_text())
    started = time.time()
    result = subprocess.run(["python", str(script)], cwd=folder, env=shell.env, capture_output=True, text=True)
    (folder / "output.txt").write_text(result.stdout + result.stderr)
    print(result.stdout + result.stderr, flush=True)
    weights = folder / "weights.pt"
    info = {"status": "ran" if result.returncode == 0 else "failed", "exit": result.returncode,
            "seconds": round(time.time() - started, 1), "log": str(folder / "output.txt")}
    if weights.exists():
        info["weights_sha256"] = sha256(weights)
        info["weights_mb"] = round(weights.stat().st_size / 1e6, 1)
        note(f"docs snippet downloaded weights.pt, {info['weights_mb']} MB, sha256 {info['weights_sha256'][:16]}")
        weights.unlink()  # the same file comes again in the next block; keep one copy
    return info


def scrub(folder: Path, values: list[str]) -> int:
    """Replace every secret value in the text files under folder. Returns how many files had one."""
    changed = 0
    for path in folder.rglob("*"):
        if not path.is_file() or path.suffix in (".png", ".jpg", ".gif"):
            continue
        try:
            text = path.read_text()
        except (UnicodeDecodeError, OSError):
            continue
        cleaned = text
        for value in values:
            cleaned = cleaned.replace(value, "***")
        if cleaned != text:
            path.write_text(cleaned)
            changed += 1
    return changed


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--blocks", type=Path, required=True)
    parser.add_argument("--workdir", type=Path, required=True, help="Empty folder where the reader starts")
    parser.add_argument("--logs", type=Path, required=True)
    parser.add_argument("--secrets", type=Path, default=None, help="JSON from receive_private_links.py")
    parser.add_argument("--ci-dir", type=Path, required=True, help="This ci folder, for the link download")
    parser.add_argument("--timeout", type=int, default=1800, help="Seconds per block")
    args = parser.parse_args()

    blocks = json.loads(args.blocks.read_text())
    args.workdir.mkdir(parents=True, exist_ok=True)
    args.logs.mkdir(parents=True, exist_ok=True)
    logs = args.logs.resolve()
    ci_dir = args.ci_dir.resolve()

    env = dict(os.environ)
    links = None
    if args.secrets and args.secrets.exists():
        secrets = json.loads(args.secrets.read_text())
        args.secrets.unlink()
        if "roboflow_api_key" in secrets:
            env["ROBOFLOW_API_KEY"] = secrets["roboflow_api_key"]
        else:
            links = {k: v for k, v in secrets.items() if k in ("weights_url", "dataset_url")}
    has_key = bool(env.get("ROBOFLOW_API_KEY"))
    note(f"Roboflow access: {'API key' if has_key else 'one-time links' if links else 'none'}")

    shell = Shell(args.workdir.resolve(), env, Path(os.environ.get("RUNNER_TEMP", "/tmp")) / "tutorial-shell")
    manifest = []
    failed = False
    snippet_info: dict = {}
    for block in blocks:
        kind = kind_of(block)
        entry = {"index": block["index"], "kind": kind, "language": block["language"], "section": block["section"],
                 "first_line": block["code"].splitlines()[0] if block["code"] else ""}
        manifest.append(entry)
        if failed:
            entry["status"] = "not reached"
            continue
        if kind in ("excerpt", "output", "reference"):
            entry["status"] = "checked after the run"
            continue

        print(f"\n===== block {block['index']} ({block['section']}) =====", flush=True)
        if kind == "snippet":
            if has_key:
                snippet_info = run_docs_snippet(block, shell, logs)
                entry.update(snippet_info)
                failed = snippet_info["status"] != "ran"
            else:
                entry["status"] = "skipped, no API key in this run"
                note("docs snippet skipped: this run has no Roboflow API key")
            continue

        code = block["code"]
        log_path = logs / f"block-{block['index']:02d}.txt"
        entry["log"] = str(log_path)
        if 'export ROBOFLOW_API_KEY="YOUR_API_KEY"' in code:
            if has_key:
                code = code.replace('"YOUR_API_KEY"', '"$ROBOFLOW_API_KEY"')
                note("the API key comes from this run's environment")
            else:
                # [ci] The same files, downloaded with the one-time links instead of the SDK.
                note("no API key: downloading the weights and the dataset with one-time links instead")
                if not links:
                    raise SystemExit("no API key and no links")
                link_file = Path(os.environ.get("RUNNER_TEMP", "/tmp")) / "links.json"
                link_file.write_text(json.dumps(links))
                os.chmod(link_file, 0o600)
                code = f"bash {shlex.quote(str(ci_dir / 'download_private_assets.sh'))} {shlex.quote(str(link_file))} roboflow-assets"
                entry["replaced"] = "download with one-time links"

        started = time.time()
        status = shell.run(code, log_path, args.timeout)
        entry.update({"status": "ran" if status == 0 else "failed", "exit": status, "seconds": round(time.time() - started, 1)})
        print(f"----- block {block['index']}: exit {status} in {entry['seconds']} s", flush=True)
        if status != 0:
            failed = True
            continue

        if "-m venv .venv" in block["code"]:
            start_coverage(shell, logs)
        if 'export ROBOFLOW_API_KEY="YOUR_API_KEY"' in block["code"] and snippet_info.get("weights_sha256"):
            same = sha256(shell.cwd / "roboflow-assets" / "weights.pt") == snippet_info["weights_sha256"]
            entry["same_weights_as_docs_snippet"] = same
            note(f"weights.pt from the script is {'the same file as' if same else 'DIFFERENT from'} the docs snippet's")
        if block["code"].startswith("open ") and "PCBInspector.app" in block["code"]:
            time.sleep(8)
            subprocess.run(["screencapture", "-x", str(logs / "app-open.png")], check=False)
            running = subprocess.run(["pgrep", "-x", "PCBInspector"], capture_output=True, text=True).stdout.split()
            entry["app_processes_after_open"] = len(running)
            note(f"after open: {len(running)} PCBInspector process(es), screenshot saved; closing the app")
            subprocess.run(["pkill", "-x", "PCBInspector"], check=False)

    (logs / "tutorial-run.json").write_text(json.dumps(
        {"reader_folder": str(shell.cwd), "blocks": manifest}, indent=2))
    commands = [e for e in manifest if e["kind"] in ("command", "snippet")]
    ran = sum(e.get("status") == "ran" for e in commands)
    note(f"{ran} of {len(commands)} runnable blocks ran; reader folder {shell.cwd}")
    (logs / "reader-folder.txt").write_text(str(shell.cwd))
    # The saved shell state holds the environment, with the API key when there is one.
    shutil.rmtree(shell.state, ignore_errors=True)
    # The results branch is public: no secret value may stay in a log file.
    secrets_found = scrub(logs, [v for v in [env.get("ROBOFLOW_API_KEY"), *(links or {}).values()] if v])
    if secrets_found:
        note(f"removed a secret value from {secrets_found} log file(s)")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
