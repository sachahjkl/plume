# LPF: language intelligence

## Completion edits

The [action host](lpf-actions.md) uses completions as the first single-document transaction.
Reject a plan from an earlier client generation. Discard pending and open completions before an explicit provider restart.

The provider resolves the expression before a dot. Only it knows the receiver type, compatible calls and import syntax.
Plume requests LPF edit plans and keeps the response pool alive until the menu closes. Reject a late result if
the selection, revision or document changed. A plain completion uses the result range. A plan supplies its own
replacement and an optional earlier insertion. Both edits form a single undo step.

Parameter stops are UTF-8 byte ranges in the replacement, independent of language. Tab and Shift+Tab select them.
An edit inside the current parameter moves the later ranges by its byte delta. Leaving the range, undo or Escape
ends navigation. The last Tab puts the caret after the call. Keep the selected suggestion visible in a bounded list.
The whole row is a target. Inset its contents, not the hover or selection background.

Plume uses the LPF discovery contract and the standard library transport. The editor knows no provider names.
Discovery reads installed manifests off the interface thread. An explicit association wins, even when its executable is missing.
No match means no disclosure of document text. Cache the route at open and resync, never search the filesystem on an edit.
The status bar caches both matches and misses by catalog generation. Invalidate the cache when the document path changes.
One worker owns one executable, queue, supervisor and document mirror. A slow handshake must not delay another language.
Keep settings, status and restart bound to the same executable. Use the same command for the first launch and recovery.

## Threading and opening budget

- **Lazy startup:** LPF never starts before the first frame (`app_after_first_frame` starts it lazily so the opening budget is unchanged; headless tests opt in via `lpf_start`).
- **Dedicated worker:** all shared-memory setup (`memfd`), provider child spawning (`transport.Supervisor`), ring pushes/pops, and crash recovery run on a dedicated background worker thread. The UI thread only retains an immutable `^text.Version` and enqueues a command.
- **Router ingress:** the interface publishes commands in order without taking a lock or waking a thread. The router polls for commands. Its endpoints still use the provider doorbell.
- **UI delivery:** `ui.post` delivers results before input. Diagnostics also have a bounded queue for the draw pass.

## Diagnostics before paint

The normal post queue runs before the keystroke. A check that finishes during layout can still affect that frame.
After shortcuts, send ordinary typing from the focused document before building the page. A pointer press, a drag,
completion navigation or a change of focus leaves input to the editor box. Use one LPF edit for one replacement.
Queue automatic completion at the end of the build. Providers can then start checking before they receive optional queries.
Compound edits still send the resulting snapshot. Never send both forms for the same change.
Keep geometry only for visible rows. A stale batch can hide an already queued reply for the edit.
At late draw, inspect up to eight batches in order. Stop at the first valid batch, even for another document.
This bounds discarded work without making one busy document starve the others. Never wait for a reserved slot.
Each successful push keeps its ordinary UI post. It wakes the window and drains one batch if any remain.
The draw runs late but keeps its place under the minimap and popups. A topmost overlay can cover controls.
The gutter and text read the same hints. Never drain arbitrary UI callbacks during drawing: they can close tabs or change layout.
Both paths consume the same queue.
Only a matching document and revision can replace hints. An empty batch removes the previous diagnostic.

## Waking the worker

The queue and the provider must wake the same wait. Otherwise an edit can spend the full 8 ms provider timeout in the queue.
The worker reads the doorbell sequence before it checks the queue. It publishes the channel under the queue lock only while it waits.
The router owns the route from document ID to endpoint. Only an open or full sync needs the extension.
Save As closes the old route and advances the revision even if the bytes stay identical. Otherwise a late diagnostic can follow the old path.
The worker clears the channel under the same lock before recovery or shutdown can unmap it.
The router wakes only the selected endpoint. Reload retires all queues before the new registry takes ownership.
Tag replies with the settings generation. A document revision alone cannot distinguish two providers for the same text.

## Edit timeline

The LPF inspector can pin one timeline above the status bar. Each document owns its latest edit.
Measure from enqueue to send, send to decoded diagnostics, then to the return of the editor frame that includes them.
The middle interval includes transport and provider work. The last boundary is not monitor scanout.
The next frame can show the final duration without delaying the diagnostic frame.
Count editor builds between the edit and the draw that reads its diagnostics. Zero means the same build, not zero latency.
Record the first diagnostic queue check in the edit frame, even when the queue is empty.
Compare it with the worker's decode time. A decoded batch still has to reach the queue, so the frame gap is decisive.

