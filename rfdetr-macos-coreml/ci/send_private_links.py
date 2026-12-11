"""Encrypt private download links for a waiting workflow run and push them to the channel branch.

The counterpart of receive_private_links.py. Start the workflow by hand with weights_from_link set to true,
then run this on your own machine while the workflow waits. Only the runner that made the public key can
decrypt the reply.

Usage:
    WEIGHTS_URL=... DATASET_URL=... python ci/send_private_links.py \
        --repo tim3in/cv-examples --branch rfdetr-macos-coreml-channel --run-id 123456789
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import subprocess
import tempfile
from pathlib import Path

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.ciphers.aead import AESGCM


def git(*args: str, cwd: Path) -> str:
    return subprocess.run(["git", *args], cwd=cwd, check=True, capture_output=True, text=True).stdout


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", required=True, help="owner/name")
    parser.add_argument("--branch", required=True)
    parser.add_argument("--run-id", required=True)
    args = parser.parse_args()

    links = {"weights_url": os.environ["WEIGHTS_URL"], "dataset_url": os.environ["DATASET_URL"]}
    work = Path(tempfile.mkdtemp())
    remote = f"https://github.com/{args.repo}.git"
    git("clone", "-q", "--depth", "1", "--branch", args.branch, remote, str(work), cwd=Path("/"))
    request = json.loads((work / "request.json").read_text())
    if request["run_id"] != args.run_id:
        raise SystemExit(f"the channel holds a key for run {request['run_id']}, not {args.run_id}")

    public_key = serialization.load_pem_public_key(request["public_key"].encode())
    aes_key = AESGCM.generate_key(bit_length=256)
    nonce = os.urandom(12)
    reply = {
        "key": base64.b64encode(public_key.encrypt(
            aes_key, padding.OAEP(mgf=padding.MGF1(algorithm=hashes.SHA256()), algorithm=hashes.SHA256(), label=None))
        ).decode(),
        "nonce": base64.b64encode(nonce).decode(),
        "ciphertext": base64.b64encode(
            AESGCM(aes_key).encrypt(nonce, json.dumps(links).encode(), args.run_id.encode())).decode(),
    }
    (work / f"reply-{args.run_id}.json").write_text(json.dumps(reply, indent=2))
    git("add", f"reply-{args.run_id}.json", cwd=work)
    git("-c", "user.name=tim3in", "-c", "user.email=tim3in@users.noreply.github.com",
        "commit", "-q", "-m", f"Encrypted links for run {args.run_id}", cwd=work)
    git("push", "-q", "origin", f"HEAD:{args.branch}", cwd=work)
    print(f"encrypted reply for run {args.run_id} pushed to {args.branch}")


if __name__ == "__main__":
    main()
