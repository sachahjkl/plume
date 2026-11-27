# A document

`Doc` (src/doc.odin) is a file as plume edits it: its path, its version (held), the version its file holds (`saved`,
held), its encoding and ending, its selections, its undo and redo steps, its view's caches, its folds, its margin's
changes and its find's matches. It is the interface's thread's alone.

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
- **Untitled** documents have no path; their text lives in the session until they are saved.
