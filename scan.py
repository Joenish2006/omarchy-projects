#!/usr/bin/env python3
"""Scan a projects folder for PROGRESS.md checklists and print a JSON summary.

PROGRESS.md format:
    # Optional project title
    ## Phase name
    - [x] done task
    - [ ] open task

Usage: scan.py <projects-root>
"""
import json
import os
import re
import subprocess
import sys

MAX_FILE = 256 * 1024
MAX_PROJECTS = 50
MAX_TEXT = 160
MAX_TASKS = 200

TASK = re.compile(r"^\s*[-*+]\s+\[([ xX])\]\s+(.*)$")
H1 = re.compile(r"^#\s+(.+?)\s*$")
H2 = re.compile(r"^##\s+(.+?)\s*$")


def clip(text):
    text = " ".join(text.split())
    return text if len(text) <= MAX_TEXT else text[: MAX_TEXT - 1] + "…"


def git_last_commit(path):
    if not os.path.isdir(os.path.join(path, ".git")):
        return 0
    try:
        out = subprocess.run(
            ["git", "-C", path, "log", "-1", "--format=%ct"],
            capture_output=True, text=True, timeout=3,
        ).stdout.strip()
        return int(out) if out.isdigit() else 0
    except (OSError, subprocess.SubprocessError):
        return 0


def parse(path, folder):
    with open(path, encoding="utf-8", errors="replace") as f:
        content = f.read(MAX_FILE)

    title = None
    phases = []
    current = None
    next_task = None

    for lineno, line in enumerate(content.splitlines(), 1):
        m = H2.match(line)
        if m:
            current = {"name": clip(m.group(1)), "done": 0, "total": 0, "tasks": []}
            phases.append(current)
            continue
        m = H1.match(line)
        if m and title is None:
            title = clip(m.group(1))
            continue
        m = TASK.match(line)
        if m:
            if current is None:
                current = {"name": "Tasks", "done": 0, "total": 0, "tasks": []}
                phases.append(current)
            current["total"] += 1
            checked = m.group(1) in "xX"
            if len(current["tasks"]) < MAX_TASKS:
                current["tasks"].append({"text": clip(m.group(2)), "done": checked, "line": lineno})
            if checked:
                current["done"] += 1
            elif next_task is None:
                next_task = {"phase": current["name"], "text": clip(m.group(2))}

    phases = [p for p in phases if p["total"] > 0]
    done = sum(p["done"] for p in phases)
    total = sum(p["total"] for p in phases)
    current_phase = next((p["name"] for p in phases if p["done"] < p["total"]), None)

    return {
        "id": os.path.basename(folder),
        "title": title or os.path.basename(folder),
        "file": path,
        "done": done,
        "total": total,
        "phases": phases,
        "currentPhase": current_phase,
        "next": next_task,
        "lastActive": max(int(os.path.getmtime(path)), git_last_commit(folder)),
    }


def main():
    root = os.path.expanduser(sys.argv[1] if len(sys.argv) > 1 else "~/Projects")
    projects = []
    try:
        entries = sorted(os.scandir(root), key=lambda e: e.name.lower())
    except OSError:
        entries = []
    for entry in entries:
        if len(projects) >= MAX_PROJECTS:
            break
        if not entry.is_dir() or entry.name.startswith("."):
            continue
        progress = os.path.join(entry.path, "PROGRESS.md")
        if os.path.isfile(progress):
            try:
                projects.append(parse(progress, entry.path))
            except OSError:
                pass
    print(json.dumps({"projects": projects}))


if __name__ == "__main__":
    main()
