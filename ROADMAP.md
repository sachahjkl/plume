# Roadmap

## Now

- **Comments and strings over several lines.** A block comment or a long string is coloured on every line it covers,
  not only the first; it needs the toolkit's lexer to carry its state from line to line.
- **Find in files that replaces.** Replace a match, or every match of the list, across the folder's files, one undo step
  per file.

## Next

- **A language server.** Errors and warnings under the words, the definition a key away, completion as one types;
  started on demand per language, never before the first frame.
- **Markdown beside its text.** The rendered page in a pane next to the file, scrolled with it.
- **Compare two files, or a file with its last commit.** The toolkit's diff view in a tab, side by side or stacked.
- **Open a large file with no wait for its line count.** Lines indexed by a worker as the file is read, the view usable
  from the first block on, for files of several gigabytes.
- **Folders in the session.** Several folders open at once, each with its tree and its own find in files.

## Later

- **The live test.** The real program in a sway nobody sees, driven over the DevTools protocol: open, type, save, quit
  and start again with the session.
- **Snippets and abbreviations.** A word typed and Tab gives its text, per language.
- **Sticky scroll.** The lines of the blocks the view is in, kept at its top.
- **Print and export.** The text as a PDF, in its colours.

## Maybe

- **A vim mode.** The keys of vim in the editor. Open: the toolkit's keymap with modes, or a layer of plume's own; it
  waits for people who ask for it.
- **Plugins.** The toolkit's plugin host gives scripts the editor's commands. It waits for a use that a setting or a
  command cannot give.
