# The desktop

- The install is the toolkit's (prefs_page.Install, trame:setup): the program in a folder of its own, its launcher in the
  menu, plume on the PATH, the text files' "Open with". `plume --install`, `--uninstall`, `--status`, `--setup`.
  This applies to Windows and Linux. On macOS, the DMG supplies the app bundle and Finder reads its text associations.
  Plume sends update requests to the release page so the user can replace the bundle from a new DMG.
- The project tool uses the same Trame build and test commands on Apple Silicon as on Linux and Windows.
  Keep the same feature set: Trame builds the Darwin native archives separately. A terminal session still needs
  Trame's pseudo-terminal support, which is unavailable on macOS.
- The shared CI actions read the bundle version from `plume --version` without starting the interface.
  The disk image carries the Finder document types. Its ad hoc signature is for testing.
  See the [development guide](../../../docs/development.md#apple-silicon) for the local build and package commands.
- On Windows and Linux, a second start hands its paths to the first and ends. It sends absolute paths, their caret
  positions and which paths are folders. The receiving window does not need to look up their types again.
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
  Finder paths are literal and borrowed. Copy them into the editor's open queue before returning to the host.
  A worker classifies paths for both Finder and drops. On macOS, document windows only accept
  the copy effect: Plume opens the paths and leaves the source files in place.
  The queue waits for session restore and handles batches in the order the hosts deliver them.
  If the I/O queue is full, keep the first batch and retry before submitting a later one.
  Apply classified batches between frames. Each batch opens files in order and uses the last folder for Files.
  A path that already has a tab activates it and keeps its unsaved text.
- The native Finder test opens one UTF-8 document to start Plume and another in the same instance.
  Accents and spaces exercise path delivery. Different byte and line counts distinguish the two loaded texts.
  In each phase, one debug snapshot must show the expected active path, a ready text and no unsaved changes.
  Watching the active document proves that Plume selected it; watching the open queue only proves delivery.
  Trame owns the runner guard, the application and the temporary files.
