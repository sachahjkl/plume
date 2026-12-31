# The desktop

## Install

The stable Linux and Windows archives include the README, changelog, licences and third-party notices.
The Windows ZIP also includes `LICENSE-Agility-SDK.txt`.

- Linux: unpack the archive and run `plume --install`: the program goes in a folder of your own, its launcher in the
  applications menu with its icons, `plume` on the PATH, and Plume in the text files' "Open with". With Nix:
  `nix profile add github:sachahjkl/plume`.
- Windows: start `plume.exe`; it offers its install at its first start (also in the settings: Installation).
- macOS on Apple Silicon (macOS 13 or later): get the DMG from an
  [Apple Silicon development build](https://github.com/sachahjkl/plume/actions/workflows/darwin.yml).
  Open the DMG and drag `Plume.app` to Applications. Use Finder's **Open With** to open documents.
  To update Plume, replace the app with a newer development build. **View latest release** opens the stable release page,
  which has no Mac download.
- On Linux and Windows, `plume --status` shows installation status, `plume --uninstall` removes the app and
  keeps your settings, and `plume --setup` opens the installation dialog.
- On Linux and Windows, the installed copy updates from the Updates page. Nix manages its own copy.

## From a terminal

On macOS, use `/Applications/Plume.app/Contents/MacOS/plume` in place of `plume` if you installed it in Applications.

| Command | |
|---|---|
| `plume` | the last session: its tabs, their unsaved text |
| `plume .` | Show the current folder in the sidebar. |
| `plume "my project"` | Open a folder whose name contains a space. |
| `plume . src/main.fm:12` | Show the current folder and open the file at line 12. |
| `plume a.txt b.md` | the files in tabs; a name with no file opens empty, and the save makes the file |
| `plume main.odin:120:5` | the file, the caret at line 120, column 5 (a terminal's link to a compiler's message) |
| `plume +120 main.odin` | the file at line 120 |
| `plume --probe-start file` | the opening's times, with no window of the system |

If Plume is running, these commands use its window and keep the open tabs.
Relative paths start in the folder where you run the command.
If you specify several folders, the sidebar shows the last one.
