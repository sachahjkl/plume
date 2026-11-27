# Find in the folder's files

A panel of the dock (Ctrl+Shift+F). A worker lists the folder's files: in a git repository, git's own list (`git ls-files
-co --exclude-standard`: what .gitignore leaves out is left out; its '/' made the system's separator); else, or when
git lists nothing (a repository above the folder that ignores it), a walk that skips hidden folders (an attribute on
Windows, a leading dot everywhere) and `node_modules`. It reads each file (not past `SEARCH_FILE_MAX`, not one that is not text), finds line by line, and posts
batches as it goes; a newer find stops it. The list (a `ui.vlist`: only the rows in view are built) has a row per file and
a row per match, the line cut around the match. A click opens the file at the match.

Refused: the toolkit's `gt:filesearch` finds files by their names, not words in them.
