# The editor

plume's editor is its own (src/editor_*.fm). The toolkit's `text_edit` lays out the whole text at each frame and holds
one caret: fine for a field, not for a 100 MB file nor for several carets.

## The boxes

A row: the margin (a box plume draws), the text (a scroll box of the toolkit around one box plume draws, as high as the
rows shown), and the minimap (a box plume draws) laid over the text's right edge, left of the scroll bar. The scroll box gives the wheel, the glide of the settings, the bar and
its autohide. The margin and the minimap read the scroll box's offset when they draw.

The document area clips the dock to its current bounds. The dock uses the previous layout to place its panels.
If the area shrinks, this clip keeps the editor and its scroll bars out of the status bar during that frame.

## Rows

- A row is a line, or a part of one when lines wrap. Each block of the text keeps, in the view's cache, its lines' rows
  counted (`Block_Info.rows`). A block not counted counts one row per line until it comes into view; the blocks in view
  (and `COUNT_AHEAD_LINES` after) are counted in the frame, a few KB each. The prefix (rows before each block) is made
  again only when the version or a count changed: a pass over the blocks, not the lines.
- The prefix belongs to a version, not to a build. Each read of it (`urow_of_line`, `line_of_urow`) first makes it
  again when the document's revision moved since: the margin and the text draw after the build, and an edit or a reload
  in the build gives the document a version the build did not count (plume 0.4.1 crashed there, the margin reading past
  the old prefix). Refused: clamping the block index, which hides the mismatch and draws rows of the old version.
- A fold hides the lines after its line, by their indentation (`text.fold_end`, bounded by `SCAN_LINES`). The rows it hides
  are subtracted from the rows shown; an edit above it moves it, an edit inside it opens it.
- Files past `WRAP_MAX_BYTES` do not wrap.

## The caret's motion

- A single caret glides to its new place with the toolkit's `ui.caret_glide`, in the motion and the time of
  Appearance › Caret (trame `src/md/features/caret-motion.md`). The view keeps one `Caret_Glide`, in the
  coordinates of the text's content: a scroll does not make it glide.
- With several carets, every caret jumps. Refused: a glide per caret (state for 200 000 carets, and carets that leave
  in step and arrive apart), and a glide of the primary caret alone (one caret moves, the others jump).
- A draw cannot ask for frames. The build asks for one when the primary caret's place changed or the caret still moved
  at the last draw (`gliding`). A caret on its way is drawn in the off half of its blink.

## Cells

The editor and Markdown preview share one zoom. Save it separately from the base font size so Ctrl+0 always
returns to the configured size. Use Trame's zoom memory so closing immediately after a wheel step flushes it.
Use the same 25–3200% range when loading and changing zoom. The window scale has a narrower range.
At high zoom, cap the gutter and padding relative to the interface. Otherwise the line numbers can cover the text.
Keep the caret in view as the grid changes. Reduce scroll margins to the space left around one cell.
If a row exceeds the viewport height, center it vertically.

The grid is monospace: a place in a line and a point on the screen convert by counting cells (`text.cells_at`,
`col_at_cells`). A tab goes to its stop. A wide character takes two cells.
Trame's embedded Rysana Mono Variable gives every printable ASCII glyph one cell by default.
If the user selects Paper Mono, disable duospace (`ss02`) and narrow space (`ss03`) to keep the same alignment.
Draw each ASCII run of one colour at its exact logical cell x (`origin.x + pad + (cells - base) * cell`).
The shared physical subpixel grid keeps adjacent spans aligned at fractional DPI.
Draw each non-ASCII character at its own cell so its advance cannot move the grid.
Skip runs outside the view.

When the font settings change, a worker prepares the grid face and its cell advance together.
Keep the current grid until the new one arrives, so delayed measurement cannot move the caret.

## What a frame does

It reads the rows in view: their lines, their colours if the cache has them, the selections and the matches on them
(the matches by a binary search). It asks a worker for the colours of the blocks in view that have none or whose carried
colours are stale. It never goes over the text.

Measure scrolling with one wheel event per frame. The test helper for a complete wheel action also draws follow-up
frames. Timing the next frame after that action can measure an idle view. Use a fixed source file so changes to the
renderer do not change the workload.
Test binaries select software Vulkan even on machines with a GPU. The release probe uses the same scroll loop
and reports the adapter. Offscreen times exclude the compositor and display refresh.

Scrolling moves rendered text vertically. Keep only the letters of visible rows as Trame pictures.
The caret, selections, marks and guides change independently. Draw them live in their original order.
Bound storage across all documents. A slot already used in this frame cannot change until the renderer submits it.
Keep fractional transforms on the direct path so replay never changes the pixel grid.
For atlas-sized text, the first draw can use temporary outlines while a worker prepares the glyphs.
Trame marks those pictures stale on the next frame. Plume records the row again when replay reports it stale.

The gutter draws directly. A Metal frame can show the title, line numbers and caret while every cached row is absent.
Compare the cached and direct paths after an edit. Also check the Finder and installed screenshots independently.
Inside the text area, count separate bands of glyph strokes. The two Finder lines and the longer launch document
must both be visible. A highlight or a caret alone has too few horizontal edges.

