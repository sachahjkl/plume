# The lines changed since the last commit

- A worker finds the file's repository (a `.git` in its folder or above), reads the file as the last commit has it
  (`git show HEAD:path`), once per open and after each save, and compares its lines with the version's (core:diff).
- The runs: added lines, changed lines (a deletion before an insertion at the same place), removed lines (a small wedge
  at the gap). Their marks sit in the margin's own column, between the numbers and the fold chevrons, a gap on each
  side: a mark never touches the text. An edit asks for a comparison `GIT_REST_MS` after the edits rest; one runs at a
  time.
- A press on a mark (or Ctrl+Alt+F7) opens a **peek**: rows put between the lines under the change, like a fold in
  reverse. Its first row says what the change is and holds its acts (Put it back, the previous and the next change,
  close); the next rows are the lines of the last commit, in the text's column. Nothing of the text is covered: the
  lines after the change move down.
- The peek's rows are part of the row mapping (`vrow_of_urow`, `urow_of_vrow`, `view.visible`): the caret, a press
  and the scroll stay right around it. A press on its rows goes to the line before it. An edit of the document, its tab
  closed or Escape close it. At most `PEEK_LINES` old lines are shown, then "… n".
- Refused: a popover under the change (the first version). It covered the lines after the change, the very lines one
  compares with.
- "Put it back": the commit's lines in place of the run, one undo step. Alt+F7 and Alt+Shift+F7 go from change to
  change.
- The scroll bar carries a tick per change, in its colour, at its share of the rows (with the find's matches; see
  features/editor.md).
- Files past `GIT_MAX_LINES` are not compared. A file outside a repository has no marks.
- Refused: libgit2 in the program. `git` is on every machine that has repositories, and the work is one process per
  open or save, on a worker.
