# Find in the folder's files

A bar above the status bar (Ctrl+Shift+F; Escape closes it) asks the question: the words, case, whole word, a pattern.
The answer is a document, not a list: the tab **Find results**, read only, filled as the worker finds, as Sublime Text
does. A bar, not a side panel: the question is one row, and the answer takes the editor's room (a panel at the side
was a narrow column for a list it no longer holds; a view at the bottom would stack with the Terminal as a tab).

```
Searching 184 files for "needle"

src/find.odin:
   40      the line before
   41:     the needle in its line
   42      the line after

src/app.odin:
  ...

3 matches in 2 files
```

## Why a document

- It is a text like any other: it scrolls, it folds by file, Ctrl+F finds in it, a selection copies. A list built of rows
  did none of it, and cut each line around its match.
- **The context** around each match (`find.context_lines`, 2 by default) says what a match is without opening its file.
  Matches closer than twice the context share their lines: no line is written twice.
- **The matches are coloured** as the find's matches in a text (the same tint and edge): their ranges are the document's
  find ranges, set as the batches come.
- **Enter, a double click or Ctrl and a click** on a line opens its file at that line: the path is the header above it
  (a line that ends with ':' at the line's start), the number is the line's start. The text is the only state: nothing
  maps rows to places beside it.
- **The places list** (F8, Shift+F8) is the last answer's: a find's matches or a recipe's errors
  (src/md/features/recipes.md). One way through both.

## The worker

A worker lists the folder's files: in a git repository, git's own list (`git ls-files -co --exclude-standard`: what
.gitignore leaves out is left out; its '/' made the system's separator); else, or when git lists nothing (a repository
above the folder that ignores it), a walk that skips hidden folders (an attribute on Windows, a leading dot everywhere)
and `node_modules`. It reads each file (not past `SEARCH_FILE_MAX`, not one that is not text), finds line by line, and
posts batches of the results' text as it goes; the interface's thread appends each batch at the document's end (one
edit, blocks shared: src/md/data/text.md). A newer find stops it and starts the document again.

## Refused

- The toolkit's `trame:filesearch` finds files by their names, not words in them.
- A list of rows, Sublime's "Find Results" being the model the person asked for: a fixed view of matches, no context,
  nothing a text gives.
- An editable results document that writes back to the files (Sublime's "replace in results"): it waits for Find in
  files that replaces (ROADMAP.md).
