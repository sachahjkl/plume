# Markdown preview

Markdown documents (`.md`, `.markdown`, `.mdown`, `.mkd`, or a document whose language is set to Markdown) can be
viewed rendered with `trame:markdown`, either in place of the editor (Ctrl+Shift+V) or side by side with live updates
(Ctrl+Alt+V).

## Off the interface thread

The interface thread never parses Markdown and never flattens the document's blocks:

- When preview opens or the document changes while preview is open, `markdown_preview_follow` schedules a worker on
  `app.bg` (immediately on open, after a short debounce of `PREVIEW_DEBOUNCE_MS` while typing).
- The worker retains the document's `text.Version`, joins it with `text.whole_text` into a heap buffer, parses it into
  a heap-allocated `markdown.Doc` with `markdown.read`, and posts the result back via `ui.post`.
- The interface thread installs the parsed `markdown.Doc` and its source buffer, and hands them to `markdown.view`.
  Because `markdown.Doc` caches by source address and length, `markdown.read` inside `markdown.view` returns at once
  without reparsing.
- Stale revisions are discarded; edits that arrive while a parse is in flight trigger one more parse when it finishes.

## Side-by-side layout and scroll sync

Side-by-side mode places the editor on the left and the preview scroll box on the right with a `ui.splitter` between
them (default 50 / 50, clamped to 20–80 %). Scroll positions sync proportionally using each scroll box's `ui.view_limit`:
whichever pane moved since the last frame drives the other's `view_target.y`.

## Links

Links clicked in the preview open through `launch(.Url, ...)` only for `http://` and `https://` addresses.
