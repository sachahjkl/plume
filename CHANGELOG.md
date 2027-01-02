# Changelog

All notable changes to plume are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the versions follow [semantic versioning](https://semver.org/).

## [0.21.4] - 2027-01-02 12:43

### Changed
- **Manage your licence in Settings.** Select the trial status to open Licence. You can replace your licence or confirm its removal. If verification fails, your current licence stays active.

## [0.21.3] - 2027-01-01 12:48

### Added
- **Seven-day trial.** The Licence page shows the trial status. All features remain available after the trial ends.

### Changed
- **Mac installation.** Finder shows Plume beside the Applications folder. The background shows where to drag the app.

### Fixed
- **Single-line fields.** Text stays visible as you type. On Windows, the caret and selection stay aligned with the text while fonts load.

## [0.21.2] - 2027-01-01 04:27

### Fixed
- **Keep the last edit when leaving Settings.** The current edit is validated before Settings closes.
An import stops at the last applied row.
- **Hide all windows as soon as Plume quits**: The main window and detached windows leave the screen before Plume waits for final saves.
This also applies after a native close request.
The same shutdown deadline covers the waits and the native window destruction between them.
Drafts from a pending restore survive alongside new edits. If some drafts cannot be saved, Plume saves the other drafts and skips restart.
If the replacement fails to start, Plume reports the failure and keeps the saved drafts.
- **Keep the window responsive during startup and shutdown**: Plume prepares the preferences writer and resolves the dialog history path on a worker. Linux and Windows process desktop completions while Plume saves the session and preferences. If a final save fails, Plume reports the failure and skips restart.
Plume retries preferences that were not yet queued and reports write errors even when the window is idle.

## [0.21.1] - 2026-12-31 18:26

### Added
- **Signed updates for Apple Silicon**: Each stable release now includes a signed update manifest for the tested Mac disk image alongside the Linux and Windows updates.
- **Signed updates on macOS**: Install updates from Settings and reopen Plume with its session, including unsaved edits.
- **Download Plume for Mac.** The site offers a DMG and its SHA-256 checksum for Apple Silicon on macOS 13 or later.
Apple has not notarized the app. macOS can block the first launch.

### Changed
- **Choose a download on the home page.** On a desktop, the button downloads the file for your system.
Use the arrow to choose another file. On mobile, the button opens the full list.

### Fixed
- **Restart after a save failure**: On Linux and Windows, Plume no longer restarts if the final session or preferences cannot be saved.

## [0.21.0] - 2026-12-31 04:40

### Added
- **Integrated terminal on macOS.** Open a shell or run a project recipe in the terminal panel. Use Command+C and Command+V to copy and paste.
- **Native macOS menus and title bars**: Document windows use the macOS menu bar and native window buttons. Each window keeps its own document commands and confirmation prompts.
- **Open text files from Finder**: Plume on Apple Silicon opens files from Finder and opens dropped files and folders.
Open several files at once and keep unsaved edits in existing tabs.
Install and update from the development DMG on macOS 13 or later.
**View latest release** opens the stable release page, which has no Mac download.

### Changed
- **Clearer editor prompts**: See what happens before discarding edits or overwriting a file. Find shorter messages in search, settings, and the welcome screen.
- **Editor drawing on Apple Silicon.** Metal now draws text and selections directly as you type or scroll.
- **Rysana Mono in the editor.** The editor uses Rysana Mono Variable by default and keeps syntax spans aligned to the grid.

### Fixed
- **Windows ZIP licence**: The Windows archive includes the original Agility SDK licence as a separate file.
- **Restore tabs after the opening picture**: Plume waits for the current tab's text or opening error before it reads the other restored tabs in order.
The startup probe reports the first frame without a file and fails when the requested timing is unavailable.
- **Native menu order**: macOS menu commands run in order with typing and apply only to the window and tab that opened the menu.
- **Document text on macOS.** Plume now shows cached lines of text when you open or edit a document on a Mac.
- **Hide unsupported settings on macOS.** Settings and the command palette no longer offer application menu shortcuts or automatic startup at login.
- **Check external changes after opening or saving a file.** Plume reloads a tab without edits and keeps its caret. If the tab has edits, you can keep them or reload the file.
- **Open files in the running editor safely.** A second command-line launch reports an error if the running editor cannot accept its paths. The editor keeps ownership until it finishes saving the session.
- **Close cleanly after opening Markdown.** Plume waits for reading-effect preparation when you close the editor after opening a Markdown file.
- **File drops**: Open the files from the completed drop when another drag enters the window before Plume processes it.
- **Opening many files**: Plume stays responsive while opening files from Finder, a drop or another launch.
- **macOS launch arguments**: Plume starts when LaunchServices adds a process serial number before its arguments.
Use `--` to open paths without interpreting flags or caret positions.
- **Build Plume on Apple Silicon**: The Mac build now links the character conversion functions that Git uses for file names.

## [0.20.0] - 2026-12-18 14:39

### Changed
- **A dedicated reading page for Markdown.** Full preview centres a narrower page, uses a serif reading font by default and gives the document title more room. The header's animated selector switches layouts with the keyboard or pointer. The margin grips appear when you use them. Reset reading zoom from the status bar.
- **Markdown reading view.** Full preview now gives the title and sections distinct sizes and slightly enlarges the prose. Split preview keeps its compact layout.
- **Settings follow the work of writing.** Open Editor first, see font and indentation changes in a live sample, and find related preferences together.
- **Prepare the first Markdown transition earlier.** On software Vulkan, Plume prepares text and Materialize in the background while you edit the source.
- **Editorial interface and Markdown reveal**: Plume uses quieter controls and reveals the full Markdown preview in place. Turn off animations to switch views immediately.

### Fixed
- **Markdown preview cadence**: the full preview wakes sooner during its reveal on high-refresh monitors.
- **Markdown preview reveal**: the first visible dissolve starts sooner when the graphics driver needs to prepare the effect.
- **Centred Markdown preview on open**: The reading column starts centred as soon as the full preview opens.

## [0.19.2] - 2026-12-17 22:14

### Fixed
- **Keep the end of long signatures visible.** If the signature wraps again, Plume keeps the last line in view when you scroll to the end.

## [0.19.1] - 2026-12-17 21:40

### Fixed
- **Windows builds.** The project tool now links the thread wait and wake functions that Formula 0.23.0 uses.

## [0.19.0] - 2026-12-17 21:33

### Added
- **File access in Formula hovers.** See file access contracts and follow calls to their source independently of blocking calls.
- **Follow blocking calls.** Hover over a function to see its contracts, jump through a call path or find out why analysis stopped.

### Fixed
- **Long signatures stay readable.** Hover cards and signature help wrap arguments and keep the code colours. Scroll to read the rest or copy the original signature.
- **Responsive editor callbacks**: Plume opens and keeps processing input while background jobs are queued.

## [0.18.2] - 2026-12-16 23:10

### Changed
- **Formula diagnostics.** Builds now report all Formula diagnostics as errors in the project’s sources and tools.

### Fixed
- **Button widths and window resizing.** Text buttons keep their width in optimized builds. On Wayland, switching between floating and tiled layouts no longer shows a frame at the old size.

## [0.18.1] - 2026-12-15 23:03

### Fixed
- **Save project changes on Windows.** Plume can now prepare changes to files without tabs across different path lengths.

## [0.18.0] - 2026-12-15 22:39

### Added
- **Rename Formula procedures across files.** Choose the project entry and review every affected file, including files without tabs. Apply or undo the changes together.
- **Language actions across open documents.** Review all changes together. Apply, undo or redo the group from any affected document.
- **Native Formula analyzers.** Review a folder’s native packs before allowing them to run. Revoke access to return to built-in checks.
- **Control recipes from the terminal.** Stop or rerun a recipe and jump to reported locations. Each tab shows its process state.
- **Preview language actions.** Press `Ctrl+.` at the caret or click the lightbulb beside a diagnostic. Choose a fix or refactoring. Review the changes in the editor and undo them in one step.

### Changed
- **Review matches and Git changes.** Search controls show progress and match position. Git previews highlight the changed text and ask before discarding it.
- **Navigate code from the keyboard.** Move through symbols and references with the arrow keys. Signature help identifies the active parameter. Diagnostic popups separate messages from source locations.
- **Switch Markdown views without losing your place.** Select source, split view or preview in the title bar.
- **Manage language providers by extension.** Review each provider’s state, edit its association or restart it from the row menu.
- **Start from the welcome screen.** Open recent files or run a command. Tabs distinguish unsaved and external changes. Narrow windows group format controls in one menu.
- **Compare code colours in Settings.** Each scheme shows the same code sample in the current light or dark mode. Comments and line numbers have more contrast.
- **Review language actions at a glance.** Set Boolean options with checkboxes. Switch between unified and side-by-side previews with the layout icons. Move between changes and see the changed text within each line.

### Fixed
- **Editor scrollbars stay inside the document.** Resizing the editor no longer draws a scrollbar over the status bar.
- **Readable tooltips.** Text in the preview layout switch now has space on all sides.
- **Restarting a language provider dismisses old completions.** Plume rejects stale edits before changing the document or its undo history.

### Security
- **Opening a folder no longer runs Odin tools.** Plume reads recipe declarations without executing project tools. Add tool commands to .plume/recipes to run them explicitly.

## [0.17.0] - 2026-12-14 01:45

### Added
- **Preview files while dragging.** On Wayland, a preview follows the pointer from the sidebar into another window. It shows the file icon, name and number of selected items.

### Fixed
- **Drag files and folders on Wayland.** Plume accepts drops without another pointer movement. In the file tree, hover over a folder to open it. Hold Ctrl to copy or press Escape to cancel.

## [0.16.1] - 2026-12-13 19:01

### Fixed
- **Mixed drops on Windows.** Drop files and folders together. Dropping an open file with different path separators reuses its tab.

## [0.16.0] - 2026-12-13 18:54

### Added
- **Open folders.** Pass a folder to Plume or drop it on a window to show its tree in Files.

## [0.15.0] - 2026-12-13 17:13

### Added
- **Terminal tabs**: Open several terminals and hide the panel without stopping their processes or losing the active tab.

### Fixed
- **Tab drag card**: When you drag a tab out of its window, the card shows the tab's icon and name. The card has an opaque background and rounded corners.

## [0.14.1] - 2026-12-13 15:05

### Fixed
- **Windows package.** The Windows release includes the navigation, zoom, module documentation, terminal and tab preview changes from 0.14.0.

## [0.14.0] - 2026-12-13 14:58

### Added
- **Navigation history.** Use Alt+Left and Alt+Right to revisit cursor positions across files, including definitions and references.
- **Module documentation.** Hover over a Formula import or alias to see documentation and highlighted examples. Press F12 to open the module.

### Changed
- **Zoom up to 3200%.** The editor and Markdown preview remember the full zoom level after a restart. Line numbers leave room for the text. Ctrl+0 restores 100% in either view.

### Fixed
- **Tab drop preview.** The preview now covers the strip without a blue line or outline. The new tab button moves after the preview and hides if it cannot fit.
- **Terminal layout and zoom.** Ctrl+ù opens the terminal below the editor. The file tree keeps its full height. New terminals start at the editor zoom, limited to 50–300%.

## [0.13.2] - 2026-12-13 12:47

### Changed
- **Text rendering after edits.** Plume now uses Trame 0.404.2 to refresh only temporary glyph outlines and reuse finished ones.

## [0.13.1] - 2026-12-13 11:47

### Fixed
- **Text stays sharp after edits.** Plume replaces temporary letter outlines when the final glyphs are ready, including on RGB displays.

## [0.13.0] - 2026-12-13 11:36

### Added
- **Complete an expression after a dot.** Preview the call and its import before accepting. Use Tab and Shift+Tab to move between arguments. One undo removes the call and import.
- **Language providers.** In Settings → Languages, set the executable and language ID for each file extension. Plume discovers installed LPF providers, shows their status and lets you disable or restart them.

### Changed
- **Faster scrolling in code.** Plume reuses the text of visible rows as they move. Selections, carets and search highlights stay live.
- **A blue quill marks unsaved edits.** It replaces the file icon until you save or undo your changes. The tabs stay in place.
- **Document tabs in the title bar.** Main and detached windows use the same compact tabs. Open the menu at the left or use + to create a document. Split panes keep their own tabs.

### Fixed
- **Rounded first tab.** The first tab keeps its rounded top corner beside the menu button.
- **Editor zoom survives a restart.** Plume remembers the zoom for text and Markdown previews. Ctrl+0 restores the configured size.
- **Document tab drags.** The source tab fades during a drag. When you drag a detached document back, the tabs move aside to show where it will land.

## [0.12.0] - 2026-12-13 08:39

### Added
- **Move a tab to its own window.** Drag a tab outside the window. Drag it back between tabs, or close the window to return it. Your edits, selections, scroll position and undo history stay with the document.

### Changed
- **Hover actions.** Go to definition now uses the normal button height. F12 appears beside it. Use the copy icon to copy the signature.

### Fixed
- **Automatic language support.** Plume finds Formula on PATH without PLUME_LPF_PROVIDER. Hover, diagnostics and navigation start when you open a Formula file.

## [0.11.2] - 2026-12-13 00:09

### Fixed
- **Repeat a hover.** Move the pointer away and back to see the type at the same position again.
- **Go to definition across files.** F12 and the hover card open the declaration in imported files. Plume now finds Formula on PATH instead of using an old development build.

## [0.11.1] - 2026-12-12 23:32

### Fixed
- **Restore Linux release packages.** The Linux build now uses the same Formula revision as the Windows build.

## [0.11.0] - 2026-12-12 23:13

### Added
- **LPF edit timeline.** Enable Edit timeline in the LPF inspector to see queue, language check and frame times above the status bar.
- **Formula v0.14.0 editor capabilities**: linear-time Thompson NFA regex search via `std:text/regex`, Format Document (`Alt+Shift+F`) for Formula buffers via `formula fmt` on a worker thread as a single undoable edit, live workspace file watching via `std:os/watch` to automatically refresh the file tree and git status, and `.lex` language provider support (`lex lpf`) in the LPF client.
- **LPF language intelligence and live LPF debug panel**: connected Plume to the crash-isolated LPF shared-memory provider (`memfd` SPSC rings) with live diagnostics, caret-anchored completions (`Ctrl+Space` and auto-suggest), rich clickable hover cards (symbol kind, syntax-highlighted signature, multi-line documentation, and **Go to definition** / **Copy signature** actions), go-to-definition (`F12` and `Ctrl+Click`), automatic crash recovery with document resync, and an **LPF** panel in Plume's debug window (`Ctrl+Alt+Shift+D`) displaying live ring cursors, microsecond latency plots, wire logs, and a `SIGKILL` crash-test control.

### Changed
- **Rulers.** Add several columns at once in Settings. Remove individual rulers with the keyboard or a click.
- **Later diagnostic check.** Plume can include a reply that arrives while it draws the rest of the window, without delaying typing.
- **LPF edit timeline.** Compare stage durations by width. Select a stage with the mouse or arrow keys. The values stay in fixed positions.
- **Earlier type checks.** Plume sends ordinary typing before it builds the editor. Diagnostics that arrive while it draws the text can appear in the same frame.
- **Readable LPF timings.** The edit timeline keeps each reading visible while you type. Icons and arrows show the order of the three steps.
- **Earlier diagnostics.** Plume can show a type error or clear it in the same frame as the edit. The LPF timeline shows how many extra frames each check took.
- **Read-only Trame**: Nix builds Plume directly from the pinned Trame source without copying it. Release archives include the Lucide licence from the selected Trame source.
- **Resize the Markdown preview.** Drag either margin to set the reading width. Plume remembers it and lays out only nearby blocks when scrolling. The Files sidebar keeps its panel controls in the menu.

### Fixed
- **Diagnostics after rapid edits.** Plume skips outdated replies during drawing so a ready type error can appear with the edit.
- **Faster language feedback.** Edits wake the language worker as soon as a launch thread is available.
- **Formula and Lex language services start again.** Plume now passes the shared memory arguments that both command-line providers expect.
- **The Files sidebar follows the active file.** Opening a file or switching tabs selects its row and expands its parent folders. An active sidebar filter stays open.

## [0.10.0] - 2026-12-07 06:11

### Changed
- **Startup probe and Opening debug panel on `base.start_steps`**: `--probe-start`, `plumetool startup`, and the Opening debug panel now read `base.start_steps` from process start. They report both the toolkit's steps (early device preload, window, interface font, renderer) and Plume's own steps, including worker file reads.
- **Formula v0.8.0 and Trame v0.383.0**: Plume now builds with Formula v0.8.0 and Trame v0.383.0.
- **Formula and Trame runtime**: migrated plume and its build tooling (`src/`, `src/text/`, `tools/plumetool/`) from Odin to Formula on Trame, including a linear-time PikeVM regular-expression engine and an inline Myers line diff.

### Fixed
- **Auto-indentation and closing bracket placement**: typing `}`, `]`, or `)` at the start of an indented line now aligns with the matching opening bracket's line in C, Formula, and other brace languages (supporting K&R, Allman, nested blocks, tabs, spaces, and `switch`/`case`). Pressing Enter ignores trailing comments, splits matching `{}`/`()`/`[]` pairs across lines, and typing `:` aligns `case`/`default` labels within a `switch` block.
- **Terminal shortcut and editor focus**: ``Ctrl+` `` now focuses an open terminal when another area has focus, and closes the terminal and returns focus to the editor only when the terminal already has focus. Added dedicated Focus terminal (``Ctrl+Shift+` ``), Focus editor (`Ctrl+1`), and Toggle terminal commands.
- **Windows background git commands and first-open logo**:
  - Run git lookups (Find in files, margin diff, and folder git status) through `gt:process` with `CREATE_NO_WINDOW`, stopping Windows from flashing visible console windows during searches and file actions.
  - Display Plume's embedded quill logo on the first-open welcome screen and Windows setup dialog instead of the Lucide feather icon.

