# Go to a file

Ctrl+P opens the palette on `/`: the files of the open folder, found by name as one types, and the recent files. Enter
opens the file; a file already open shows its tab.

- **The index is the toolkit's `trame:filesearch`**, through `ui.Palette_Files`: typo tolerant ("shcema" finds
  `schema.odin`), ranked by what the person opens often and lately, kept current by a watcher of the folder. Its
  frecency store is the suite's (`FromentSoftware/filesearch`): a file opened in classeur ranks higher in plume.
- **The index follows the folder.** It opens on a worker when a folder is set, never before the first frame
  ([opening.md](opening.md)): a folder restored by the session waits for the first frame. A new folder closes the old
  index on a worker. With no folder, `/` lists the recent files alone.
- **Its life is the toolkit's** (`ui.palette_files_root`): open on a chore, an answer for an older folder closed and
  never taken, close on a chore, close at the end. classeur needs the same, and had written it in its own
  `deep_find.odin`. plume calls it from `go_to_file_follow`, at each step once the first frame is drawn.
- **A test writes nothing in the person's data folder**: headless, the index has no frecency and no watcher, and it
  comes after its first scan, so that a test's first search finds the whole folder.
- **A choice records the open** (`ui.palette_files_opened`, on a chore), so the next search ranks it higher.

## Refused

- **The walk of find in files** (`git ls-files`, else a walk of the folder) **at each key.** It reads the disk for
  every letter typed, and a large folder answers late.
- **A list of paths kept by plume, filtered by the palette.** It has no typo tolerance, no frecency and no watcher: a
  file made after the list is not found.
