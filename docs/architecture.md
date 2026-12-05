# Architecture

## The files

| File | What it holds |
|---|---|
| `src/text/` | the text model: versions of immutable blocks, edits, encodings, find, cells, folds and brackets (module `plume_text`, its own tests) |
| `src/main.fm` | the command line, the single instance, the loop, the opening's probe |
| `src/app.fm` | the App: its start (the workers first, the files read while the window opens), its end, the documents' list, the theme |
| `src/doc.fm` | a document: its version, selections, undo steps, format |
| `src/editor_layout.fm` | the rows of a document's view: the per-block cache, wrap, folds |
| `src/editor_view.fm` | the editor's boxes and their drawing: the margin, the text, the minimap |
| `src/editor_input.fm` | typing, moves, the pointer, several carets, a column, the clipboard |
| `src/editor_commands.fm` | the commands on lines and selections |
| `src/io.fm` | reading, writing, colouring, on workers |
| `src/find.fm`, `src/search_panel.fm` | find and replace in a document; find in the folder's files |
| `src/tree.fm` | the folder's tree |
| `src/git.fm` | the changes since the last commit, their preview |
| `src/session.fm`, `src/file_watch.fm`, `src/recent.fm` | what plume keeps; the files followed on the disk |
| `src/actions.fm`, `src/palette_sources.fm`, `src/menus.fm` | the command table, the palette's sources, the menus |
| `src/view.fm` | the window: the title bar, the dock, the status bar |
| `src/settings*.fm`, `src/schemes.fm` | the preferences, their page, the colour schemes |
| `src/integration.fm`, `launch.fm`, `updates.fm`, `licence.fm`, `program_actions.fm` | the suite's parts: install, instance, launches, updates, licence, the program's commands |
| `src/*_test*.fm` | the tests, headless |

## The threads

| Thread | Does |
|---|---|
| the interface's | the documents, the frames; never waits on the disk |
| `App.io` (2 workers) | files read and written, the session, the folder's tree |
| `App.bg` (2 workers) | colours, git, finds, replace all, find in files |
| `App.pool` | launches: a browser, a file manager, Open with |
| the file watch | waits on the open files' folders |
| the instance's server | takes a second start's files |

A worker's answer is a `ui.post`; it finds its document by id and is let go when the document is gone.

## The tests

`plumetool test`: `src/text`'s (the model alone) and `src`'s (the program in a headless session of the toolkit: real frames,
input through the event path, files in each test's folder). `GUI_PERF=1` runs the opening's timing test.
