package plume

// plume's own sources of the command palette: '@' a line and a column of the current document ("120", "120:5", ":120"),
// '/' the recent files and the open folder's files (the toolkit's file index: src/md/features/go-to-file.md). The commands and the settings are the toolkit's sources (actions.odin). Language, encoding,
// line ending and indentation use dedicated scoped picker menus (menus.odin). Each answers at once, from what the
// interface holds: no file is read.

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"
import i18n "gt:i18n"
import lucide "gt:lucide"
import "gt:ui"
import text "text"

// Live-peek state while Go to (Ctrl+G) is open: scrolls and highlights the target line behind the palette,
// restoring the previous scroll offset and selections if Escape is pressed.
Go_To_Peek :: struct {
	active:       bool,
	committed:    bool,
	doc_id:       u32,
	orig_sels:    [dynamic]Sel,
	orig_primary: int,
	orig_scroll:  [2]f32,
	peek_line:    int,   // -1: not peeking
	peek_col:     int,
}

Palette_Sources :: struct {
	go_to:      ui.Palette_Source,
	recent:     ui.Palette_Source,
	files:      ui.Palette_Files,   // the folder's files, its index opened and closed by the toolkit
	files_due:  bool,               // the folder changed: its index follows once the first frame is drawn
	go_to_doc:  u32,
	go_to_rev:  u64,
	go_to_line: int,
	recent_for: u64,
	peek:       Go_To_Peek,
}

palette_sources_destroy :: proc(ps: ^Palette_Sources) {
	delete(ps.peek.orig_sels)
	ps.peek = {peek_line = -1}
}

// After the palette: the source is registered on it until then. Closes the folder's index.
palette_files_destroy :: proc(ps: ^Palette_Sources) { ui.palette_files_destroy(&ps.files) }

// The folder's index follows app.folder, never before the first frame (src/md/features/opening.md): a folder restored by
// the session waits for it. Called at each step: nothing to do but a check while the folder does not change.
go_to_file_follow :: proc(app: ^App) {
	ps := &app.palette_state.sources
	if !ps.files_due || app.phases[.First_Frame] == 0 { return }
	ps.files_due = false
	// (a test writes nothing in the person's data folder, and its folder is gone at its end: no frecency, no watcher)
	frecency := app.headless ? "" : ui.palette_files_frecency_dir()
	ui.palette_files_root(&ps.files, &app.main.state, app.folder, {frecency_dir = frecency, watch = !app.headless, wait_ms = app.headless ? GO_TO_FILE_TEST_WAIT_MS : 0})
}

// (headless, the first scan ends on the chore before the index comes: a test's first search finds the whole folder)
GO_TO_FILE_TEST_WAIT_MS :: 5_000

// A file of the folder chosen: noted (it ranks higher next time), then opened, or its tab shown.
go_to_file_chosen :: proc(app: ^App, path: string) {
	ps := &app.palette_state.sources
	if !app.headless { ui.palette_files_opened(&app.main.state, ps.files.index, path) }
	open_request(app, {path = path})
}

palette_sources_add :: proc(app: ^App) {
	ps := &app.palette_state.sources
	ps.peek.peek_line = -1
	ps.go_to = {name = "line", title = i18n.later("Go to"), prefix = .Go_To, searches = true, enter = i18n.later("Go"), read = go_to_read, poll = go_to_poll, act = go_to_act, user = app}
	ps.recent = {name = "recent", title = i18n.later("Recent files"), prefix = .Paths, plain = true, enter = i18n.later("Open"), read = recent_read, poll = recent_poll, act = recent_act, user = app}
	ui.palette_add(&app.palette, &ps.go_to)
	ui.palette_add(&app.palette, &ps.recent)
	ui.palette_files_add(&app.palette, &ps.files, {title = i18n.later("Files of the folder"), enter = i18n.later("Open")})
}

// The palette opened on a source, with words already typed after its prefix.
palette_open_on :: proc(app: ^App, prefix: ui.Palette_Prefix, typed := "") {
	ui.palette_open(&app.palette, fmt.tprintf("%c%s", ui.palette_prefix_char(prefix), typed))
}

