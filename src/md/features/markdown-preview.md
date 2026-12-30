# Markdown preview

Markdown documents (`.md`, `.markdown`, `.mdown`, `.mkd`, or a document whose language is set to Markdown) can be
viewed rendered with `trame:markdown`, either in place of the editor (Ctrl+Shift+V) or side by side with live updates
(Ctrl+Alt+V).

The full preview takes keyboard focus when it replaces the editor. Zoom keys then reach the shared zoom zone.
In split mode, keep focus on the editable text.

Full preview gives the prose a centred page with a shorter line measure and a larger title.
Distinguish the page from the surrounding space by colour alone. Keep the title in the document
and the file name in the tab. Put the three modes in a Trame icon segment in the window header.
Use Trame's selection motion, keyboard navigation and accessible names in every Markdown mode.
Show reading zoom in the status bar; line, indentation and format controls belong to the editable view.

Use the chosen prose font and editor zoom in both rendered modes. The default serif face gives long
passages a different rhythm from source text. Keep the split compact so both panes fit together.
Keep the source, code and table sizes independent of prose.

When the main pane switches from source to full preview, Materialize reveals the rendered page
from the top of the reading column. Capture only the outgoing editor pane. Leave tabs, menus and
other panes live. Keep the source in place until the first parse and capture are ready, with a
short deadline. A missing capture, resize or disabled motion opens the preview directly.
Later parses and split mode do not use the effect. Do not retain a capture between switches.

After a Markdown source reaches a software Vulkan window, ask Trame to prepare the overlay once.
A work item on the window queue still delays typing. Give the worker only the frame format and effect.
Do not pass a document, a font atlas or a window handle. A key press can start the preview immediately,
even while preparation runs. Create the window's shader only on demand.
Run preparation in Plume's background pool. A cold software driver can spend several seconds compiling
the transient renderer's pipelines. Plume joins this work during shutdown before it destroys the hosts.
Trame's short chore drain stays available for interface work and does not own this compilation.
The first fraction-zero frame prepares the window pipeline with a transparent tile over the
outgoing capture. Record the tile in the same context as the effect. Keep its state with the
window shader across preview switches so a later opening can reuse the pipeline.
Use the adapter reported during CPU drawing to start before the first Vulkan frame. The offscreen
pass targets the ordinary eight-bit format until the surface reports its actual format.
Start the capture deadline when the renderer receives the request. An earlier frame can still be in flight
when the user presses the shortcut. That time is not a capture timeout.

Limit each elapsed interval to the host’s maximum frame delta. A driver can spend more than half the duration
on the first window draw. Wall time alone skips the visible middle of the effect. Do not disable
depth for the first preview: the next preview then pays the same cost.

The wake requested by the Materialize draw gives the loop another chance before the next refresh.
Read the current monitor mode from the window's display cache, which the pacer already fills.
Do not query the display in the draw or use the pacer's target rate as the monitor rate.
Use half the monitor period, rounded up and capped at 8 ms. From 119 Hz, cap it at 4 ms to
cover both tested modes (120 and 144 Hz), including fractional 120 Hz modes.
Keep 8 ms when the monitor rate is unknown or at most 60 Hz. A desktop-wide rate does not identify this monitor.
The timer does not release a pending frame callback or bypass a pacer slot. Keep 1 ms for the final repaint.

## Off the interface thread

The interface thread never parses Markdown and never flattens the document's blocks:

- When preview opens or the document changes while preview is open, `markdown_preview_follow` schedules a worker on
  `app.bg` (immediately on open, after a short debounce of `PREVIEW_DEBOUNCE_MS` while typing).
- The worker retains the text version. It calls `markdown.viewport_prepare` once to parse the source and index block heights.
- The interface thread keeps the source alive with its document. Trame builds visible blocks and a small margin in the
  existing scroll box. This keeps scroll sync independent of the number of blocks.
- A worker retires the previous document and its cached runs. A stale parse never replaces the current revision.

## Reading width

Trame's reading column keeps the text centred. Both grips change the same logical width. Save it on release.
In full preview, ask Trame to reveal the grips only on hover, keyboard focus or activation.
A narrow pane limits the displayed width without changing the saved value. The split controls the editor's share independently.

A full preview fills its document panel. Before its scroll box has a width, use the panel's laid-out width.
This keeps the first visible column centred and avoids redrawing it at a different position during the reveal.
The side-by-side preview uses its own scroll box width. Both paths use screen pixels and keep the scrollbar's reserve.

## Side-by-side layout and scroll sync

Side-by-side mode places the editor on the left and the preview scroll box on the right with a `ui.splitter` between
them (default 50 / 50, clamped to 20–80 %). Scroll positions sync proportionally using each scroll box's `ui.view_limit`:
whichever pane moved since the last frame drives the other's `view_target.y`.

## Links

Links clicked in the preview open through `launch(.Url, ...)` only for `http://` and `https://` addresses.
