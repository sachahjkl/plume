# The folder's tree

The toolkit's `ui.file_tree` in a side panel (Ctrl+B): indentation guides, icons by kind, a type-ahead search, new
file and new folder, rename and delete, drag and drop to move, a folder read again when the disk changes. plume adds
git's letter at each changed file's right (M, A, U, D, R; their colours the toolkit's warn, good and bad).

- The side panel (the tree) is a toolkit view docked at the right edge of the body space (find in files is a bar at
  the bottom: src/md/features/find-in-files.md)
  (`BODY_SPACE`: between the title bar and the status bar, so both bars go across the whole window). It is not a
  document: the dock holds only documents, and a lone side view has no tab strip.
- Plume handles incoming paths across the window. Trame owns a drag that starts in Files, including a return
  to the tree. This lets a folder open under a stationary pointer without treating the move as a request to open a tab.
- A folder from the command line, an instance message or a system drop sets the root and opens Files, even if the
  folder is already selected. These requests keep the tabs as they are. In a batch, files open in order and the last
  folder sets the root. One application of the root avoids reads and watches for the intermediate folders.
- A drop copies the paths before it releases the system's data. A file worker checks them in order and follows links
  to directories. The main window receives the result even if the source window closes. Incoming batches wait for
  earlier drops so a slow lookup cannot move the root back after a newer request.
- Right, not left: the text starts at the window's left edge, where the eye starts, and opening the tree does not move
  it. Inside the body, not beside the title bar's window buttons: the title bar keeps the whole width. A panel that the
  person dragged elsewhere stays there (the views' memory).
- Each panel's top is a dense row: its title, uppercase and weak, then its acts, shown while the pointer is on the row.
  An act is an icon with a tooltip that says its words and its key.
- When the active file changes, reveal its row once. The open-file dot alone leaves the cursor on the previous file.
  Keep manual navigation independent between changes. Trame closes the filter on reveal, so preserve an active filter.
- Git's letters: a worker runs `git rev-parse --show-toplevel`, `git branch --show-current`, then
  `git status --porcelain=v1 -uall`, when the folder is set, after a save, and when the tree is read again. The letters
  are kept by path relative to the repository's top; the branch is the status bar's first item. An answer for an older
  ask (`serial`) is dropped.
- Refused: plume's own tree. Its first version had a large indent, no guides and no file acts; every program of the
  toolkit wants the same tree, so it lives there.
