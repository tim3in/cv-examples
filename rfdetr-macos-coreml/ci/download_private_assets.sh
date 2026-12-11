#!/usr/bin/env bash
# Downloads the trained weights and the dataset export with the links received for this run.
# receive_private_links.py has already masked both links in the log, and curl never prints a URL here.
# Usage: download_private_assets.sh <links.json> <destination folder>
set -euo pipefail
LINKS="$1"
DEST="$2"
mkdir -p "$DEST"

link() {
  python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$LINKS" "$1"
}

curl -fsS --retry 3 -o "$DEST/weights.pt" "$(link weights_url)"
curl -fsSL --retry 3 -o "$DEST/dataset.zip" "$(link dataset_url)"
unzip -q -o "$DEST/dataset.zip" -d "$DEST/dataset"
rm -f "$DEST/dataset.zip" "$LINKS"

echo "weights.pt: $(du -h "$DEST/weights.pt" | cut -f1), sha256 $(shasum -a 256 "$DEST/weights.pt" | cut -c1-16)"
for split in train valid test; do
  if [ -d "$DEST/dataset/$split" ]; then
    echo "$split: $(find "$DEST/dataset/$split" -type f ! -name '*.json' | wc -l | tr -d ' ') images"
  fi
done
