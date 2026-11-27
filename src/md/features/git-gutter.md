# The lines changed since the last commit

- A worker finds the file's repository (a `.git` in its folder or above), reads the file as the last commit has it
  (`git show HEAD:path`), once per open and after each save, and compares its lines with the version's (core:diff).
- The runs: added lines, changed lines (a deletion before an insertion at the same place), removed lines (a tick above
  the line after them). An edit asks for a comparison `GIT_REST_MS` after the edits rest; one runs at a time.
- A press on a mark (or Ctrl+Alt+F7) shows what was there and offers "Put it back": the commit's lines in place of the
  run, one undo step. Alt+F7 and Alt+Shift+F7 go from change to change.
- Files past `GIT_MAX_LINES` are not compared. A file outside a repository has no marks.
- Refused: libgit2 in the program. `git` is on every machine that has repositories, and the work is one process per
  open or save, on a worker.
