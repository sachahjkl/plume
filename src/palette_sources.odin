package plume

// plume's own sources of the command palette: '@' a line and a column of the current document ("120", "120:5", ":120"),
// '/' the recent files, '#' a choice for the document (its language, its encoding, its line ending, its indentation:
// "language ", "encoding ", "ending ", "indent " start the query). The commands and the settings are the toolkit's
// sources (actions.odin). Each answers at once, from what the interface holds: no file is read.

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"
import i18n "gt:i18n"
import lucide "gt:lucide"
import syntax "gt:syntax"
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
	choose:     ui.Palette_Source,
	go_to_doc:  u32,
	go_to_rev:  u64,
	go_to_line: int,
	recent_for: u64,
	choose_for: u64,
	peek:       Go_To_Peek,
}

palette_sources_destroy :: proc(ps: ^Palette_Sources) {
	delete(ps.peek.orig_sels)
	ps.peek = {peek_line = -1}
}

palette_sources_add :: proc(app: ^App) {
	ps := &app.palette_state.sources
	ps.peek.peek_line = -1
	ps.go_to = {name = "line", title = i18n.later("Go to"), prefix = .Go_To, searches = true, enter = i18n.later("Go"), read = go_to_read, poll = go_to_poll, act = go_to_act, user = app}
	ps.recent = {name = "recent", title = i18n.later("Recent files"), prefix = .Paths, plain = true, enter = i18n.later("Open"), read = recent_read, poll = recent_poll, act = recent_act, user = app}
	ps.choose = {name = "choose", title = i18n.later("Document"), prefix = .Choose, searches = true, enter = i18n.later("Choose"), read = choose_read, poll = choose_poll, act = choose_act, mark = choose_mark, user = app}
	ui.palette_add(&app.palette, &ps.go_to)
	ui.palette_add(&app.palette, &ps.recent)
	ui.palette_add(&app.palette, &ps.choose)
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

// '#': each language, each encoding, each ending, each indentation, as "<kind> <value>" items.
@(private = "file")
choose_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	items := make([dynamic]ui.Palette_Item, al)
	append(&items, ui.palette_item_clone({id = "language plain", title = fmt.tprintf("language %s", i18n.tr("Plain text")), icon = lucide.CODE}, al))
	for l in syntax.LANGUAGES {
		if !l.highlight { continue }
		append(&items, ui.palette_item_clone({id = fmt.tprintf("language %s", l.label), title = fmt.tprintf("language %s", l.label), icon = lucide.CODE}, al))
	}
	for name, e in text.ENCODING_NAMES {
		append(&items, ui.palette_item_clone({id = fmt.tprintf("encoding %d", int(e)), title = fmt.tprintf("encoding %s", name), icon = lucide.BINARY}, al))
	}
	for name, e in text.ENDING_NAMES {
		append(&items, ui.palette_item_clone({id = fmt.tprintf("ending %d", int(e)), title = fmt.tprintf("ending %s", name), icon = lucide.CORNER_DOWN_LEFT}, al))
	}
	append(&items, ui.palette_item_clone({id = "indent spaces", title = fmt.tprintf("indent %s", i18n.tr("Convert to spaces")), icon = lucide.INDENT_INCREASE}, al))
	append(&items, ui.palette_item_clone({id = "indent tabs", title = fmt.tprintf("indent %s", i18n.tr("Convert to tabs")), icon = lucide.INDENT_INCREASE}, al))
	a.items = items[:]
	ui.palette_answer(q, &a)
}

@(private = "file")
choose_poll :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source) {
	app := (^App)(src.user)
	ps := &app.palette_state.sources
	if u64(app.current) != ps.choose_for { ps.choose_for = u64(app.current); src.version += 1 }
}

// The value the document has now is marked.
@(private = "file")
choose_mark :: proc(src: ^ui.Palette_Source, id: string) -> bool {
	app := (^App)(src.user)
	d := current_doc(app)
	if d == nil { return false }
	switch {
	case strings.has_prefix(id, "language "): return (d.has_language ? fmt.tprintf("language %s", d.language.label) : "language plain") == id
	case strings.has_prefix(id, "encoding "): return fmt.tprintf("encoding %d", int(d.encoding)) == id
	case strings.has_prefix(id, "ending "):   return fmt.tprintf("ending %d", int(d.ending)) == id
	}
	return false
}

@(private = "file")
choose_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	app := (^App)(src.user)
	d := current_doc(app)
	if d == nil { return }
	space := strings.index_byte(c.id, ' ')
	if space < 0 { return }
	kind, value := c.id[:space], c.id[space + 1:]
	switch kind {
	case "language":
		d.has_language = false
		if value != "plain" {
			for l in syntax.LANGUAGES { if l.label == value { d.language, d.has_language = l, true } }
		}
	case "encoding":
		if n, ok := strconv.parse_int(value); ok && n >= 0 && n <= int(max(text.Encoding)) { doc_set_encoding(app, d, text.Encoding(n)) }
	case "ending":
		if n, ok := strconv.parse_int(value); ok && n >= 0 && n <= int(max(text.Ending)) { doc_set_ending(app, d, text.Ending(n)) }
	case "indent":
		convert_indentation(app, d, value == "spaces")
	}
	focus_editor(app)
}
