# The session

- Kept: the folder, the dock's layout (`ui.dock_format`, documents named by their id), the shown tab, each tab's file, its
  caret and its view's offset, and the text of each tab with unsaved edits (or no file) in `session/unsaved/`.
- An unsaved text is the model's lines joined by `'\n'`, byte for byte: never decoded again. The list keeps its
  encoding, its ending and the file's time when the edits were made. Decoding it again lost text: a NUL in it made it "not
  text" and an empty tab, and the file's start guessed the encoding (a UTF-8 file cut inside a character at 16 KB
  became Latin-1, and its next save wrote every character past ASCII wrong).
- A new draft gets a free name in `unsaved/`. Keep the old file until the new index refers to the new draft.
  Tabs from an older index receive new IDs when they join the current tabs. Keep their draft names until they need a write.
- Written by a worker `SESSION_REST_MS` after a change rests, and at the end (waited for): the texts first, each on the
  disk (synced) before the list names it, then the list, then the texts no tab names any more, once the list that no
  longer names them is on the disk. Only remove drafts that the previous index named. An automatic write skips unchanged drafts.
  At shutdown, write every captured unsaved version after the I/O pool joins. An earlier write can replace the same file
  after an undo. A previously acknowledged version also does not prove that the draft still exists on disk.
  If a draft is missing or a row cannot be saved, publish the valid rows and retain usable drafts from the previous index.
  Do not remove any drafts after an incomplete save. Report failure and suppress restart even if other rows reached disk.
  Keep the version 2 header and fields. For a path with a tab or line break, leave the legacy path empty and append
  its Base64 value. Older releases can still open that row's draft as an untitled tab.
  A write that fails is said once, and tried again at the next change.
- The worker holds the versions it writes: no copy on the interface's thread.
- Quitting never asks while the session is on: the edits come back at the next start. With it off, Quit asks.
- Read at a start with no file, by a worker, while the window opens. Read the current tab first.
  If the restore arrives after new tabs open, add old tabs to the current dock one at a time. Leave the current
  tab, dock layout and text in place. If shutdown wins, read the outstanding rows on the worker and merge them with
  the final capture before replacing the index.
  The [opening picture](opening.md) releases the other tabs. Check one tab per turn, in saved order.
  An explicit open takes priority. Closing a tab preserves the order of the remaining tabs.
  A tab with unsaved text reads it instead of its file. If the file changed on disk, the bar asks before overwriting it
  (features/file-watch.md).
- A folder-only launch still restores the tabs. The explicit folder takes precedence over the saved folder.
  Instance messages and drops wait for an in-progress restore so they open alongside the restored tabs.
