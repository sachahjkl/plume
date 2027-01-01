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
- **Mark submitted pictures from the main window.** Read `picture_submitted` in the main host's `after_frame`.
  It reports an accepted window presentation or a final GPU submission offscreen. Timing samples can include skipped
  frames. Mark the first text frame only when the submitted picture contains the current document.
  Each build starts with no document recorded. Keep the time of the first build separate.
- **Start deferred work once.** Wait for a picture that shows the current document's text or its opening error.
  An error takes precedence over any partial text left by a failed read. It does not mark the first text frame.
  Text from another pane does not count.
  If the editor has no tabs and no session restore is pending, poll startup replies on the turn after the first
  submission. Run that turn without waiting for input. A partial redraw can skip an unchanged picture.
- **Resume restored tabs in order.** After the first text or error picture, examine one tab per turn.
  A cursor follows the document list when a tab closes. No background read keeps a document pointer.
  Process explicit openings first. Queue background reads at lower priority and request another turn while tabs remain.
- **Start the shared chores before opening the host.** If the pool is unavailable, the startup worker
  fails before preparing DevTools or opening the app stores. This prevents UI initialization from retrying pool creation.
  If the caller holds the instance claim, it releases the claim through the normal startup failure path.
- **Prepare the profile before opening the host.** The startup worker loads preferences and starts their mirror at its
  final address. The mirror uses the loaded registry and writes back to the same file. Its initial state needs no write.
  Resolve the dialog history path on that worker. The host only attaches it and asks the chores to read it.
  Offscreen starts use no profile unless a test supplies its own paths.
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
- **Report only a measured opening.** The offscreen probe waits on host events within a deadline.
  With a file, report the first text frame in the format that `plumetool startup` reads.
  With no file, report the first frame. If the required measure is missing, report failure and close the app.

## The tests

- `the_text_shows_before_anything_optional` (always): the colours, git and the tree held back (`App.hold_optional`), the
  first frame draws the text all the same.
- `a_large_file_shows_its_start_at_once` (always): 30 MB, the first screen before the whole, the view's cache small.
- `the_opening_is_within_its_budget` (opt-in, `GUI_PERF=1`): plume's own part under a tenth of the budget; the whole printed.
- `a_second_open_is_quick` (opt-in): the hand-over through the instance and the frames to the new tab's text, under the budget.
- `start_steps_record_the_toolkit_and_plume` (always): opening a file through `app_open` (`host.host_open`) marks both
  the toolkit's steps (the early device asked, window, interface font, renderer) and plume's own steps (settings, file
  read, window, watch, ready, first frame, first text frame) in `base.start_steps`.
- `opening_error_releases_restored_tabs_after_a_picture` (always): a held build of the opening error does not release
  the other pane. A picture of the error releases it and leaves the first text frame unmarked.
- `opening_ignores_builds_without_a_picture` (always): a timing sample without a submission does not mark the first image.
- `opening_without_tabs_waits_for_pictures` (always): the empty opening gets one turn for replies even if partial redraw
  skips the next picture.
- `session_restores_one_tab_per_turn_after_the_opening` (always): background reads keep document order across turns
  and removals. An explicit open can load a later tab first.
- `startup_probe_rejects_missing_measurement` (always): a deadline, an opening error and a closed app cannot yield a measure.
- `plumetool startup [file] [runs]` runs the release build's `--probe-start` and prints the medians of the headline
  times and of every step in `base.start_steps`. `--probe-start` opens through `host.host_open` (which preloads the
  graphics device early) and reads `base.start_steps` from process start. It prints the window and requested frame
  times on stdout. It prints the toolkit and Plume steps plus the first build time on stderr.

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
