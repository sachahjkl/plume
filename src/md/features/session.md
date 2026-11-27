# The session

- Kept: the folder, the dock's layout (`ui.dock_format`, documents named by their id), the shown tab, each tab's file, its
  caret and its view's offset, and the text of each tab with unsaved edits (or no file) in `session/unsaved/<id>.txt`.
- Written by a worker `SESSION_REST_MS` after a change rests, and at the end (waited for). The worker holds the versions it
  writes: no copy on the interface's thread.
- Quitting never asks while the session is on: the edits come back at the next start. With it off, Quit asks.
- Read at a start with no file, by a worker, while the window opens. Its tabs are made Lazy; the shown one is read
  first, the others after the first frame. A tab with unsaved text reads it instead of its file; its file's encoding
  and ending are taken from the file's start.
