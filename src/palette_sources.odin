package plume

// plume's own sources of the command palette: '@' a line and a column of the current document ("120", "120:5", ":120"),
// '/' the recent files, '#' a choice for the document (its language, its encoding, its line ending, its indentation:
// "language ", "encoding ", "ending ", "indent " start the query). The commands and the settings are the toolkit's
// sources (actions.odin). Each answers at once, from what the interface holds: no file is read.

import "core:fmt"
import "core:strconv"
import "core:strings"
import i18n "gt:i18n"
import lucide "gt:lucide"
import syntax "gt:syntax"
import "gt:ui"
import text "text"

Palette_Sources :: struct {
	go_to:      ui.Palette_Source,
	recent:     ui.Palette_Source,
	choose:     ui.Palette_Source,
	recent_for: u64,
	choose_for: u64,
}

palette_sources_add :: proc(app: ^App) {
	ps := &app.palette_state.sources
	ps.go_to = {name = "line", title = i18n.later("Go to"), prefix = .Go_To, enter = i18n.later("Go"), read = go_to_read, act = go_to_act, user = app}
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
go_to_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	app := (^App)(src.user)
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	items := make([dynamic]ui.Palette_Item, al)
	d := current_doc(app)
	if d != nil && d.version != nil {
		n := text.line_count(d.version)
		if line, col, ok := parse_line_col(q.query); ok {
			line = min(line, n)
			title := col > 0 ? fmt.aprintf(i18n.tr("Line %d, column %d"), line, col, allocator = al) : fmt.aprintf(i18n.tr("Line %d"), line, allocator = al)
			append(&items, ui.Palette_Item{id = fmt.aprintf("%d:%d", line, max(col, 1), allocator = al), title = title, detail = strings.clone(text.line(d.version, line - 1)[:min(len(text.line(d.version, line - 1)), 120)], al), icon = lucide.HASH})
		} else {
			append(&items, ui.Palette_Item{id = "", title = fmt.aprintf(i18n.tr("A line from 1 to %d, and a column: 120:5"), n, allocator = al), icon = lucide.HASH})
		}
	}
	a.items = items[:]
	ui.palette_answer(q, &a)
}

@(private = "file")
go_to_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	app := (^App)(src.user)
	d := current_doc(app)
	line, col, ok := parse_line_col(c.id)
	if d == nil || !ok { return }
	doc_caret(d, {line - 1, max(col - 1, 0)})
	d.go_to = text.Pos{line - 1, max(col - 1, 0)}
	d.center = true
	focus_editor(app)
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
