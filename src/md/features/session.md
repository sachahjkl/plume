# The session

- Kept: the folder, the dock's layout (`ui.dock_format`, documents named by their id), the shown tab, each tab's file, its
  caret and its view's offset, and the text of each tab with unsaved edits (or no file) in `session/unsaved/`.
- An unsaved text is the model's lines joined by `'\n'`, byte for byte: never decoded again. The list keeps its
  encoding, its ending and the file's time when the edits were made. Decoding it again lost text: a NUL in it made it "not
  text" and an empty tab, and the file's start guessed the encoding (a UTF-8 file cut inside a character at 16 KB
  became Latin-1, and its next save wrote every character past ASCII wrong).
- Its name is this run's mark and the tab's id (`<run>-<id>.txt`): the ids start again at each run, and a tab of an
  earlier run not read yet keeps its own file, so no two tabs ever share one.
- Written by a worker `SESSION_REST_MS` after a change rests, and at the end (waited for): the texts first, each on the
  disk (synced) before the list names it, then the list, then the texts no tab names any more, once the list that no
  longer names them is on the disk. A text that did not change since it was written is not written again.
  If a write is still unacknowledged at shutdown, write every captured unsaved version after the I/O pool joins.
  An earlier write can replace the same file even when undo has returned the tab to its last acknowledged version.
  A write that fails is said once, and tried again at the next change.
- The worker holds the versions it writes: no copy on the interface's thread.
- Quitting never asks while the session is on: the edits come back at the next start. With it off, Quit asks.
- Read at a start with no file, by a worker, while the window opens. Read the current tab first.
  The [opening picture](opening.md) releases the other tabs. Check one tab per turn, in saved order.
  An explicit open takes priority. Closing a tab preserves the order of the remaining tabs.
  A tab with unsaved text reads it instead of its file. If the file changed on disk, the bar asks before overwriting it
  (features/file-watch.md).
- A folder-only launch still restores the tabs. The explicit folder takes precedence over the saved folder.
  Instance messages and drops wait for an in-progress restore so they open alongside the restored tabs.
