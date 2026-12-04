#!/usr/bin/env python3
"""Checks one layout line of the debug APK's log (src/screen.rs, log_layout):

    layout: screen X0,Y0,X1,Y1 safe X0,Y0,X1,Y1 | name=X0,Y0,X1,Y1 ...

    python3 -I scripts/ci/layout_check.py DENSITY NAME... < line

Every control NAME must be there, inside the screen and inside the safe area
(not under a system bar, the display cutout or the gesture area), at least
48 dp each way where it is a button, and not overlapping another control.
Prints "NAME CX CY" (the centre, in pixels) for each, and for the seek bar
also "seek25 X Y" (a quarter along) and "seek100 X Y" (the very end); a problem: the reasons on stderr,
exit status 1.
"""
import sys


def rect(text):
    x0, y0, x1, y1 = (float(v) for v in text.split(","))
    return x0, y0, x1, y1


def main():
    density = float(sys.argv[1])
    wanted = sys.argv[2:]
    line = sys.stdin.read().strip()
    if "layout: screen" not in line:
        sys.exit("no layout line")
    head, _, rest = line.partition("|")
    parts = head.split()
    screen = rect(parts[parts.index("screen") + 1])
    safe = rect(parts[parts.index("safe") + 1])
    controls = {}
    for item in rest.split():
        name, _, value = item.partition("=")
        controls[name] = rect(value)
    problems = []
    min_px = 48 * density / 160 - 1.5
    slack = 1.5
    for name in wanted:
        if name not in controls:
            problems.append(f"{name}: not drawn")
            continue
        x0, y0, x1, y1 = controls[name]
        if x0 < screen[0] - slack or y0 < screen[1] - slack or x1 > screen[2] + slack or y1 > screen[3] + slack:
            problems.append(f"{name}: off the screen {controls[name]} (screen {screen})")
        if x0 < safe[0] - slack or y0 < safe[1] - slack or x1 > safe[2] + slack or y1 > safe[3] + slack:
            problems.append(f"{name}: outside the safe area {controls[name]} (safe {safe})")
        if name != "seek" and (x1 - x0 < min_px or y1 - y0 < min_px):
            problems.append(f"{name}: smaller than 48 dp ({x1 - x0:.0f} x {y1 - y0:.0f} px)")
    names = [n for n in wanted if n in controls]
    for i, a in enumerate(names):
        for b in names[i + 1:]:
            ax0, ay0, ax1, ay1 = controls[a]
            bx0, by0, bx1, by1 = controls[b]
            if min(ax1, bx1) - max(ax0, bx0) > slack and min(ay1, by1) - max(ay0, by0) > slack:
                problems.append(f"{a} and {b} overlap")
    for name in names:
        x0, y0, x1, y1 = controls[name]
        print(f"{name} {(x0 + x1) / 2:.0f} {(y0 + y1) / 2:.0f}")
        if name == "seek":
            # (the bar's line runs 12 points in from either end)
            inset = 12 * density / 160
            print(f"seek25 {x0 + inset + (x1 - x0 - 2 * inset) * 0.25:.0f} {(y0 + y1) / 2:.0f}")
            # (past the line's end: the bar takes the tap as 1.00)
            print(f"seek100 {x1 - inset / 2:.0f} {(y0 + y1) / 2:.0f}")
    if problems:
        print("\n".join(problems), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
