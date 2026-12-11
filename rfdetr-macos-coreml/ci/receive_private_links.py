"""Receive the Roboflow access for this workflow run: a short-lived API key or one-time download links.

This repository is public, so its Actions logs and branches are public too. The trained weights come
from a private Roboflow workspace, and neither the API key nor a signed download URL may appear in a
log or a commit. Nothing is stored as a secret.

1. The runner makes an RSA key pair. The private key never leaves the runner.
2. It pushes the public key to the channel branch, tagged with the run ID.
3. The operator encrypts the values with that public key (send_private_links.py) and pushes the reply.
4. The runner decrypts the reply, masks every value in the log, and writes the values to --output.
   ci/run_tutorial.py reads that file, deletes it, and keeps the key only in its own environment.

Usage (in the workflow):
    python ci/receive_private_links.py --branch rfdetr-macos-coreml-channel --output "$RUNNER_TEMP/secrets.json"
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import tempfile
import time
from pathlib import Path

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding, rsa
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


def git(*args: str, cwd: Path, check: bool = True) -> subprocess.CompletedProcess:
    return subprocess.run(["git", *args], cwd=cwd, check=check, capture_output=True, text=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--branch", required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--timeout", type=int, default=1200, help="Seconds to wait for the reply")
    args = parser.parse_args()

    run_id = os.environ["GITHUB_RUN_ID"]
    remote = f"https://x-access-token:{os.environ['GH_TOKEN']}@github.com/{os.environ['GITHUB_REPOSITORY']}.git"

    key = rsa.generate_private_key(public_exponent=65537, key_size=3072)
    public_pem = key.public_key().public_bytes(
        serialization.Encoding.PEM, serialization.PublicFormat.SubjectPublicKeyInfo).decode()

    work = Path(tempfile.mkdtemp())
    git("init", "-q", "-b", args.branch, cwd=work)
    git("config", "user.name", "github-actions[bot]", cwd=work)
    git("config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com", cwd=work)
    request = {"run_id": run_id, "public_key": public_pem, "created": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    (work / "request.json").write_text(json.dumps(request, indent=2))
    git("add", "request.json", cwd=work)
    git("commit", "-q", "-m", f"Public key for run {run_id}", cwd=work)
    git("push", "-q", "-f", remote, f"HEAD:refs/heads/{args.branch}", cwd=work)
    print(f"public key for run {run_id} pushed to {args.branch}, waiting for the reply")

    reply_name = f"reply-{run_id}.json"
    deadline = time.time() + args.timeout
    last_note = 0.0
    while time.time() < deadline:
        fetched = git("fetch", "-q", "--depth", "1", remote, args.branch, cwd=work, check=False)
        if fetched.returncode == 0:
            shown = git("show", f"FETCH_HEAD:{reply_name}", cwd=work, check=False)
            if shown.returncode == 0:
                reply = json.loads(shown.stdout)
                aes_key = key.decrypt(
                    base64.b64decode(reply["key"]),
                    padding.OAEP(mgf=padding.MGF1(algorithm=hashes.SHA256()), algorithm=hashes.SHA256(), label=None))
                plain = AESGCM(aes_key).decrypt(
                    base64.b64decode(reply["nonce"]), base64.b64decode(reply["ciphertext"]), run_id.encode())
                links = json.loads(plain)
                # Mask every value before anything else can print it.
                for value in links.values():
                    print(f"::add-mask::{value}", flush=True)
                args.output.write_text(json.dumps(links))
                os.chmod(args.output, 0o600)
                print(f"received {len(links)} private value(s): {', '.join(sorted(links))}")
                return
        if time.time() - last_note > 60:
            print(f"still waiting for {reply_name}", flush=True)
            last_note = time.time()
        time.sleep(10)
    raise SystemExit(f"no reply for run {run_id} within {args.timeout} s")


if __name__ == "__main__":
    main()
