# Find and replace in a document

The toolkit's find (`ui.find_bar`) finds text in a view's rows: no pattern, no replace, no "inside the selection". plume's
bar is its own, over the current document.

- The needle, then four switches inside its field: match case (Alt+C), whole words (Alt+W), a pattern (Alt+R), inside the
  selection (Alt+L: the selections when it is turned on are where it looks). The replacement's row opens with Ctrl+H.
- The field starts at the text's column (the margin's width less the replace chevron): what is found reads under what is
  typed. Every button has a tooltip with its words and its key. The count is in the text's colour ("3 of 17"); "No
  results" is a warning, a bad pattern an error.
- A worker finds every match on the version shown (`Find_Job`); a newer find stops the one under way (an atomic flag).
  The count says "3 of 17"; F3 and Shift+F3, Enter and Shift+Enter step; the current match is selected and brought to the
  view's middle.
- Replace: the current match, by its text (a pattern's `$0`..`$9` are its groups, the pattern run again on the match's
  line). Replace all: a worker makes the new version from the version shown; it is taken as one undo step only if the
  text did not change meanwhile. Both act only on matches of the version shown (`Find_Result.revision`): after an edit
    the matches are places of the text before it until the new find answers, and a replace then hit other text.
- A match spans one line (text.md).
