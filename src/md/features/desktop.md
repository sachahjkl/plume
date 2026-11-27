# The desktop

- The install is the toolkit's (prefs_page.Install, gt:setup): the program in a folder of its own, its launcher in the
  menu, plume on the PATH, the text files' "Open with". `plume --install`, `--uninstall`, `--status`, `--setup`.
- One plume per person: a second start hands its files to the first (path, line, column a line each) and ends.
- `plume file:12:5`, `plume file:12`, `plume +12 file`: a terminal's links and other editors' forms. A name that exists as written
  is that file ("a:1" can be a file's name).
- Writing a file keeps its permissions and writes through a link to the file it names (fsx.write_atomic writes a new
  file in its place: a script would lose its execute bit).