- An edit creates new blocks for the lines it touches. Before the old version is released, `view_carry_spans` copies
  the previous version's cached spans onto the new blocks (exact matches for untouched and swapped lines, clamped spans
  for modified lines) and marks them `spans_stale`. The editor draws with carried colours immediately and the worker
  replaces them with fresh spans when ready, so line moves and typing never flash uncoloured text.

- A row is read as far as the view's right edge (`visible_end`): a line of 30 MB costs the bytes in view, not its
  length. The content's width without wrap is the widest line of the blocks seen, each block measured once
  (`view_measure_blocks`), not the rows drawn. The minimap reads a line as far as its width. What is left: a view
  scrolled to the far right of a line of megabytes counts its cells from the line's start.
- The caret's bracket and its pair are found when the text, the caret or the colours change (`doc_bracket`), within
  `text.SCAN_LINES` and `text.SCAN_BYTES`. Brackets in strings and comments are left out, by the colours of the lines
  that have them; a line not coloured yet counts all of its brackets.

## Selections and carets

Navigation history belongs to the window, not to the undo stack. Keep the primary selection on both sides of
a jump. Repeated arrow keys form one move. Typing, scrolling and live previews do not create destinations.
Going back saves the current location for forward travel. A new jump replaces that forward branch.
Use document IDs for live tabs and owned paths for closed files. Restore through the normal asynchronous opener.
Clamp the saved positions to the current text. Keep no text versions alive for navigation.

Several selections, each an anchor and a head. Typing, deleting and every command act on each one and are one undo step.
Alt+click adds a caret; Ctrl+D the next same text; Ctrl+Alt+Up/Down a caret above or below; Alt+Shift+drag a column;
Escape keeps the primary. Up and Down keep the column in cells. The caret is a line, a block or an underline, blinking
while the window has the keyboard (the window wakes at each change of it, and only then).

## Auto-indentation and closing brackets

- Pressing Enter keeps the line's indentation and adds one indentation unit after an opening bracket (`{`, `(`, `[`) or
  colon (`:`), ignoring trailing whitespace and comments. Lines inside comments do not add indentation.
- Pressing Enter between a matching bracket pair on the same line (`{}`, `()`, `[]`) splits the closing bracket onto its
  own line at the opening line's indentation and places the caret on the indented line between them.
- Typing a closing bracket (`}`, `]`, `)`) as the first non-whitespace character on a line dedents that line to the exact
  leading indentation of its matching opening bracket (found by scanning backwards within `text.SCAN_LINES` and
  `text.SCAN_BYTES`, skipping strings and comments). Because it copies the matching line's indentation slice directly, it
  preserves tabs, spaces, K&R style, Allman style, nested blocks, and `switch` blocks without relying on tab-width math.
- Typing `:` to finish a `case` or `default` label inside a `{ ... }` block dedents the label to match the previous
  `case`/`default` label in the same block when indented deeper than it.

## The margin

Left to right: a little room, the line numbers right-aligned (0.9 of the text's size; the caret's line in the text's
colour, the others weak), the changes since the last commit in their own thin column (features/git-gutter.md), the fold
chevrons. Each part takes room only when its setting shows it. The positions are made once per build
(`Gutter_Layout`) and shared by the draw and the presses.

- The open folds' chevrons show while the pointer is on the margin; a folded line's chevron always shows. Every
  foldable line marked at rest is noise next to the numbers.
- The find bar starts at the text's column: `view.gutter_w` is the margin's width as last built.

## The scroll bar's ticks

The find's matches and the git changes are ticks over the text's scroll bar, at their share of the rows: changes at the
bar's left in their colours, matches at its right, the current match brighter. A box over the track draws them; it
takes no press, so the bar keeps its own. The ticks are made again only when the rows, the matches or the changes move
(`ticks_for`), and a find of thousands of matches ticks a sample of `TICKS_MAX`.

- Refused: the toolkit's `scroll_marks`. It brings a find of its own, and plume's find has its own bar.

## The minimap

Inside the editor, as in VS Code: over the text's right edge, on the text's ground, left of the scroll bar. The text
keeps clear of it (the wrap, the follow of the caret and the content's width count its width). Refused: a lane of its
own beside the scroll bar, which read as a panel apart from the editor. The view's place shows on it only while the
pointer is on it.

Each row two pixels high, each word a bar of its class's colour. It follows the view by the share scrolled; a press or a
drag moves the view.

## Rulers

The saved string is authoritative. Each positive integer has one ruler, in file order, including duplicates.
Keep the original spelling and any ignored parts when editing another column. A removal identifies one occurrence.
Only the settings page uses the token field. Keep the palette's text editor: its Escape can undo only its own writes.
An external replacement or reset invalidates the draft and the selected occurrence. A paste adds the valid columns
in one write without replacing unfinished typing. Escape discards that typing before it can close Settings.

## Colours

A scheme (src/schemes.fm) gives each class of trame:syntax its colour, and the editor's own (ground, caret, selection,
guides, matches). Each scheme has a dark and a light version; the theme's light or dark chooses. "Theme" takes the
window's theme's colours of code. The matches are a light tint and an edge, so the letters keep their colour on them.

The settings page shows the same short expression in every scheme, using the editor's actual palette
and font. A list of names alone cannot tell a reader how comments compare with identifiers.
The palette command keeps its searchable list. Target at least 4.5:1 for code and comments on the
normal background in each built-in scheme. Give line numbers at least 3:1 without competing with code.
