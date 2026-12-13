# A document

`Doc` (src/doc.fm) is a file as plume edits it: its path, its version (held), the version its file holds (`saved`,
held), its encoding and ending, its selections, its undo and redo steps, its view's caches, its folds, its margin's
changes and its find's matches. It is the interface's thread's alone.

The application owns each document until the tab closes. A native window borrows it. Reopening its path would lose
unsaved text, history and the link to work in flight. The dock keeps the tab until Trame creates the window.
Inside the main window the dock handles splits and reordering. Outside it, Tab_Out carries only the document id.
On return the destination is a stack and a gap. Closing the window restores the original gap if its stack still exists.
Each window has its own input and scroll boxes. Seed the new box from the document, even when an old box still exists.
Retire a window between frames so its last build can finish before Trame frees its state.

- **Edited** is `version != saved` (a pointer compare) or a format switched (`format_changed`). An undo back to the
  saved version is not edited: the pointer is the same.
- **Selections**: an anchor and a head each, the primary the one the view follows. After each change they are sorted and
  those that meet are made one (`sels_normalize`). `cells` keeps the column Up and Down aim for.
- **Undo steps**: consecutive edits of one kind (typing, deleting) within a second are one step. A step is a version and
  its selections; `UNDO_KEPT` are kept.
- **doc_apply** takes edits on the version's places and puts a caret after each text put in. Every command of the editor
  builds its edits and calls it: one undo step per command.
- **A version made elsewhere** (a replace of every match, a save that trimmed) is taken with `doc_take_version` or, for a
  save, only when nothing was typed since it was asked.
- **A removed document lives to the end of its frame.** `doc_remove` takes it out of `App.docs` and the dock at once, and
  puts it in `App.docs_gone`. The next `app_step` frees it, before it builds. Why: a tab's close (its cross, a middle
  click, the stack's menu) comes from `dock_end`, after the panels of that frame are built, and the frame's draw reads
  their documents. plume 0.4.2 freed the document there and crashed in the draw. In the tests, `doc_destroy` fills the
  freed `Doc` with a poison pattern, so that a read after the free crashes at once. Refused: a close only at the next frame (the
  tab stays a frame after its cross), and an editor's draw that looks its document up by id (each draw pays for a rare
  case).
- **Untitled** documents have no path; their text lives in the session until they are saved.
