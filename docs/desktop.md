# The desktop

## Install

The stable Linux and Windows archives include the README, changelog, licences and third-party notices.
The Windows ZIP also includes `LICENSE-Agility-SDK.txt`.

- Linux: unpack the archive and run `plume --install`: the program goes in a folder of your own, its launcher in the
  applications menu with its icons, `plume` on the PATH, and Plume in the text files' "Open with". With Nix:
  `nix profile add github:sachahjkl/plume`.
- Windows: start `plume.exe`; it offers its install at its first start (also in the settings: Installation).
- **Mac (Apple Silicon, macOS 13 or later):** Download the DMG and its `.sha256` file from the [latest release](https://github.com/sachahjkl/plume/releases/latest).
  In Terminal, run `shasum -a 256` followed by the DMG path. Compare the result with the hash in the `.sha256` file.
  If the checksum matches, open the DMG and drag Plume to Applications.
  The app has an ad hoc signature. Apple has not notarized it. macOS can block the first launch.
  Use Finder's **Open With** to open documents.
  In **Settings > Updates**, check for a release and install it. Select **Restart now** when the update is ready.
  Plume restores unsaved edits if **Restore the last session** is on.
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
