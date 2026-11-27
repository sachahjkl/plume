# Changelog

All notable changes to plume are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the versions follow [semantic versioning](https://semver.org/).

## [0.2.1] - 2026-11-27 11:52

### Fixed
- **Windows: one tab per file and find in files.** A file opened by two forms of its path opens one tab, and find in files lists the folder when git gives no list.

## [0.2.0] - 2026-11-27 11:10

### Added
- **Plume, a text editor for code and prose.** A file opens with its text in the first frame, a large one shows its start while the rest is read. Tabs and panes, colour schemes dark and light, several carets and a column, find and replace with patterns and inside the selection, find in the folder's files, the folder's tree, the lines changed since the last commit with their preview, folding, wrap, minimap, rulers and guides. The session keeps the tabs and their unsaved text; a file changed on the disk is read again or you choose. Encodings and line endings are kept and switched from the status bar. plume file:12:5 opens a file at a line, in the running window, and a name with no file opens empty for the save to make it. A save never leaves a file half written, keeps its mode and its links, never writes over what another program wrote since, and never writes a character its encoding cannot hold.

[0.2.1]: https://github.com/sachahjkl/plume/releases/tag/v0.2.1
[0.2.0]: https://github.com/sachahjkl/plume/releases/tag/v0.2.0
