"""Find and use interface elements of Xcode through the macOS accessibility API. Used only for CI screenshots.

xcode_ui.py dump FILE            write all elements of the front window
xcode_ui.py press TEXT           press the first element whose title or description is TEXT
xcode_ui.py select-first-row     select the first row of the project navigator
"""

import sys
from collections import deque

from AppKit import NSWorkspace
from ApplicationServices import (
    AXIsProcessTrusted,
    AXUIElementCopyAttributeValue,
    AXUIElementCreateApplication,
    AXUIElementPerformAction,
    AXUIElementSetAttributeValue,
)


def get(element, name):
    error, value = AXUIElementCopyAttributeValue(element, name, None)
    return value if error == 0 else None


def walk(root, limit=30000):
    queue, seen = deque([(root, 0)]), 0
    while queue and seen < limit:
        element, depth = queue.popleft()
        seen += 1
        yield element, depth
        for child in get(element, "AXChildren") or []:
            queue.append((child, depth + 1))


def texts(element):
    return [str(get(element, name) or "") for name in ("AXTitle", "AXDescription", "AXValue")]


apps = [a for a in NSWorkspace.sharedWorkspace().runningApplications() if a.bundleIdentifier() == "com.apple.dt.Xcode"]
print("trusted:", AXIsProcessTrusted(), "running:", len(apps))
xcode = AXUIElementCreateApplication(apps[0].processIdentifier())
command = sys.argv[1]
if command == "dump":
    with open(sys.argv[2], "w") as file:
        for element, depth in walk(xcode, 6000):
            line = " | ".join(t[:80].replace("\n", " ") for t in texts(element))
            file.write(f"{'  ' * depth}{get(element, 'AXRole')} | {line}\n")
elif command == "press":
    for element, _ in walk(xcode):
        if sys.argv[2] in texts(element)[:2]:
            error = AXUIElementPerformAction(element, "AXPress")
            print("press", get(element, "AXRole"), texts(element), "error", error)
            if error == 0:
                break
    else:
        sys.exit(f"{sys.argv[2]} was not found")
elif command == "select-first-row":
    for element, _ in walk(xcode):
        if get(element, "AXRole") == "AXOutline":
            rows = get(element, "AXRows") or []
            print("outline rows:", len(rows), texts(element))
            if rows:
                print("select error", AXUIElementSetAttributeValue(rows[0], "AXSelected", True))
                break