## [0.9.0] - 2026-12-03 23:54

### Added
- **A recipe's errors in the editor**: after a run, its errors, warnings and notes show in their files: a mark in the margin, a wavy line under the word, the message at the line's end, and, when the pointer rests on them, a tooltip with the whole message and the compiler's own lines. A tool plume does not know gets its own patterns in .plume/finders, written with holes ({file}:{line}:{col}: {kind} {message}), no regular expression to write.

## [0.8.1] - 2026-12-03 23:12

### Fixed
- **Ctrl+P asked again finds again**: the same search typed after another one, or at a new opening of the palette, shows its files at once instead of an empty list.

## [0.8.0] - 2026-12-03 22:45

### Added
- **The usual keys of tabs**: Ctrl+Tab, Ctrl+Page Down and Page Up go to the next and the previous tab, Alt+1 to Alt+9 to a tab by its place, Ctrl+Shift+Page Down and Page Up move a tab along its strip, and Ctrl+Shift+T reopens the tab closed last at its place. The text of the tab shown takes the keyboard.
- **Terminal and recipes**: Ctrl+` opens a shell in the folder, in a panel along the bottom. Ctrl+Shift+R runs a recipe of the project: those of .plume/recipes, a justfile, a Makefile, package.json's scripts or the project's Odin tool; Ctrl+Shift+B runs the last one again. Ctrl and a click on a file:line:col in a terminal opens it, and F8 and Shift+F8 go through the errors of the last run.

### Changed
- **Find in files in a bar, its answer a document**: Ctrl+Shift+F opens a one-row bar above the status bar (Escape closes it), and the results are the tab Find results, as Sublime Text shows them: each file a header, each match its line with the lines around it (find.context_lines, 2 by default), the matches coloured. Enter, a double click or Ctrl and a click on a line opens the file there, and F8 and Shift+F8 go through the matches.

### Fixed
- **Short tab titles stay whole**: when the tabs need room, the widest give way first; a short file name keeps all its letters while a long one is cut.
- **A truncated tab's close button**: the cross follows the tab's words or their ellipsis closely, with no wide blank before it.

## [0.7.1] - 2026-12-03 19:16

### Added
- **Lex and formula in colour**: .lex files are coloured as Lex and .fm files as formula, and a block comment inside a block comment ends at its own close in Odin and formula.

## [0.7.0] - 2026-12-03 16:58

### Added
- **Go to a file (Ctrl+P)**: type a part of a file's name, typos forgiven, to find a file of the open folder; Enter opens it. The files you open often come first, in every program of the suite. Recent files are in the same list.

### Changed
- **Side panels at the right**: the folder's files and find in files open at the right of the documents, under the title bar. The text no longer moves when a panel opens. A panel that you moved stays where you put it.

## [0.6.1] - 2026-12-03 08:45

### Fixed
- **Even spacing between syntax-highlighted tokens**: disabled Paper Mono duospace and narrow-space features in the fixed-cell editor grid and removed per-span logical pixel rounding so tokens such as `.` and method names keep uniform spacing across columns and fractional DPI scales.

## [0.6.0] - 2026-12-02 23:30

### Changed
- **Settings tooltips, Vulkan/Direct3D 12, and smaller Linux binaries**: updated to gui_toolkit v0.375.0. Setting rows stay on one line and show their descriptions in delayed hover tooltips instead of inline paragraphs. Linux renders directly on Vulkan and Windows uses Direct3D 12 with runtime Vulkan fallback (no wgpu-native). Linux release binaries strip unused native code with `-Wl,--gc-sections`, and builds reuse prebuilt `gt_native` archives.

### Fixed
- **Reverting a changed block from the git margin preview**: clicking Put it back applies the commit lines before freeing the preview buffer, preventing corrupted text in the reverted lines.

## [0.5.0] - 2026-12-01 12:59

### Added
- **A caret that glides**: a single caret glides to its new place in the motion and the time of Appearance › Caret. With several carets, they jump.

### Changed
- **plume's logo in the title bar and in About**: the title bar and the About dialog show plume's blue quill, not a plain feather icon.

## [0.4.4] - 2026-12-01 09:22

### Fixed
- **No crash when a tab closes**: closing a tab by its cross, in a floating panel or elsewhere, no longer makes plume stop.
- **Folded line marker**: the three dots after a folded line sit at the middle of their box, not low and past its right edge.

## [0.4.3] - 2026-12-01 08:52

### Fixed
- **No crash in the line numbers after an edit or a reload**: plume no longer stops when a file grows by several blocks (a large paste, or the file reloaded after it changed on disk) between the build of a frame and the draw of its line numbers.

## [0.4.2] - 2026-11-30 20:39

### Changed
- **Paper Mono and diagram themes**: Paper Mono is the default monospace font, with a font picker and its OpenType features in Appearance › Text. Mermaid diagrams in the Markdown preview keep the text's size, scroll sideways when wide, and take their theme from Appearance › Diagrams.

## [0.4.1] - 2026-11-28 17:57

### Added
- **Binary cache for `nix run`**: `nix run github:sachahjkl/plume` downloads the built program from https://cache.froment.software instead of building it.

### Changed
- **Short description.** Updated Plume's desktop entry, site metadata, and About modal to the concise "Text editor" label.

## [0.4.0] - 2026-11-28 11:23

### Added
- **Markdown preview and side-by-side live preview**: preview Markdown files rendered (Ctrl+Shift+V) or side by side with live updates and synced scrolling (Ctrl+Alt+V), parsed off the interface thread.

### Changed
- **About Plume modal**: About Plume (Shift+F1) opens a dialog with version and diagnostics copy actions, quick links, and a built-in What's new button that jumps straight to the in-app changelog.
- **Cleaner debug panel names**: removed the redundant Plume  prefix from debug window panel tabs (Opening, Document, Editor, Workers, Find, Git, Session, Folder).
- **Settings in a resizable modal**: opening Settings (Ctrl+,) shows a resizable dialog over the editor so theme, colour scheme, font size, minimap, wrap, and other changes appear live behind it.

### Fixed
- **Scoped Language, Encoding, Line Ending, and Indentation pickers**: each document picker opens its own searchable popup menu anchored above the status bar with only its own options and the current value checked.
- **Go to line (Ctrl+G)**: typing a line or line:column now updates live, shows the target line's text, live-peeks the line in the editor behind the palette, jumps on Enter, and restores the previous view on Escape.
- **No syntax highlight flash on line moves or edits**: moving lines with Alt+Up or Alt+Down and editing highlighted files keep syntax colours without flashing uncoloured text while re-highlighting runs.

## [0.3.0] - 2026-11-28 00:24

### Added
- **Debug panels.** Ctrl+Alt+Shift+D shows eight panels of Plume's own state: the opening's steps and the builds' times, the document (its format switched live, read it again, save, simulate a change on the disk or an unreadable file), the editor's look changed live and its cache dropped, the workers, the find, the margin's changes, the session and the folder, each with acts that do what they say.

### Changed
- **Compact rows shortcut.** Compact rows now uses Ctrl+Shift+Alt+R instead of Ctrl+Alt+Shift+D, leaving Ctrl+Alt+Shift+D for the debug window.
- **The window redone, closer to the editors one knows.**
  - A menu bar (File, Edit, Selection, View, Go, Find, Help) with each command's words and key; the file's name and its folder centred on the window. The row of small unlabelled icons is gone.
  - The folder's tree is the toolkit's: indentation guides, icons, a search as one types, new file and new folder, rename, delete, drag and drop, and git's letter beside each changed file. The side panels are panels, not tabs; their acts show under the pointer.
  - The margin: numbers right-aligned, the caret's line brighter, the changes as thin bars in their own column clear of the text, fold chevrons only under the pointer.
  - A change's old lines open between the lines, under it, with Put it back, the previous and the next change: nothing of the text is covered any more.
  - The find bar starts at the text's column, its switches inside the field, a readable "3 of 17", a tooltip on every button.
  - A dense status bar with separators: the git branch, the place, the indentation, the encoding, the line ending and the language, each a button.
  - The scroll bar shows the find's matches and the changes as ticks; the minimap sits inside the editor, on the text's ground, and shows the view's place under the pointer.

## [0.2.1] - 2026-11-27 11:52

### Fixed
- **Windows: one tab per file and find in files.** A file opened by two forms of its path opens one tab, and find in files lists the folder when git gives no list.

## [0.2.0] - 2026-11-27 11:10

### Added
- **Plume, a text editor for code and prose.** A file opens with its text in the first frame, a large one shows its start while the rest is read. Tabs and panes, colour schemes dark and light, several carets and a column, find and replace with patterns and inside the selection, find in the folder's files, the folder's tree, the lines changed since the last commit with their preview, folding, wrap, minimap, rulers and guides. The session keeps the tabs and their unsaved text; a file changed on the disk is read again or you choose. Encodings and line endings are kept and switched from the status bar. plume file:12:5 opens a file at a line, in the running window, and a name with no file opens empty for the save to make it. A save never leaves a file half written, keeps its mode and its links, never writes over what another program wrote since, and never writes a character its encoding cannot hold.

[0.21.4]: https://github.com/sachahjkl/plume/releases/tag/v0.21.4
[0.21.3]: https://github.com/sachahjkl/plume/releases/tag/v0.21.3
[0.21.2]: https://github.com/sachahjkl/plume/releases/tag/v0.21.2
[0.21.1]: https://github.com/sachahjkl/plume/releases/tag/v0.21.1
[0.21.0]: https://github.com/sachahjkl/plume/releases/tag/v0.21.0
[0.20.0]: https://github.com/sachahjkl/plume/releases/tag/v0.20.0
[0.19.2]: https://github.com/sachahjkl/plume/releases/tag/v0.19.2
[0.19.1]: https://github.com/sachahjkl/plume/releases/tag/v0.19.1
[0.19.0]: https://github.com/sachahjkl/plume/releases/tag/v0.19.0
[0.18.2]: https://github.com/sachahjkl/plume/releases/tag/v0.18.2
[0.18.1]: https://github.com/sachahjkl/plume/releases/tag/v0.18.1
[0.18.0]: https://github.com/sachahjkl/plume/releases/tag/v0.18.0
[0.17.0]: https://github.com/sachahjkl/plume/releases/tag/v0.17.0
[0.16.1]: https://github.com/sachahjkl/plume/releases/tag/v0.16.1
[0.16.0]: https://github.com/sachahjkl/plume/releases/tag/v0.16.0
[0.15.0]: https://github.com/sachahjkl/plume/releases/tag/v0.15.0
[0.14.1]: https://github.com/sachahjkl/plume/releases/tag/v0.14.1
[0.14.0]: https://github.com/sachahjkl/plume/releases/tag/v0.14.0
[0.13.2]: https://github.com/sachahjkl/plume/releases/tag/v0.13.2
[0.13.1]: https://github.com/sachahjkl/plume/releases/tag/v0.13.1
[0.13.0]: https://github.com/sachahjkl/plume/releases/tag/v0.13.0
[0.12.0]: https://github.com/sachahjkl/plume/releases/tag/v0.12.0
[0.11.2]: https://github.com/sachahjkl/plume/releases/tag/v0.11.2
[0.11.1]: https://github.com/sachahjkl/plume/releases/tag/v0.11.1
[0.11.0]: https://github.com/sachahjkl/plume/releases/tag/v0.11.0
[0.10.0]: https://github.com/sachahjkl/plume/releases/tag/v0.10.0
[0.9.0]: https://github.com/sachahjkl/plume/releases/tag/v0.9.0
[0.8.1]: https://github.com/sachahjkl/plume/releases/tag/v0.8.1
[0.8.0]: https://github.com/sachahjkl/plume/releases/tag/v0.8.0
[0.7.1]: https://github.com/sachahjkl/plume/releases/tag/v0.7.1
[0.7.0]: https://github.com/sachahjkl/plume/releases/tag/v0.7.0
[0.6.1]: https://github.com/sachahjkl/plume/releases/tag/v0.6.1
[0.6.0]: https://github.com/sachahjkl/plume/releases/tag/v0.6.0
[0.5.0]: https://github.com/sachahjkl/plume/releases/tag/v0.5.0
[0.4.4]: https://github.com/sachahjkl/plume/releases/tag/v0.4.4
[0.4.3]: https://github.com/sachahjkl/plume/releases/tag/v0.4.3
[0.4.2]: https://github.com/sachahjkl/plume/releases/tag/v0.4.2
[0.4.1]: https://github.com/sachahjkl/plume/releases/tag/v0.4.1
[0.4.0]: https://github.com/sachahjkl/plume/releases/tag/v0.4.0
[0.3.0]: https://github.com/sachahjkl/plume/releases/tag/v0.3.0
[0.2.1]: https://github.com/sachahjkl/plume/releases/tag/v0.2.1
[0.2.0]: https://github.com/sachahjkl/plume/releases/tag/v0.2.0
