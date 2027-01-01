# plume: intent

plume is one editor for code and prose: it opens a file at once, whatever its size, edits it with several carets, finds
and replaces with patterns, finds in a folder's files, shows what changed since the last commit, and keeps the unsaved
text of every tab from one start to the next. This folder follows <https://srcmd.org>: it records why the code has its
shape. The plan is [ROADMAP.md](../../ROADMAP.md); the developer's how-to is [docs/development.md](../../docs/development.md).

## Overview

- Formula on Trame (collection `trame`), for Windows, Linux and Apple Silicon Macs on macOS 13 or later.
  Release jobs use Trame's setup actions with Plume's lock file. Plume can require a newer LPF codec
  than Trame. Packaging must use the same compiler and library as the development shell.
- The text is a **version**: lines in blocks of about 16 KB that never change once made (`src/text`). An edit makes a new
  version that shares every block it did not touch. So:
  - a worker reads a version (a save, a find, the session's copy, git's comparison) while the person types the next one,
    with no lock and no copy;
  - an undo step is a version kept: undo is a swap of two pointers, whatever the edit;
  - the editor's caches (rows, colours) are kept per block, and a block that did not change keeps them.
- The interface's thread owns the documents and builds the window each frame; it reads only the rows in view. Every
  read of the disk, every colour, every find, every call to git runs on a worker of `trame:tasks`; the answers come back
  with `ui.post` and find their document by its id.
- The editor is plume's own: the toolkit's `text_edit` lays out the whole text at each frame (features/editor.md).
  The editor sits in a scroll box of the toolkit (its wheel, its glide, its bar) around one box drawn by plume.
- The tabs and the panes are the toolkit's dock: a document is a panel; a drag splits, joins and floats them. The side
  panel (the tree) occupies the whole right edge. The terminal sits below the documents. Find
  in files is a bar above the status bar, its answer a document.
  An insertion preview uses the same opaque face as the selected tab. Only the source fades.
  A translucent preview exposes the add button behind the icon. A second accent stripe suggests a different state.
- The window's frame: a title bar with the menus (File … Help, each command with its words and its key), the file's name
  and folder centred on the window, the window's buttons; a dense status bar whose every item is a button that runs its
  command (branch, place, indentation, encoding, ending, language).

## State machines

- A document: Lazy (a tab of the session, not read) → Loading → Partial (a large file's start shown, the rest read; no
  edit) → Ready, or → Failed (unreadable, not text, UTF-16 that would not come back the same, not a regular file). A
  name with no file is Ready at once: an empty text the save makes. Ready → Loading again when the file is read again (a
  change on the disk, Reload). Its edits: saved (version == saved) or edited; an encoding or a line ending switched is an
  edit until the next save.
- A change on the disk: Ready and not edited → read again; edited → the bar asks (read it again, or keep the edits and
  write over it at the next save).
- A save: asked → written by a worker (trimmed, ended with a line break when the settings say so) → the document goes on
  from the version written when nothing was typed meanwhile.
- The find: closed → open (the needle, four switches) → a find under way (a worker; a newer one stops it) → matches,
  one current. Replace all: a worker makes the new version; it is taken only if the text did not change meanwhile.
- The margin's changes: untracked, or the commit's text read once per open and after each save; a comparison a moment
  after the edits rest; one at a time, one more when the text changed during it.
- The session: dirty → written after SESSION_REST_MS by a worker → clean; written at the end, waited for. Read at a start
  with no file, while the window opens; the shown tab is read first, the others after the first frame.
- A second command-line start hands its files to the first (`trame:instance`) and ends after acknowledgment.
  The first reads files on workers while the window opens. On macOS, Finder also routes paths through the app bundle.
- The pointer in the text: none → text (a press), word (a double press), line (a triple press or the margin), column
  (Alt+Shift) → none at the release.

## Subtleties

The Licence page shows the seven-day trial. Expiry leaves saving, closing and cancelling a close unchanged.
Tests, screenshots and temporary profiles keep the licence in memory so they cannot start the installed copy's trial.

- Plume owns the build outputs. Trame can be a read-only Nix store path because the build writes to Plume's
  `build/`. The compiler, the startup sample and the Lucide licence must use the same Trame source.
  A GitHub source archive has no submodule, so the Nix package passes its pinned input as `TRAME`.
