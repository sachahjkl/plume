# The desktop

## Install

- Linux: unpack the archive and run `plume --install`: the program goes in a folder of your own, its launcher in the
  applications menu with its icons, `plume` on the PATH, and Plume in the text files' "Open with". With Nix:
  `nix profile add github:sachahjkl/plume`.
- Windows: start `plume.exe`; it offers its install at its first start (also in the settings: Installation).
- `plume --status` says what is installed; `plume --uninstall` takes it away (your settings stay); `plume --setup` opens
  the install's dialog.
- The installed copy updates itself (the settings' Updates page); a copy from Nix is left to Nix.

## From a terminal

| Command | |
|---|---|
| `plume` | the last session: its tabs, their unsaved text |
| `plume a.txt b.md` | the files in tabs; a name with no file opens empty, and the save makes the file |
| `plume main.odin:120:5` | the file, the caret at line 120, column 5 (a terminal's link to a compiler's message) |
| `plume +120 main.odin` | the file at line 120 |
| `plume --probe-start file` | the opening's times, with no window of the system |

One Plume runs per person: a second `plume file` opens the file as a tab of the window there, at once, and gives the
prompt back.
