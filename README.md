<p align="center"><img src="assets/logo_128.png" width="96" alt="plume logo"></p>

<h1 align="center">plume</h1>

<p align="center"><b>Write code and prose in a window that never waits.</b></p>

<p align="center">
<a href="https://github.com/sachahjkl/plume/actions/workflows/ci.yml"><img src="https://github.com/sachahjkl/plume/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
<a href="https://plume.froment.software/"><img src="https://img.shields.io/badge/site-plume.froment.software-6fa8f5" alt="site"></a>
<a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-555" alt="MIT"></a>
</p>

plume opens a file with its text in the first frame, whatever its size, and keeps the window responsive while it reads,
colours, finds and saves. Tabs and panes, several carets, find and replace with patterns, find in a folder's files, the
lines changed since the last commit, and a session that keeps your unsaved text from one start to the next.

<p align="center"><img src="docs/screenshots/main.png" alt="A folder's files at the left, a source file in its colours, its changes since the last commit in the margin"></p>

| Several carets (Ctrl+D) | Find with a pattern (Ctrl+F) |
|---|---|
| ![The same word selected twice](docs/screenshots/carets.png) | ![The find bar, its matches outlined](docs/screenshots/find.png) |
| **What changed since the commit, and what was there** | **Side by side, with the minimap** |
| ![A change's preview and its Put it back button](docs/screenshots/change.png) | ![Two files side by side, every space shown](docs/screenshots/split.png) |
| **Every command at Ctrl+K** | **Light** |
| ![The command palette](docs/screenshots/palette.png) | ![Plume light, in the Harbour scheme](docs/screenshots/light.png) |

One small native program, written in [Formula](https://github.com/sachahjkl/formula) on
[Trame](https://github.com/sachahjkl/trame). Windows, Linux and Apple Silicon Macs on macOS 13 or later. Its site:
[plume.froment.software](https://plume.froment.software/).

## Features

- **Opens at once**: the text shows before anything optional (colours, changes, the tree); a large file shows its start
  while the rest is read.
- **Several carets**: the next same word (Ctrl+D), every one (Ctrl+Shift+L), Alt+click, a column (Alt+Shift+drag).
- **Find and replace**: patterns and their groups, the case, whole words, inside the selection; find in the folder's
  files (Ctrl+Shift+F).
- **Changes since the last commit** in the margin; a click shows what was there and puts it back.
- **Tabs and panes**: drag a tab to split a pane or outside the window to edit separately.
  Drag the tab back between tabs, or close its window to return it. Ctrl+B opens the folder tree.
- **Terminal tabs**: use Ctrl+ù or Ctrl+&#96; to show or hide the panel. Select **+** to start another shell.
  Commands keep running while the panel is hidden.
- **Nothing lost**: the session keeps the tabs, the carets and the unsaved text; a file changed on the disk is read
  again, or you choose, and a save never writes over it unasked; a save is whole or not at all.
- **Files as they are**: UTF-8 with or without its mark, UTF-16, Latin-1; LF or CRLF; kept byte for byte, and switched
  from the status bar. A file you cannot write opens read-only.
- **Your way**: colour schemes dark and light, wrap, rulers, guides, spaces shown, relative numbers, folding, minimap,
  the caret's shape, autosave, trim on save: in the settings (Ctrl+,), every key in the palette (Ctrl+K).
- **Open a folder**: run `plume .` or drop a folder on the window to show its files in the sidebar.
- **Open at a line**: run `plume file:120:5` to open a file at line 120, column 5.
- No account, no tips, no telemetry.

What comes next is in [ROADMAP.md](ROADMAP.md).

## Install

- Windows 10 and 11, Linux: download a [stable release](https://github.com/sachahjkl/plume/releases/latest).
  The archive contains the program, README, changelog, licences and third-party notices.
  Unpack it and start Plume, or run `plume --install` to install it.
- **Mac (Apple Silicon, macOS 13 or later):** Download the DMG and its `.sha256` file from the [latest release](https://github.com/sachahjkl/plume/releases/latest).
  In Terminal, run `shasum -a 256` followed by the DMG path. Compare the result with the hash in the `.sha256` file.
  If the checksum matches, open the DMG and drag Plume to Applications. Use **Settings > Updates** for later releases.
  The app has an ad hoc signature. Apple has not notarized it. macOS can block the first launch.
  See [desktop installation](docs/desktop.md#install).
- Nix: `nix run github:sachahjkl/plume -- file.txt`, or `nix profile add github:sachahjkl/plume`.

## Documentation

- [Usage](docs/usage.md): the keys and the gestures.
- [Configuration](docs/configuration.md): every preference.
- [The desktop](docs/desktop.md): the install, the terminal, one window.
- [Architecture](docs/architecture.md): the files, the threads and the tests.
- [Intent](src/md/README.md): why the code has its shape.
- [Development](docs/development.md): building, testing, `plumetool`.

## Build

```sh
git clone --recurse-submodules https://github.com/sachahjkl/plume && cd plume
nix develop
./build.sh release      # build/plume
```

## Licence

MIT, see [LICENSE](LICENSE). The Lucide icons are under the ISC licence. THIRD-PARTY-NOTICES lists every work the program
holds.