- A version's lines are cut at `'\n'`; the file's own ending (LF or CRLF) and encoding are the document's, put back when
  it is written. A file of mixed endings is written with the ending most of its lines had.
- A block's cache is keyed by its address and checked by its serial: a freed block's address can come back for another.
- The cells: the editor draws on a monospace grid; a tab goes to its stop, a wide character takes two cells. A
  character outside ASCII is drawn alone at its cell, so a face's advance never moves the grid.
- A path has one form (`path_clean`: the system's separators, no `.` nor `..`), taken where it comes in; on Windows
  the case does not count (`paths_same`). An 8.3 folder name is not resolved: that reads the disk.
  Local file paths use native syntax. A backslash is part of a name on POSIX. Protocol names keep their own syntax.
- Positions are bytes of a line. Find, wrap, folds and brackets read lines, never the whole text.
- Each test writes its own files. Headless tests use software rendering by default.
  The release build's scroll probe measures hardware frames without opening a desktop window.

On a tag push, publication requires the master CI run for the same commit.
Manual builds run their own checks. The Linux package uses Debian for its glibc baseline.

The site takes its download version from the changelog. Packaging can still be in progress when master changes.
Keep the current site until Trame verifies all three downloads. Each platform has a signed update manifest.

Keep the release commit and tag local until the maintainer pushes the commit to master.
A signed tag must identify the exact commit that passed master CI and the Apple Silicon installation tests.
Publish all three platforms together so clients never see a stable version with a missing update manifest.
Keep screenshots separate from the disk image. The signer needs only the tested image and its checksum.
Refuse a changed tag or an existing draft to avoid replacing files that clients already trust.

On macOS, the release DMG and its SHA-256 file must agree with the release metadata.
The app has a local signature. Explain the first launch warning before users install it.
Keep the download links in the HTML. A desktop hint can add a shortcut, but every file must remain reachable
without JavaScript. Let mobile and unknown browsers choose instead of guessing their operating system.
Keep Apple's explanation next to the first-launch warning. The signature does not establish notarization.
After a release, rebuild from the current master so a delayed notification cannot restore an older page.

## Mac installation

Keep the blue ink and feather in the Plume repository. The image contains the product name and installation text.
Trame supplies the Finder layout. Keep the artwork outside the signed application.

## File Index

- [features/interface.md](features/interface.md): visual hierarchy, compact controls and keyboard access across the editor
- [data/text.md](data/text.md): versions and blocks, edits, encodings and endings, why not a rope or a piece table
- [data/document.md](data/document.md): a document, its selections, its undo steps, its format
- [features/opening.md](features/opening.md): the opening's budget and its rules, what waits for the first frame, the
  numbers and how they are measured
- [features/editor.md](features/editor.md): the editor's view: rows, wrap, folds, the cells, what a frame reads, the
  margin, the minimap, the carets and the selections
- [features/document-drag.md](features/document-drag.md): the cursor's card and the tab insertion preview
- [features/find.md](features/find.md): find and replace in a document, patterns, in the selection
- [features/find-in-files.md](features/find-in-files.md): find in a folder's files, which files, the list
- [features/recipes.md](features/recipes.md): a project's recipes (`.plume/recipes`, justfile, Makefile, package.json, the Odin tool), run in a terminal; the places a compiler names, opened with Ctrl and a click
- [features/go-to-file.md](features/go-to-file.md): Ctrl+P, a file of the folder by its name, the index and its life
- [features/folder.md](features/folder.md): the folder's tree and the side panels, git's letters
- [features/git-gutter.md](features/git-gutter.md): the lines changed since the last commit, the preview, put back
- [features/session.md](features/session.md): the session, the unsaved text kept, the restore
- [features/file-watch.md](features/file-watch.md): a file changed on the disk
- [features/desktop.md](features/desktop.md): the install, the single instance, open at a line from a terminal
- [features/window-lifetime.md](features/window-lifetime.md): launch admission, worker shutdown and the final session write
- [features/markdown-preview.md](features/markdown-preview.md): Markdown preview and live side-by-side preview parsed on a worker
- [features/lpf-actions.md](features/lpf-actions.md): project execution, action inputs, preview and atomic undo
- [features/lpf.md](features/lpf.md): LPF crash-isolated language provider integration: live diagnostics, rich clickable hover cards, completions, go-to-definition, and the LPF debug panel
