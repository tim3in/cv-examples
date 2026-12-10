"""Print the UDID of an available iPhone simulator, preferring the newest iOS and an iPhone 17 Pro."""

import json
import re
import subprocess
import sys

PREFERRED = ["iPhone 17 Pro", "iPhone 17", "iPhone 16 Pro", "iPhone 16"]


def version_key(runtime: str) -> tuple[int, ...]:
    match = re.search(r"iOS-(\d+)-(\d+)", runtime)
    return tuple(int(part) for part in match.groups()) if match else (0, 0)


def main() -> None:
    listing = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
    runtimes = sorted((r for r in listing["devices"] if "iOS" in r), key=version_key, reverse=True)
    for runtime in runtimes:
        phones = [d for d in listing["devices"][runtime] if d["name"].startswith("iPhone")]
        for name in PREFERRED:
            for device in phones:
                if device["name"] == name:
                    print(device["udid"])
                    print(f"{name} on {runtime}", file=sys.stderr)
                    return
        if phones:
            print(phones[0]["udid"])
            print(f"{phones[0]['name']} on {runtime}", file=sys.stderr)
            return
    sys.exit("No iPhone simulator found")


if __name__ == "__main__":
    main()