Separate the live measurement from the displayed sample. Hold a completed revision for at least 1.6 seconds.
During a burst, skip intermediate samples and show the latest completed revision when the hold ends.
Keep the values in fixed positions because a short stage can occupy less than one pixel.
Use Trame's timeline to compare the three stages of the displayed revision. Keep integer nanoseconds until formatting.
Omit empty intervals from the lane, but keep their numeric values. The total is not a fourth interval.
Clear the selection when a new sample replaces the displayed one. Its boundaries belong to the old revision.
Fade the emphasis on the values, never interpolate measurements or delay input.

Keep the send clock on the worker's document. A shared clock attributes one tab's response to another tab's edit.
Only the matching revision can complete a pending sample. A superseding edit replaces it.
Do not count time spent on a hidden tab as rendering time.

## Byte offsets

F12 and the hover card share one destination: a document ID or an external path, plus a byte offset.
An external location has no open document ID. Convert its offset only when the full target text is ready.

`plume_text.Version` keeps `first_byte: []int` alongside `first_line: []int` (`src/text/version.fm`). `text.pos_to_byte` and `text.byte_to_pos` convert between Plume's `(line, col)` places and LPF's UTF-8 byte offsets in O(log blocks).

## UI surfaces

Definitions and references use the editor's navigation history. Remember the caller before opening a file,
not the temporary caret at the start of the loading tab. A delayed definition must not move a different document.
Module documentation uses the same hover fields as other symbols. The provider owns lookup and extracts the comments.

Keep compiler evidence separate from documentation. Negotiate structured evidence with the provider.
Never parse an English sentence to decide whether a call blocks. A search limit says nothing about safety.
File access and blocking are independent. Accept file contracts and evidence only when the provider also negotiates
`CAP_HOVER_FILESYSTEM`. A missing record says nothing about file access. Keep each jump tied to its own evidence.
Show a shared call path or search limit once when both searches stop at the same place for the same reason.
Show the effect, the strength of the conclusion and the reason for an incomplete search in the editor's language.
For a known path, preserve the order of calls and bindings. Give each source a compact location and a direct jump.
Keep full paths available on demand. Do not repeat the declaration as both the heading and a one-step trace.

Long signatures wrap at argument boundaries before splitting an identifier. Keep syntax colours, the active parameter
and the original bytes for copying. Bound the height so evidence and navigation remain reachable on a short screen.
If font metrics or the viewport change the wrapping, keep a scroll targeted at the end on the last line.
Keep an interior scroll target unchanged, subject to the new bounds.
Prepare Markdown on the provider worker. Keep the source with the parsed blocks because runs borrow its bytes.
Scroll the documentation independently so long examples leave the definition action accessible.

Use the normal control height for hover actions. Keep F12 beside the definition action and the copy icon at the other end.

A pointer hover belongs to one visit to a word. Leaving it resets the dwell timer and permits a new request at the same position.

- **Diagnostics:** LPF diagnostics map into `Doc.hints` with `recipe = "LPF"` so they reuse Plume's existing wavy underlines, margin dots, inline messages, and tooltips without clobbering recipe-run hints.
- **Rich hover card:** hovering a word (or running `Show_Hover`) opens an interactive `ui.popover` with symbol kind, a syntax-highlighted signature in the selected monospace font, full multi-line doc comments, and clickable **Go to definition** and **Copy signature** buttons.
- **Completions:** typing an identifier of 2+ characters (or `Ctrl+Space`) opens a caret-anchored `ui.popover` navigated by `Up`/`Down`/`Tab`/`Return`/`Escape` or pointer click.
- **Go to definition:** `F12`, `Ctrl+Click`, or clicking **Go to definition** inside the hover card jumps directly to the declaration.
- **Debug panel (`LPF`):** `PANEL_LPF` in the debug window (`Ctrl+Alt+Shift+D`, or clicking the status bar LPF badge) shows live provider state, PID, restarts, `memfd` size, `Ring_A`/`Ring_B` cursor bars, microsecond latency plots, wire log, and a **Kill provider (SIGKILL)** button for live resilience testing.
  Tool requests can run the same panel outside a frame. Keep the counters available to tools.
  Build the meters and event rows only through `debug.widget`. A current window can belong to another panel.
  Release builds for Linux, Windows and macOS disable the debug window, the DevTools endpoint and debug mode.
  The debug window works independently of the endpoint. Keep the development and test defaults.

## Crash isolation and recovery

If the out-of-process provider dies (`SIGKILL`, `SIGSEGV`) or corrupts shared memory, the supervisor's waiter detects death immediately, kills any corrupt child, respawns a fresh provider over a new `memfd`, and resyncs every open document from the worker's retained `^text.Version` snapshots without interrupting typing.