// "120", "120:5", ":120:5": a line and a column, from 1 (0: none).
parse_line_col :: proc(q: string) -> (line, col: int, ok: bool) {
	s := strings.trim_space(q)
	s = strings.trim_prefix(s, ":")
	parts := strings.split(s, ":", context.temp_allocator)
	if len(parts) == 0 || len(parts) > 2 { return }
	line, ok = strconv.parse_int(strings.trim_space(parts[0]))
	if !ok || line <= 0 { return 0, 0, false }
	if len(parts) == 2 {
		c, cok := strconv.parse_int(strings.trim_space(parts[1]))
		if !cok || c <= 0 { return 0, 0, false }
		col = c
	}
	return
}

@(private = "file")
go_to_preview :: proc(l: string, al: runtime.Allocator) -> string {
	s := strings.trim_space(l)
	if len(s) <= 100 { return strings.clone(s, al) }
	cut := 100
	for cut > 0 && (s[cut] & 0xc0) == 0x80 { cut -= 1 }
	return fmt.aprintf("%s…", s[:cut], allocator = al)
}

@(private = "file")
go_to_poll :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source) {
	app := (^App)(src.user)
	ps := &app.palette_state.sources
	d := current_doc(app)
	doc_id := d != nil ? d.id : 0
	rev := d != nil ? d.revision : 0
	cur_line := d != nil && d.version != nil ? doc_primary(d).head.line : -1
	if doc_id != ps.go_to_doc || rev != ps.go_to_rev || cur_line != ps.go_to_line {
		ps.go_to_doc, ps.go_to_rev, ps.go_to_line = doc_id, rev, cur_line
		src.version += 1
	}
}

@(private = "file")
go_to_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	app := (^App)(src.user)
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	items := make([dynamic]ui.Palette_Item, al)
	d := current_doc(app)
	if d != nil && d.version != nil {
		n := text.line_count(d.version)
		cur := doc_primary(d).head
		cur_line := cur.line + 1
		cur_col := text.cells_at(text.line(d.version, cur.line), cur.col, d_tab(app, d)) + 1
		trimmed := strings.trim_space(q.query)
		if trimmed == "" {
			append(&items, ui.Palette_Item{
				id     = fmt.aprintf("%d:%d", cur_line, cur.col + 1, allocator = al),
				title  = fmt.aprintf(i18n.tr("Type a line number (1..%d) or line:column (e.g. 42:10)"), n, allocator = al),
				detail = fmt.aprintf(i18n.tr("Current: line %d, col %d"), cur_line, cur_col, allocator = al),
				icon   = lucide.HASH,
			})
			if n > 1 {
				append(&items, ui.Palette_Item{
					id     = "1:1",
					title  = strings.clone(i18n.tr("First line (1)"), al),
					detail = go_to_preview(text.line(d.version, 0), al),
					icon   = lucide.ARROW_UP,
				})
				append(&items, ui.Palette_Item{
					id     = fmt.aprintf("%d:1", n, allocator = al),
					title  = fmt.aprintf(i18n.tr("Last line (%d)"), n, allocator = al),
					detail = go_to_preview(text.line(d.version, n - 1), al),
					icon   = lucide.ARROW_DOWN,
				})
			}
		} else if line, col, ok := parse_line_col(trimmed); ok {
			line = clamp(line, 1, n)
			title := col > 0 ? fmt.aprintf(i18n.tr("Go to line %d, column %d"), line, col, allocator = al) : fmt.aprintf(i18n.tr("Go to line %d"), line, allocator = al)
			append(&items, ui.Palette_Item{
				id     = fmt.aprintf("%d:%d", line, max(col, 1), allocator = al),
				title  = title,
				detail = go_to_preview(text.line(d.version, line - 1), al),
				icon   = lucide.HASH,
			})
		} else {
			append(&items, ui.Palette_Item{
				id       = "",
				title    = fmt.aprintf(i18n.tr("Type a line number (1..%d) or line:column (e.g. 42:10)"), n, allocator = al),
				icon     = lucide.HASH,
				disabled = true,
			})
		}
	}
	a.items = items[:]
	ui.palette_answer(q, &a)
}

