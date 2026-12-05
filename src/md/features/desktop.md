# The desktop

- The install is the toolkit's (prefs_page.Install, trame:setup): the program in a folder of its own, its launcher in the
  menu, plume on the PATH, the text files' "Open with". `plume --install`, `--uninstall`, `--status`, `--setup`.
- One plume per person: a second start hands its files to the first (path, line, column a line each) and ends.
- `plume file:12:5`, `plume file:12`, `plume +12 file`: a terminal's links and other editors' forms. A name that exists as written
  is that file ("a:1" can be a file's name).
- Writing a file never leaves it half written (`write_keeping`): a temporary file beside it, its user's alone while it
  is written, synced to the disk (a full disk fails there, the file untouched), given the file's mode and, where the
  system lets, its owner and group, then renamed over it, its folder synced. A link is written through, to the file at
  the end of its chain (a link to a link was replaced by a file). Not kept: a hard link (the name gets a file of its
  own), extended attributes and access lists (Linux); on Windows, a file takes its folder's access list.
- A name with no file opens as an empty text the save makes (`plume new.md`). A name that is no regular file (a pipe,
  a device, a folder) is never read nor written over.
