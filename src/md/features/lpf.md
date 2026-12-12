# LPF: language intelligence

Plume integrates LPF (`../lpf/src`, collection `lpf`) for live diagnostics, completions, rich clickable hover cards, and go-to-definition (`src/lpf.fm`, `src/lpf_ui.fm`, `src/debug_panel.fm`).

Formula and Lex expose LPF as a CLI subcommand. Pass the shared memory descriptor and size with
`lpf --descriptor N --size N`. Standalone providers accept their own flags directly.

## Threading and opening budget

- **Lazy startup:** LPF never starts before the first frame (`app_after_first_frame` starts it lazily so the opening budget is unchanged; headless tests opt in via `lpf_start`).
- **Dedicated worker:** all shared-memory setup (`memfd`), provider child spawning (`transport.Supervisor`), ring pushes/pops, and crash recovery run on a dedicated background worker thread. The UI thread only retains an immutable `^text.Version` and enqueues a command.
- **UI delivery:** diagnostics, hover cards, definition jumps, completion lists, and telemetry snapshots arrive on the UI thread via `ui.post`, dropping any frame older than `d.revision`.

## Byte offsets

`plume_text.Version` keeps `first_byte: []int` alongside `first_line: []int` (`src/text/version.fm`). `text.pos_to_byte` and `text.byte_to_pos` convert between Plume's `(line, col)` places and LPF's UTF-8 byte offsets in O(log blocks).

## UI surfaces

- **Diagnostics:** LPF diagnostics map into `Doc.hints` with `recipe = "LPF"` so they reuse Plume's existing wavy underlines, margin dots, inline messages, and tooltips without clobbering recipe-run hints.
- **Rich hover card:** hovering a word (or running `Show_Hover`) opens an interactive `ui.popover` with symbol kind, syntax-highlighted signature in `Paper Mono`, full multi-line doc comments, and clickable **Go to definition** and **Copy signature** buttons.
- **Completions:** typing an identifier of 2+ characters (or `Ctrl+Space`) opens a caret-anchored `ui.popover` navigated by `Up`/`Down`/`Tab`/`Return`/`Escape` or pointer click.
- **Go to definition:** `F12`, `Ctrl+Click`, or clicking **Go to definition** inside the hover card jumps directly to the declaration.
- **Debug panel (`LPF`):** `PANEL_LPF` in the debug window (`Ctrl+Alt+Shift+D`, or clicking the status bar LPF badge) shows live provider state, PID, restarts, `memfd` size, `Ring_A`/`Ring_B` cursor bars, microsecond latency plots, wire log, and a **Kill provider (SIGKILL)** button for live resilience testing.

## Crash isolation and recovery

If the out-of-process provider dies (`SIGKILL`, `SIGSEGV`) or corrupts shared memory, the supervisor's waiter detects death immediately, kills any corrupt child, respawns a fresh provider over a new `memfd`, and resyncs every open document from the worker's retained `^text.Version` snapshots without interrupting typing.
