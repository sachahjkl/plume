# The desktop

- The install is the toolkit's (prefs_page.Install, trame:setup): the program in a folder of its own, its launcher in the
  menu, plume on the PATH, the text files' "Open with". `plume --install`, `--uninstall`, `--status`, `--setup`.
  This applies to Windows and Linux. On macOS, Finder reads the app bundle's text associations.
  The stable disk image provides the first install for Apple Silicon on macOS 13 or later.
- On macOS, the standard updater verifies the signed release manifest and installs the whole bundle on its worker.
  The update badge and settings use the same restart request as the menu, so the session rules apply to edited tabs.
  The restart opens the replacement bundle through Trame after the final session write and instance release.
  Verify the Trame pin with its signed-DMG fixture, then restart an installed Plume with an unsaved tab on Apple Silicon.
  The cross-build checks the Darwin installer and bundle launcher symbols; it cannot exercise LaunchServices.
- The Windows ZIP includes the Agility SDK licence as a separate file because the notices require it.
  Trame validates the staged SDK and checks the contents of the archive.
- The project tool uses the same Trame build and test commands on Apple Silicon as on Linux and Windows.
  Trame builds the Darwin native archives separately. The [terminal and recipes](recipes.md) use Trame's local
  pseudo-terminal on macOS 13 or later.
- The shared CI actions read the bundle version from `plume --version` without starting the interface.
  The development disk image carries the Finder document types. Its ad hoc signature is for testing.
  See the [development guide](../../../docs/development.md#apple-silicon) for the local build and package commands.
- Trame removes one leading LaunchServices process serial number before Plume reads any options on macOS.
  After `--`, Plume reads literal paths without interpreting flags or caret positions.
- A second command-line start hands its paths to the first on Windows, Linux and macOS.
  It sends absolute paths, their caret positions and which paths are folders. It fails if the running app refuses delivery.
- `plume file:12:5`, `plume file:12`, `plume +12 file`: a terminal's links and other editors' forms. A name that exists as written
  keeps its full name ("a:1" can be a file's name). The same lookup classifies an existing path before the window opens.
- Writing a file never leaves it half written (`write_keeping`): a temporary file beside it, its user's alone while it
  is written, synced to the disk (a full disk fails there, the file untouched), given the file's mode and, where the
  system lets, its owner and group, then renamed over it, its folder synced. A link is written through, to the file at
  the end of its chain (a link to a link was replaced by a file). Not kept: a hard link (the name gets a file of its
  own), extended attributes and access lists (Linux); on Windows, a file takes its folder's access list.
- A name with no file opens as an empty text the save makes (`plume new.md`). A pipe or device is never read or written
  over. A folder opens the Files view.
- Finder gives the host a batch after polling events, including when a document starts Plume.
  The editor takes ownership without copying the paths. Finder paths are literal. A worker classifies them in their original spelling.
  The queue waits for session restore and preserves delivery order across Finder, drops and instance requests.
  If the I/O queue is full, keep the first batch and retry before submitting a later one.
  Apply only a fixed number of open requests between frames. Each batch opens files in order and applies only its last folder.
  A path that already has a tab activates it and keeps its unsaved text.
  A Finder request can raise a minimized main window. Queued work belongs to the editor even when the source window closes.
  At shutdown, cancel classification and join the I/O workers before releasing the queue.
- Enable file drops on the main window and detached document windows, including offscreen windows.
  On macOS, native file drops only accept the copy effect, so Plume leaves the source files in place.
  Use the offer from each drag event. A drop or leave can share a poll with the next enter.
  Take ownership of the completed offer so its paths survive the next poll and the worker can classify them.
  Release only the named offer so the next drag can still use its own data. Ignore events that do not name an offer.
  Check for files during hover without reading or scanning paths.
- The native Finder test opens one UTF-8 document to start Plume and another in the same instance.
  Accents and spaces exercise path delivery. Different byte and line counts distinguish the two loaded texts.
  In each phase, one debug snapshot must show the expected active path, a ready text and no unsaved changes.
  Watching the active document proves that Plume selected it; watching the open queue only proves delivery.
  Trame owns the runner guard, the application and the temporary files.
- The installed release starts with a temporary copy of the package test document. Use several lines across the editor
  because Trame samples the visible window on a fixed grid. A short document can leave too few samples even when the frame matches.
- Clear readiness at the start of each main-window build. Report readiness from the editor draw only when the original
  command-line document is selected, fully loaded and visible. A restored tab or an earlier frame cannot qualify.
  Require the WindowServer match, normal quit and a zero exit status.
  Metal draws the editor text directly. Inspect the glyph strokes in both captures because a blank editor can still show its frame.
  Keep the Finder capture separate: it belongs to the debug bundle and proves warm document delivery.
