# Roadmap

## Now

- **Comments and strings over several lines.** A block comment or a long string is coloured on every line it covers,
  not only the first; it needs the toolkit's lexer to carry its state from line to line.
- **Find in files that replaces.** Replace a match, or every match of the list, across the folder's files, one undo step
  per file.
- **The far end of a line of megabytes at once.** A view scrolled to the end of a minified file of 50 MB counts the
  cells from the line's start at each frame (about a second in a debug build); kept cells every few kilobytes of a long
  line make it a frame like any other (src/md/features/editor.md).
- **One tab per file, whatever its name.** A file opened by a link and by its own path, or on Windows with another case,
  is two tabs today, and two tabs of one file write over each other; a file's identity (device and inode, the volume's
  file id) makes it one.
- **Hard links, extended attributes and access lists kept.** A save writes a new file in the name's place: a hard link's
  other names keep the old text, and Linux's extended attributes and access lists go (src/md/features/desktop.md).

## Next

- **Undo changes across documents.** Preview a workspace action. Apply or undo the entire group only if every
  document still matches the preview or history entry. See [LPF actions](src/md/features/lpf-actions.md).
- **Project permissions.** Let the user authorize a verified set of executable inputs and revoke that decision.
  Keep built-in checks available without permission. See [project execution](src/md/features/lpf-actions.md).

- **Compare two files, or a file with its last commit.** The toolkit's diff view in a tab, side by side or stacked.
- **Open a large file with no wait for its line count.** Lines indexed by a worker as the file is read, the view usable
  from the first block on, for files of several gigabytes.
- **Folders in the session.** Several folders open at once, each with its tree and its own find in files.

## Later

- **The live test.** The real program (a -debug build: a release has no DevTools endpoint) in a sway nobody sees,
  driven over the DevTools protocol: open, type, save, quit and start again with the session.
- **Snippets and abbreviations.** A word typed and Tab gives its text, per language.
- **Sticky scroll.** The lines of the blocks the view is in, kept at its top.
- **Print and export.** The text as a PDF, in its colours.

## Maybe

- **A vim mode.** The keys of vim in the editor. Open: the toolkit's keymap with modes, or a layer of plume's own; it
  waits for people who ask for it.
- **Plugins.** The toolkit's plugin host gives scripts the editor's commands. It waits for a use that a setting or a
  command cannot give.
