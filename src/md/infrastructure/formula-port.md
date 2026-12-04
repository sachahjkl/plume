# Pure-Formula Port

`src_fm/` holds a standalone, pure-Formula implementation of Plume built directly on `gui_toolkit/src_fm` (`gt:*`) and the Formula standard library, with zero Odin, C, Rust, or Zig dependencies.

## Purpose

- Verify that a full multi-tab code and prose editor fits on the pure-Formula `gui_toolkit` stack without blocking the interface thread.
- Produce a single static native binary (`build/plume_fm`) with sub-second release builds, deterministic headless testing, and 1280x720 software-rasterized frame benchmarks on 5,000-line syntax-highlighted documents.

## Layout

- `src_fm/workspace.fm`: multi-document buffer manager (`Buffer`), incremental `gt:syntax` line-state cache, find-in-file index with grouped-undo replace-all, Myers `gt:diff` against saved disk snapshots, and non-blocking `gt:tasks` workers for directory tree walks, file loads, atomic saves (`gt:fsx.write_file_atomic`), and recursive find-in-files.
- `src_fm/app.fm`: immediate-mode UI (`Plume_App`) with collapsible workspace `tree_view`, draggable/closable `pane_tabs` with dirty dots, `text_area` with line numbers and `gt:syntax`, right split preview (`gt:markdown` or `gt:diff`), inline Find/Replace bar, Command Palette (`Ctrl+K`), Quick File Open (`Ctrl+P` with fuzzy + Frecency), Settings modal (`gt:prefs_page` + `gt:config`), scoped `gt:shortcuts`, context menu, popover, and toasts.
- `src_fm/main.fm`: CLI entry point supporting `--frames=N` (headless), `--seed=N` (synthetic N-line benchmark document and workspace), `--bench`, optional file or directory argument, and native X11/Win32 interactive mode via `gt:host`.
- `build.fm`: Formula build script emitting `build/plume_fm` (static ELF64 on Linux, PE32+ on Windows).
- `tests_fm/test_plume.fm`: strictly headless automated test suite (zero OS windows) passing in both debug and `--release` modes.

## State Machines

- **Buffer**: `Empty` -> `Loading` (async worker) -> `Ready` (clean) <-> dirty (text differs from saved snapshot) -> `Saving` (atomic temp+rename worker) -> `Ready` (clean), or `Error`.
- **Workspace Tree**: `Idle` -> `Loading` (`CH_TREE_WALK`) -> `Loaded` (flat visible `Tree_Row` list + `Tree_Index` rebuilt only on load or folder toggle).
- **Async Channels (`gt:tasks`)**:
  - `CH_TREE_WALK (1)`: recursive workspace tree scan; newer root supersedes older scan by serial.
  - `CH_FILE_LOAD (2)`: disk read for an opened tab.
  - `CH_FILE_SAVE (3)`: atomic save via `gt:fsx.write_file_atomic`.
  - `CH_WORKSPACE_GREP (4)`: recursive find-in-files; newer query cancels stale worker results automatically by serial.
  - `CH_CONFIG_SAVE (5)`: asynchronous JSON preferences persistence via `gt:config.save_async`.
- **Derived Right-Pane Views**: `gt:markdown.Document` and Myers `gt:diff.Result` cache `(buffer_id, buffer_version)` and recompute only when the active buffer or its edit version changes, never on idle frames.

## Memory And Performance Decisions

- Each open `Buffer` owns one contiguous virtual memory slab (`os.memory_allocate`) holding its editable text (`512 KB`), saved disk snapshot (`512 KB`), `gt:undo` payload (`64 KB`), line-start offsets, and per-line `gt:syntax.Line_State` cache. Closing a tab frees its slab immediately.
- `Buffer` rebuilds `line_offsets`, `word_count`, and incremental `gt:syntax.Line_State` entries only on edit (`buffer_on_edited`), stopping syntax propagation once consecutive line states converge.
- `replace_all` runs from last match to first match inside one `gt:undo` transaction group using `gt:ui.TEXT_AREA_UNDO_REPLACE` metadata so a single `Ctrl+Z` inside `gt:ui.text_area` restores the entire document.

## Refused Alternatives

- **Per-frame diff or Markdown reparse**: rejected because reparsing on every frame scales with document size and violates the constant-work frame budget.
- **Synchronous disk I/O on the UI thread**: rejected; all tree walks, file loads, workspace searches, and atomic saves run through `gt:tasks`, with `pool_step_inline` used only in deterministic headless tests.
- **Embedding all 16 buffer slabs inline inside `Plume_App`**: rejected to keep startup memory proportional to open tabs rather than maximum tab capacity.
