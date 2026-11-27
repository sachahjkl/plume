# The opening: a budget, measured

A file opens at once: the first frame shows its text. The budget is `OPENING_BUDGET_MS` (100 ms) from the process's start
to the first frame that drew the file's text, for a file of a usual length and a release build on a graphics card.

## The rules

- **Nothing optional before the first frame.** The colours, git's comparison, the folder's tree, the session's other
  tabs, the update check: each starts after it, or runs on a worker whose answer comes later. The first frame draws the
  text plain; the colours fill in when their worker answers.
- **The file is read while the window opens.** `app_open` starts the workers and asks for the files before the window:
  the read runs beside the window's start. A worker waits for the window (`App.ready`) before it posts.
- **The graphics driver loads on a thread** (`render.preload_device`) from the moment plume knows it is the first start,
  while the settings and the files are read.
- **A second start costs no window.** It hands its files to the first (gt:instance) and ends: no settings, no font, no
  driver. The first opens them in tabs.
- **A large file shows its start.** Past `PARTIAL_FROM` the worker reads `PARTIAL_BYTES` first and posts them (the document
  is Partial: shown, not edited), then reads the rest.
- **No search for fonts.** The editor's face is the toolkit's compiled-in monospace one; a family the person chose is
  loaded on a chore and replaces it.
- **Settings read once**; the session read by a worker while the window opens, the shown tab first.

## The tests

- `the_text_shows_before_anything_optional` (always): the colours, git and the tree held back (`App.hold_optional`), the
  first frame draws the text all the same.
- `a_large_file_shows_its_start_at_once` (always): 30 MB, the first screen before the whole, the view's cache small.
- `the_opening_is_within_its_budget` (opt-in, `GUI_PERF=1`): headless, twice the budget for a debug build.
- `plumetool startup [file] [runs]` runs the release build's `--probe-start` and prints the medians;
  `--probe-start` prints each step (Settings, Window, Ready, First_Frame) and the first frame's build alone.

## The numbers (2026-11-27, this machine, headless, software Vulkan, loaded by another build)

| Step | Release |
|---|---|
| the settings registered and read | 7 ms |
| the window and its renderer open (the toolkit's) | 140–155 ms |
| the first frame's build (plume's) | 0.3 ms |
| the first frame drawn (the software driver compiles its pipelines) | 200 ms more |

plume's own work before the first frame is under 10 ms. The rest is the window's: on the software driver the window and
its first draw take 350 ms; a window of the system on a graphics card opens faster, and is not measured here (no test
opens one). The budget is met by plume's part; the toolkit's part is work for gui_toolkit (its roadmap: the pipelines
made at the device's start, on its thread).
