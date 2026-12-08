# Projects: an Omarchy bar widget for project progress

Track your projects from the Omarchy bar. Each project keeps a plain-markdown checklist (`PROGRESS.md`) in its own folder. The widget reads those checklists, shows your top project's phase and progress in the bar, and opens a popup with all your projects.

- **Bar label:** the top project's current phase and percentage, e.g. `P0 · 4%`. Hovering shows the next unchecked step. The label turns your theme's urgent colour when the project hasn't been touched for a week.
- **Popup:** every project with a progress bar, its current phase and when you last worked on it.
  - **▲ ▼** reorder projects. The order is remembered, and the top project is the one shown in the bar.
  - Only the first 5 projects are shown; the rest are under **More**.
  - **Click a project's name** to see all its steps, grouped by phase, with checkboxes. Ticking a box writes the change straight into that project's `PROGRESS.md`.
  - **Middle-click a name** to open its `PROGRESS.md` in your editor.
- **Notification:** checking the last step of a phase sends a desktop notification.
- **Plain files:** no database and no account. Your plans live in your project folders, so they can go in git with the code.

## Install

```bash
omarchy plugin add https://github.com/Joenish2006/omarchy-projects --enable
```

Then add a `PROGRESS.md` to any folder in `~/Projects`.

## The `PROGRESS.md` format

```md
# My Robot Arm

## P0 Bring-up
- [x] Install ROS 2
- [ ] Hardware interface

## P1 Calibration
- [ ] Camera intrinsics
- [ ] Hand-eye calibration
```

- `# Title`: the project's display name. Optional; defaults to the folder name.
- `## Phase`: a group of steps. The first phase with an unchecked step is the "current phase".
- `- [ ]` and `- [x]`: steps. `*` and `+` bullets work too.

There's a full example in [`example/PROGRESS.md`](example/PROGRESS.md).

A project is any direct subfolder of the projects folder that contains a `PROGRESS.md`. "Last active" is the newer of the file's modification time and the folder's last git commit.

## Settings

Add settings inline to the widget's bar entry in `~/.config/omarchy/shell.json`:

```json
{ "id": "joenish.projects", "projectsDir": "~/Code", "visibleCount": 5, "staleDays": 7 }
```

| Setting | Default | Meaning |
|---|---|---|
| `projectsDir` | `~/Projects` | Folder whose subfolders are scanned for `PROGRESS.md` |
| `visibleCount` | `5` | Projects shown before the rest go under **More** |
| `staleDays` | `7` | Days without activity before a project is marked stale |

## Hotkey and IPC

```bash
omarchy-shell joenish.projects toggle          # open or close the popup
omarchy-shell joenish.projects expand <folder> # open with one project expanded
```

To open the popup with a key, add a line like this to `~/.config/hypr/bindings.conf`:

```
bindd = SUPER ALT, P, Projects, exec, omarchy-shell joenish.projects toggle
```

## How it works

| File | Role |
|---|---|
| `BarWidget.qml` | The bar label and popup |
| `scan.py` | Reads every `PROGRESS.md` and prints a JSON summary. Runs when the popup opens, once a minute, and right after you save the top project's file. |
| `toggle.py` | Ticks or unticks one step. It only edits a `PROGRESS.md` directly inside a project folder, and only if the line still holds the step you clicked, so an edit you made in the meantime is never overwritten. |
| `i18n/en.json` | Strings. To translate, add a file named after an Omarchy language code, e.g. `de.json`. |

The order of your projects is saved in `~/.local/state/omarchy/joenish.projects/state.json`.

**Requirements:** Omarchy with the Quickshell bar, `python3`, and optionally `git` (for "last active").

**After editing the plugin's files:** run `omarchy restart shell` if the bar doesn't pick up the change.

## License

Research-only: free to use, copy and modify for non-commercial research and educational purposes. Commercial use or redistribution outside those terms needs written permission. See [LICENSE](LICENSE).
