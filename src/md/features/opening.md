# The opening: a budget, measured

A file opens at once: the first frame shows its text. The budget is `OPENING_BUDGET_MS` (100 ms) from the process's start
to the first frame that drew the file's text, for a file of a usual length and a release build on a graphics card.

## The rules

- **Use the saved zoom for the first frame.** A startup worker loads preferences, zoom, recent files and view
  state before the host opens. It fills the final stores in place: their writers keep pointers to them.
  The interface takes ownership only after initialization succeeds. A later zoom change moves the caret
  and changes line wrapping. A second opening can reuse a thread that already drew a window.
  The worker also assigns the registered preferences to settings pages once. This keeps registry scans out of the
  interface builds that use those lists.

- **Nothing optional before the first frame.** The colours, git's comparison, the folder's tree, the session's other
  tabs, the update check: each starts after it, or runs on a worker whose answer comes later. The first frame draws the
  text plain; the colours fill in when their worker answers.
- **Start the shared chores before opening the host.** If the pool is unavailable, the startup worker
  fails before preparing DevTools or opening the app stores. This prevents UI initialization from retrying pool creation.
  If the caller holds the instance claim, it releases the claim through the normal startup failure path.
- **DevTools does not delay a frame.** The startup worker prepares the server after the shared chores start.
  Once the main window opens, the interface submits startup once. The chore reads the environment and opens the listener.
  The app owns any prepared server even if submission fails. A build without DevTools needs no server.
- **Setup opens in a build.** A command-line request sets a flag after the window opens. The main build consumes it
  because the Setup modal needs the current view registry.
- **The file is read while the window opens.** `app_open` starts the workers and asks for the files before the window:
  the read runs beside the window's start. A worker waits for the window (`App.ready`) before it posts.
  An explicit folder is applied after the Files view and the folder watcher are ready.
  If the window fails to open, the workers release their results and stop before the app is freed.
  Finder delivers its paths after the host opens. The editor queues them behind any session restore already in progress.
- **The graphics driver loads on a thread** (`host.program_start` calls `render.preload_device` after DLL search
  restriction) from the moment plume knows it is the first start, while the settings and the files are read.
- **A second start costs no window.** It hands its paths to the first (trame:instance) and ends: no settings, no font, no
  driver. The first opens files in tabs and folders in Files.
- **A large file shows its start.** Past `PARTIAL_FROM` the worker reads `PARTIAL_BYTES` first and posts them (the document
  is Partial: shown, not edited), then reads the rest.
- **No search for fonts.** The editor's face is the toolkit's compiled-in monospace one; a family the person chose is
  loaded on a chore and replaces it. The reading font also loads on a chore. The source does not wait for it.
- **Settings read once**; the session read by a worker while the window opens, the shown tab first.

## The tests

- `the_text_shows_before_anything_optional` (always): the colours, git and the tree held back (`App.hold_optional`), the
  first frame draws the text all the same.
- `a_large_file_shows_its_start_at_once` (always): 30 MB, the first screen before the whole, the view's cache small.
- `the_opening_is_within_its_budget` (opt-in, `GUI_PERF=1`): plume's own part under a tenth of the budget; the whole printed.
- `a_second_open_is_quick` (opt-in): the hand-over through the instance and the frames to the new tab's text, under the budget.
- `start_steps_record_the_toolkit_and_plume` (always): opening a file through `app_open` (`host.host_open`) marks both
  the toolkit's steps (the early device asked, window, interface font, renderer) and plume's own steps (settings, file
  read, window, watch, ready, first frame, first text frame) in `base.start_steps`.
- `plumetool startup [file] [runs]` runs the release build's `--probe-start` and prints the medians of the headline
  times and of every step in `base.start_steps`. `--probe-start` opens through `host.host_open` (which preloads the
  graphics device early), reads `base.start_steps` from the process's start as the system knows it, prints the window
  and first text frame times on stdout, and prints every toolkit and plume step plus the first frame's build on stderr.

## The numbers (2026-11-27, this machine, headless, software Vulkan, a load average of 6 from another build)

Release build, medians:

| What | Time |
|---|---|
| plume's own part before the first frame (settings, the first build) | 8 ms |
| the window and its renderer open (the toolkit's) | 121–145 ms |
| cold start to the first frame that drew a usual file's text | 324–350 ms |
| the same with a 30 MB file (its first 256 KB shown) | 462 ms |
| a second open: the hand-over through the instance | 0.07 ms |
| a second open: the running window drew the new tab's text | 8.6 ms (2 frames) |
| a second start's process (start and end, no window) | under 10 ms |

plume's part meets the budget; the cold start does not, on this renderer: the window, and its first draw on the software
driver (its pipelines compiled at first use, about 200 ms), are the toolkit's. A window of the system on a graphics card
is not measured (no test opens one). The opt-in test holds plume's part to a tenth of the budget and prints the whole;
the work left is the toolkit's (its renderer's pipelines made on the device's thread at the start).
