"""Find and use interface elements of Xcode through the macOS accessibility API. Used only for CI screenshots.

xcode_ui.py display              use the largest screen mode up to 1920 points in width
xcode_ui.py dismiss              close the first-launch windows
xcode_ui.py click TEXT           click the first element whose title or description is TEXT
xcode_ui.py click-project        click the project in the project navigator
xcode_ui.py dump FILE            write the elements of all windows
"""

import sys
import time
from collections import deque

import Quartz
from AppKit import NSWorkspace
from ApplicationServices import (
    AXUIElementCopyAttributeValue,
    AXUIElementCreateApplication,
    AXUIElementPerformAction,
    AXValueGetValue,
    kAXValueCGPointType,
    kAXValueCGSizeType,
)

CONTINUE = ("Continue", "Not Now", "Skip", "Done", "Get Started", "Close", "OK", "Trust and Open", "Install")


def get(element, name):
    error, value = AXUIElementCopyAttributeValue(element, name, None)
    return value if error == 0 else None


def walk(root, limit=20000):
    queue, seen = deque([(root, 0)]), 0
    while queue and seen < limit:
        element, depth = queue.popleft()
        seen += 1
        yield element, depth
        for child in get(element, "AXChildren") or []:
            if get(child, "AXRole") not in ("AXMenuBar", "AXMenu"):
                queue.append((child, depth + 1))


def texts(element):
    return [str(get(element, name) or "") for name in ("AXTitle", "AXDescription", "AXValue")]


def press(element):
    print("press", get(element, "AXRole"), texts(element), AXUIElementPerformAction(element, "AXPress"))


def click(element):
    _, origin = AXValueGetValue(get(element, "AXPosition"), kAXValueCGPointType, None)
    _, size = AXValueGetValue(get(element, "AXSize"), kAXValueCGSizeType, None)
    point = (origin.x + min(size.width / 2, 120), origin.y + size.height / 2)
    print("click", get(element, "AXRole"), texts(element), point)
    for kind in (Quartz.kCGEventMouseMoved, Quartz.kCGEventLeftMouseDown, Quartz.kCGEventLeftMouseUp):
        Quartz.CGEventPost(Quartz.kCGHIDEventTap, Quartz.CGEventCreateMouseEvent(None, kind, point, 0))
        time.sleep(0.15)


command = sys.argv[1]
if command == "display":
    screen = Quartz.CGMainDisplayID()
    modes = Quartz.CGDisplayCopyAllDisplayModes(screen, None)
    sizes = [(Quartz.CGDisplayModeGetWidth(m), Quartz.CGDisplayModeGetHeight(m), i) for i, m in enumerate(modes)]
    print("modes", sorted({s[:2] for s in sizes}))
    width, height, index = max(s for s in sizes if s[0] <= 1920)
    _, config = Quartz.CGBeginDisplayConfiguration(None)
    Quartz.CGConfigureDisplayWithDisplayMode(config, screen, modes[index], None)
    print("set", width, height, Quartz.CGCompleteDisplayConfiguration(config, Quartz.kCGConfigureForSession))
    sys.exit()

apps = [a for a in NSWorkspace.sharedWorkspace().runningApplications() if a.bundleIdentifier() == "com.apple.dt.Xcode"]
xcode = AXUIElementCreateApplication(apps[0].processIdentifier())
if command == "dump":
    with open(sys.argv[2], "w") as file:
        for element, depth in walk(xcode, 8000):
            line = " | ".join(t[:80].replace("\n", " ") for t in texts(element))
            file.write(f"{'  ' * depth}{get(element, 'AXRole')} | {line}\n")
elif command == "dismiss":
    for _ in range(6):
        elements = [e for e, _ in walk(xcode, 3000)]
        if any("Get platform SDKs" in t for e in elements for t in texts(e)):
            for element in elements:  # nothing to download, the simulators are installed
                if get(element, "AXRole") == "AXCheckBox" and get(element, "AXValue") == 1:
                    press(element)
            time.sleep(2)
            elements = [e for e, _ in walk(xcode, 3000)]
            print([texts(e) for e in elements if get(e, "AXRole") == "AXButton"])
        button = next((e for e in elements if get(e, "AXRole") == "AXButton" and set(texts(e)[:2]) & set(CONTINUE)), None)
        if button is None:
            break
        press(button)
        time.sleep(5)
elif command == "click":
    for element, _ in walk(xcode):
        if sys.argv[2] in texts(element):
            click(element)
            break
    else:
        sys.exit(f"{sys.argv[2]} was not found")
elif command == "click-project":
    for element, _ in walk(xcode):
        if get(element, "AXRole") == "AXOutline" and get(element, "AXRows"):
            click(get(element, "AXRows")[0])
            break
    else:
        sys.exit("The project navigator was not found")
