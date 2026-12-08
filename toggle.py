#!/usr/bin/env python3
"""Set one checkbox in a PROGRESS.md.

Usage: toggle.py <projects-root> <file> <line> <0|1> <expected-task-text>

The line is only changed if it is still a checkbox task whose text matches
what the widget showed, so an edit made in the meantime is never clobbered.
The file is rewritten in place (same inode) so file watchers keep working.
"""
import os
import re
import sys

TASK = re.compile(r"^(\s*[-*+]\s+\[)([ xX])(\]\s+)(.*?)(\r?\n?)$")
MAX_FILE = 256 * 1024


def clip(text, limit=160):
    text = " ".join(text.split())
    return text if len(text) <= limit else text[: limit - 1] + "…"


def main():
    if len(sys.argv) != 6:
        sys.exit("usage: toggle.py <projects-root> <file> <line> <0|1> <expected-text>")
    root, path, line_no, state, expected = sys.argv[1:6]
    root = os.path.realpath(os.path.expanduser(root))
    path = os.path.realpath(path)
    # Only a PROGRESS.md directly inside a project folder of the root.
    if os.path.basename(path) != "PROGRESS.md" or os.path.dirname(os.path.dirname(path)) != root:
        sys.exit("refusing: not a PROGRESS.md in a project under " + root)
    if not line_no.isdigit() or state not in ("0", "1"):
        sys.exit("bad arguments")
    if os.path.getsize(path) > MAX_FILE:
        sys.exit("file too large")

    with open(path, "r+", encoding="utf-8", newline="") as f:
        lines = f.readlines()
        i = int(line_no) - 1
        if not 0 <= i < len(lines):
            sys.exit("line out of range")
        m = TASK.match(lines[i])
        if not m or clip(m.group(4)) != expected:
            sys.exit("line changed since last scan")
        lines[i] = m.group(1) + ("x" if state == "1" else " ") + m.group(3) + m.group(4) + m.group(5)
        f.seek(0)
        f.write("".join(lines))
        f.truncate()


if __name__ == "__main__":
    main()