@(private = "file")
go_to_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	app := (^App)(src.user)
	peek := &app.palette_state.sources.peek
	d := current_doc(app)
	line, col, ok := parse_line_col(c.id)
	if d == nil || !ok { return }
	peek.committed = true
	peek.active = false
	peek.peek_line = -1
	doc_caret(d, {line - 1, max(col - 1, 0)})
	d.go_to = text.Pos{line - 1, max(col - 1, 0)}
	d.center = true
	focus_editor(app)
}

// Restores the editor position if a Go to live-peek was cancelled (Escape or switching palette mode).
@(private = "file")
go_to_peek_restore :: proc(app: ^App) {
	peek := &app.palette_state.sources.peek
	if !peek.active { return }
	if !peek.committed {
		if d := doc_by_id(app, peek.doc_id); d != nil && d.version != nil {
			context.allocator = runtime.heap_allocator()
			clear(&d.sels)
			for s in peek.orig_sels {
				append(&d.sels, Sel{anchor = text.clamp_pos(d.version, s.anchor), head = text.clamp_pos(d.version, s.head), cells = s.cells})
			}
			if len(d.sels) == 0 { append(&d.sels, Sel{cells = -1}) }
			d.primary = clamp(peek.orig_primary, 0, len(d.sels) - 1)
			d.go_to = nil
			d.center = false
			d.scroll = peek.orig_scroll
			if sb := ui.box_from_key(ui.Key(d.view.box_key)); sb != nil {
				sb.view_off = peek.orig_scroll
				sb.view_target = peek.orig_scroll
			}
		}
	}
	peek.active = false
	peek.committed = false
	peek.peek_line = -1
}

// Called each build from actions_build: live-peeks the selected Go to line behind the palette,
// and restores the original scroll/caret if the palette is dismissed without committing.
go_to_peek_follow :: proc(app: ^App) {
	ps := &app.palette_state.sources
	peek := &ps.peek
	if !ui.palette_is_open(&app.palette) {
		if peek.active { go_to_peek_restore(app) }
		return
	}
	src, id, ok := ui.palette_selected(&app.palette)
	if !ok || src != &ps.go_to {
		if peek.active && app.palette.prefix != .Go_To { go_to_peek_restore(app) }
		return
	}
	line, col, parsed := parse_line_col(id)
	d := current_doc(app)
	if !parsed || d == nil || d.version == nil { return }
	if !peek.active || peek.doc_id != d.id {
		context.allocator = runtime.heap_allocator()
		clear(&peek.orig_sels)
		append(&peek.orig_sels, ..d.sels[:])
		peek.orig_primary = d.primary
		peek.doc_id = d.id
		peek.active = true
		peek.committed = false
		peek.peek_line = -1
		if sb := ui.box_from_key(ui.Key(d.view.box_key)); sb != nil {
			peek.orig_scroll = sb.view_off
		} else {
			peek.orig_scroll = d.scroll
		}
	}
	target_line := clamp(line - 1, 0, text.line_count(d.version) - 1)
	target_col := max(col - 1, 0)
	orig_line := len(peek.orig_sels) > 0 ? peek.orig_sels[clamp(peek.orig_primary, 0, len(peek.orig_sels) - 1)].head.line : 0
	// Avoid jumping the viewport before the user types a query or selects a different line.
	if app.palette.query == "" && target_line == orig_line {
		peek.peek_line = -1
		return
	}
	if peek.peek_line != target_line || peek.peek_col != target_col {
		peek.peek_line = target_line
		peek.peek_col = target_col
		d.go_to = text.Pos{target_line, target_col}
		d.center = true
	}
}

@(private = "file")
recent_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	app := (^App)(src.user)
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	items := make([dynamic]ui.Palette_Item, al)
	for path in app.memory.recent {
		name, folder := recent_label(path)
		append(&items, ui.palette_item_clone({id = path, title = name, detail = folder, icon = lucide.FILE_TEXT}, al))
	}
	a.items = items[:]
	ui.palette_answer(q, &a)
}

@(private = "file")
recent_poll :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source) {
	app := (^App)(src.user)
	ps := &app.palette_state.sources
	if app.memory.version != ps.recent_for { ps.recent_for = app.memory.version; src.version += 1 }
}

@(private = "file")
recent_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	open_request((^App)(src.user), {path = c.id})
}


