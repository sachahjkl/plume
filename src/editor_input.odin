package plume

// The keyboard and the pointer in the text: typing, the moves, the selections (several at once, a column), the
// clipboard. Each acts on every selection; the selections that meet become one (sels_normalize). What the command table
// names (actions.odin) is run there; this file reads the keys a text field reads.

import "base:runtime"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "gt:platform"
import "gt:ui"
import text "text"

// Two presses this close in time and place make a double, then a triple click.
CLICK_MS :: 450

editor_input :: proc(app: ^App, d: ^Doc, c: ^ui.Box, sb: ^ui.Box, e: ^Editor_Draw) {
	sig := ui.signal(c)
	pointer_input(app, d, c, sb, sig)
	if ui.focus_key() != c.key { return }
	if d.version == nil { return }
	before_rev := d.revision
	before_sels := sels_key(d)
	keys_typing(app, d)
	keys_deleting(app, d)
	keys_moves(app, d, sb)
	keys_clipboard(app, d, c)
	if d.revision != before_rev || sels_key(d) != before_sels {
		d.view.blink_from = ui.now_ms()
		app.follow_caret = true
		if d.revision != before_rev { doc_changed(app, d) }
	}
}

// A summary of the selections: a change of it is a move.
@(private = "file")
sels_key :: proc(d: ^Doc) -> u64 {
	h: u64 = u64(len(d.sels))
	for s in d.sels {
		h = h * 1099511628211 ~ u64(s.head.line) * 31 ~ u64(s.head.col) ~ u64(s.anchor.line) << 20 ~ u64(s.anchor.col) << 40
	}
	return h
}

////////////////////////////////
// The pointer

@(private = "file")
pointer_input :: proc(app: ^App, d: ^Doc, c: ^ui.Box, sb: ^ui.Box, sig: ui.Signal) {
	v := &d.view
	if d.version == nil { return }
	if sig.right_clicked { text_menu_open(app, d); return }
	if sig.pressed && !sig.pointer_pressed { return }   // (Enter or a reader: nothing to place)
	if sig.pressed {
		ui.set_focus(c.key)
		v.blink_from = ui.now_ms()
		p, _ := place_at(d, sig.mouse)
		now := ui.now_ms()
		clicks := 1
		if now - app.click_ms < CLICK_MS && abs(app.click_at.x - sig.mouse.x) < 6 && abs(app.click_at.y - sig.mouse.y) < 6 { clicks = app.clicks + 1 }
		app.click_ms, app.click_at, app.clicks = now, sig.mouse, clicks
		doc_break_group(d)
		switch {
		case .Alt in sig.mods && .Shift in sig.mods:
			v.drag = .Column
			app.column_from = p
			column_select(d, p, p, sig.mouse.x)
		case .Alt in sig.mods:
			append(&d.sels, Sel{anchor = p, head = p, cells = -1})
			d.primary = len(d.sels) - 1
			sels_normalize(d)
			v.drag = .Text
		case .Shift in sig.mods:
			s := &d.sels[d.primary]
			s.head, s.cells = p, -1
			v.drag = .Text
		case clicks >= 3:
			select_lines(d, p.line, p.line, {})
			v.drag = .Line
		case d.results && (clicks == 2 || sig.mods == {.Ctrl}):
			doc_caret(d, p)
			v.drag = .None
			results_go(app, d, p.line)
		case clicks == 2:
			lo, hi := word_at(text.line(d.version, p.line), p.col)
			clear(&d.sels)
			append(&d.sels, Sel{anchor = {p.line, lo}, head = {p.line, hi}, cells = -1})
			d.primary = 0
			v.drag = .Word
		case:
			doc_caret(d, p)
			v.drag = .Text
		}
		return
	}
	if sig.dragging && v.drag != .None {
		// (past the view's edge the view follows the pointer)
		m := sig.mouse
		p, _ := place_at(d, m)
		switch v.drag {
		case .None:
		case .Text:
			d.sels[d.primary].head = p
		case .Word:
			s := &d.sels[d.primary]
			lo, hi := word_at(text.line(d.version, p.line), p.col)
			if text.pos_less(p, s.anchor) { s.head = {p.line, lo} } else { s.head = {p.line, hi} }
		case .Line:
			s := d.sels[d.primary]
			first := s.anchor.line
			if text.pos_less(s.head, s.anchor) { first = max(s.anchor.line - 1, 0) }
			select_lines(d, first, p.line, {})
		case .Column:
			column_select(d, app.column_from, p, m.x)
		}
		if v.drag != .Column { sels_normalize(d) }
		edge := ui.mouse_pos()
		if edge.y < sb.rect.min.y || edge.y > sb.rect.max.y || edge.x < sb.rect.min.x || edge.x > sb.rect.max.x { app.follow_caret = true }
		ui.wake_within(&app.main.state, 16)
	}
	if sig.released { v.drag = .None }
}

// A selection on each line from "from" to "to", between the columns of the two points (a column selection).
@(private = "file")
column_select :: proc(d: ^Doc, from, to: text.Pos, x: f32) {
	v := &d.view
	l0 := text.line(d.version, from.line)
	c0 := text.cells_at(l0, from.col, v.tab)
	c1 := max(int((x - v.pad) / v.cell + 0.5), 0)
	clear(&d.sels)
	// (in the text's order whichever way the drag goes: the view finds a line's selections by a binary search)
	first, last := min(from.line, to.line), max(from.line, to.line)
	for line in first ..= last {
		l := text.line(d.version, line)
		a, _ := text.col_at_cells(l, c0, v.tab)
		b, _ := text.col_at_cells(l, c1, v.tab)
		append(&d.sels, Sel{anchor = {line, a}, head = {line, b}, cells = c1})
	}
	d.primary = to.line - first
}

// Whole lines selected, from the start of the first to the start of the line after the last.
select_lines :: proc(d: ^Doc, first, last: int, mods: platform.Modifiers) {
	n := text.line_count(d.version)
	a, b := min(first, last), max(first, last)
	start := text.Pos{a, 0}
	end := b + 1 < n ? text.Pos{b + 1, 0} : text.Pos{b, len(text.line(d.version, b))}
	if .Shift in mods && len(d.sels) > 0 {
		s := &d.sels[d.primary]
		s.head = end
		return
	}
	clear(&d.sels)
	if last < first { append(&d.sels, Sel{anchor = end, head = start, cells = -1}) } else { append(&d.sels, Sel{anchor = start, head = end, cells = -1}) }
	d.primary = 0
}

// The word around a byte of a line (letters, digits and '_'; else the run of the same kind of character).
word_at :: proc(l: string, col: int) -> (lo, hi: int) {
	if len(l) == 0 { return 0, 0 }
	c := min(col, len(l) - 1)
	r, _ := utf8.decode_rune_in_string(l[c:])
	kind := char_kind(r)
	lo, hi = c, c
	for lo > 0 {
		pr, size := utf8.decode_last_rune_in_string(l[:lo])
		if char_kind(pr) != kind { break }
		lo -= size
	}
	for hi < len(l) {
		nr, size := utf8.decode_rune_in_string(l[hi:])
		if char_kind(nr) != kind { break }
		hi += size
	}
	return
}

@(private = "file")
char_kind :: proc(r: rune) -> int {
	switch {
	case text.is_word(r):        return 0
	case r == ' ' || r == '\t':  return 1
	}
	return 2
}

////////////////////////////////
// Typing

@(private = "file")
keys_typing :: proc(app: ^App, d: ^Doc) {
	st := &app.main.state
	if len(st.typed) > 0 && .Ctrl not_in st.typed_mods && .Alt not_in st.typed_mods {
		b := strings.builder_make(context.temp_allocator)
		for r in st.typed { if r >= ' ' && r != 0x7f { strings.write_rune(&b, r) } }
		clear(&st.typed)
		if s := strings.to_string(b); s != "" { insert_text(app, d, s, .Insert) }
	}
	if d.results {
		if ui.key_press(.Return) { results_go(app, d, doc_primary(d).head.line) }
		return
	}
	if ui.key_press(.Return) || ui.key_press(.Return, {.Shift}) { newline(app, d) }
	if ui.key_press(.Tab) { tab_key(app, d, false) }
	if ui.key_press(.Tab, {.Shift}) { tab_key(app, d, true) }
}

// The same text over every selection.
insert_text :: proc(app: ^App, d: ^Doc, s: string, kind: Edit_Kind) {
	edits := make([]text.Edit, len(d.sels), context.temp_allocator)
	for x, i in d.sels { edits[i] = {sel_lo(x), sel_hi(x), s} }
	doc_apply(d, edits, kind)
}

// A line break that keeps the line's indentation, one step deeper after an opening bracket or a colon.
@(private = "file")
newline :: proc(app: ^App, d: ^Doc) {
	edits := make([]text.Edit, len(d.sels), context.temp_allocator)
	for x, i in d.sels {
		lo := sel_lo(x)
		l := text.line(d.version, lo.line)
		_, bytes := text.indent_of(l, d.view.tab)
		indent := l[:min(bytes, lo.col)]
		before := strings.trim_right_space(l[:lo.col])
		extra := ""
		if len(before) > 0 && strings.index_byte("{([:", before[len(before) - 1]) >= 0 { extra = indent_unit(app, d) }
		edits[i] = {lo, sel_hi(x), strings.concatenate({"\n", indent, extra}, context.temp_allocator)}
	}
	doc_apply(d, edits, .Other)
}

// One step of indentation: a tab, or spaces to the tab's width.
indent_unit :: proc(app: ^App, d: ^Doc) -> string {
	if !doc_uses_spaces(app, d) { return "\t" }
	return strings.repeat(" ", d_tab(app, d), context.temp_allocator)
}

// Tab: a selection over lines indents them (Shift: outdents); else an indentation step at the caret.
@(private = "file")
tab_key :: proc(app: ^App, d: ^Doc, back: bool) {
	multi := false
	for s in d.sels { if sel_lo(s).line != sel_hi(s).line { multi = true } }
	if back || multi { indent_lines(app, d, back); return }
	edits := make([]text.Edit, len(d.sels), context.temp_allocator)
	for x, i in d.sels {
		lo := sel_lo(x)
		unit := indent_unit(app, d)
		if unit != "\t" {
			cells := text.cells_at(text.line(d.version, lo.line), lo.col, d.view.tab)
			tab := d_tab(app, d)
			unit = strings.repeat(" ", tab - cells % tab, context.temp_allocator)
		}
		edits[i] = {lo, sel_hi(x), unit}
	}
	doc_apply(d, edits, .Insert)
}

// Each line of the selections indented a step (or outdented), the selections kept over the same text.
indent_lines :: proc(app: ^App, d: ^Doc, back: bool) {
	lines := selected_lines(d)
	if len(lines) == 0 { return }
	unit := indent_unit(app, d)
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for line in lines {
		l := text.line(d.version, line)
		if back {
			n := 0
			if len(l) > 0 && l[0] == '\t' { n = 1 } else { for n < len(l) && n < d_tab(app, d) && l[n] == ' ' { n += 1 } }
			if n > 0 { append(&edits, text.Edit{{line, 0}, {line, n}, ""}) }
		} else if !text.blank(l) {
			append(&edits, text.Edit{{line, 0}, {line, 0}, unit})
		}
	}
	keep := make([]Sel, len(d.sels), context.temp_allocator)
	copy(keep, d.sels[:])
	if !doc_apply(d, edits[:], .Other) { return }
	// the selections back over their lines, moved by what was put or taken at their starts
	clear(&d.sels)
	for s in keep {
		shift :: proc(d: ^Doc, p: text.Pos, edits: []text.Edit) -> text.Pos {
			q := p
			for e in edits {
				if e.from.line != p.line { continue }
				if e.text != "" { q.col += len(e.text) } else { q.col = max(q.col - (e.to.col - e.from.col), 0) }
			}
			return text.clamp_pos(d.version, q)
		}
		append(&d.sels, Sel{anchor = shift(d, s.anchor, edits[:]), head = shift(d, s.head, edits[:]), cells = -1})
	}
	sels_normalize(d)
}

// The lines the selections touch, once each, in order (a selection that ends at a line's start leaves that line out).
selected_lines :: proc(d: ^Doc) -> []int {
	out := make([dynamic]int, context.temp_allocator)
	for s in d.sels {
		lo, hi := sel_lo(s), sel_hi(s)
		last := hi.line
		if hi.col == 0 && hi.line > lo.line { last -= 1 }
		for l in lo.line ..= last {
			if len(out) > 0 && out[len(out) - 1] >= l { continue }
			append(&out, l)
		}
	}
	return out[:]
}

////////////////////////////////
// Deleting

@(private = "file")
keys_deleting :: proc(app: ^App, d: ^Doc) {
	back := ui.key_press(.Backspace) || ui.key_press(.Backspace, {.Shift})
	fwd := ui.key_press(.Delete)
	back_word := ui.key_press(.Backspace, {.Ctrl})
	fwd_word := ui.key_press(.Delete, {.Ctrl})
	if !(back || fwd || back_word || fwd_word) { return }
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for s in d.sels {
		if !sel_empty(s) { append(&edits, text.Edit{sel_lo(s), sel_hi(s), ""}); continue }
		h := s.head
		to: text.Pos
		switch {
		case back:      to = back_target(app, d, h)
		case fwd:       to = step_right(d, h)
		case back_word: to = word_left(d, h)
		case fwd_word:  to = word_right(d, h)
		}
		if to != h { append(&edits, text.Edit{text.pos_min(h, to), text.pos_max(h, to), ""}) }
	}
	edits_unique(&edits)
	doc_apply(d, edits[:], .Delete)
}

// Where Backspace deletes to: in the leading spaces of an indentation by spaces, the step before; else a character.
@(private = "file")
back_target :: proc(app: ^App, d: ^Doc, h: text.Pos) -> text.Pos {
	l := text.line(d.version, h.line)
	_, bytes := text.indent_of(l, d.view.tab)
	if h.col > 0 && h.col <= bytes && doc_uses_spaces(app, d) && l[h.col - 1] == ' ' {
		cells := text.cells_at(l, h.col, d.view.tab)
		tab := d_tab(app, d)
		target := ((cells - 1) / tab) * tab
		col := h.col
		for col > 0 && l[col - 1] == ' ' && text.cells_at(l, col, d.view.tab) > target { col -= 1 }
		return {h.line, col}
	}
	return step_left(d, h)
}

// Edits that overlap or start at the same place made one (two carets side by side deleting the same character). In the
// text's order, each compared with the last one kept: a pass, whatever the carets.
@(private = "file")
edits_unique :: proc(edits: ^[dynamic]text.Edit) {
	slice.stable_sort_by(edits[:], proc(a, b: text.Edit) -> bool { return text.pos_less(a.from, b.from) })
	out := 0
	for i in 0 ..< len(edits) {
		b := edits[i]
		if out > 0 {
			a := edits[out - 1]
			if a.from == b.from || text.pos_less(b.from, a.to) { continue }
		}
		edits[out] = b
		out += 1
	}
	resize(edits, out)
}

////////////////////////////////
// Moves

step_left :: proc(d: ^Doc, p: text.Pos) -> text.Pos {
	if p.col > 0 {
		l := text.line(d.version, p.line)
		_, size := utf8.decode_last_rune_in_string(l[:p.col])
		return {p.line, p.col - size}
	}
	if p.line > 0 { return {p.line - 1, len(text.line(d.version, p.line - 1))} }
	return p
}

step_right :: proc(d: ^Doc, p: text.Pos) -> text.Pos {
	l := text.line(d.version, p.line)
	if p.col < len(l) {
		_, size := utf8.decode_rune_in_string(l[p.col:])
		return {p.line, p.col + size}
	}
	if p.line + 1 < text.line_count(d.version) { return {p.line + 1, 0} }
	return p
}

word_left :: proc(d: ^Doc, p: text.Pos) -> text.Pos {
	if p.col == 0 { return step_left(d, p) }
	l := text.line(d.version, p.line)
	col := p.col
	for col > 0 { r, size := utf8.decode_last_rune_in_string(l[:col]); if r != ' ' && r != '\t' { break }; col -= size }
	if col == 0 { return {p.line, 0} }
	lo, _ := word_at(l, col - 1)
	return {p.line, lo}
}

word_right :: proc(d: ^Doc, p: text.Pos) -> text.Pos {
	l := text.line(d.version, p.line)
	if p.col >= len(l) { return step_right(d, p) }
	col := p.col
	for col < len(l) && (l[col] == ' ' || l[col] == '\t') { col += 1 }
	if col >= len(l) { return {p.line, col} }
	_, hi := word_at(l, col)
	return {p.line, hi}
}

// A row up or down (n rows), the column kept in cells.
@(private = "file")
step_rows :: proc(d: ^Doc, s: ^Sel, n: int) -> text.Pos {
	v := &d.view
	row, x := caret_place(d, s.head)
	if s.cells < 0 { s.cells = int((x - v.pad) / max(v.cell, 1) + 0.5) }
	target := row + n
	if target < 0 { return {0, 0} }
	if target >= v.visible { return text.end_pos(d.version) }
	p, _ := place_at(d, {v.pad + f32(s.cells) * v.cell, v.pad + (f32(target) + 0.5) * v.line_h})
	return p
}

@(private = "file")
keys_moves :: proc(app: ^App, d: ^Doc, sb: ^ui.Box) {
	v := &d.view
	page := max(int(sb.size.y / max(v.line_h, 1)) - 1, 1)
	Move :: enum { None, Left, Right, Up, Down, Page_Up, Page_Down, Home, End, Word_Left, Word_Right, Doc_Start, Doc_End }
	shift := platform.Modifiers{.Shift}
	for extend in ([2]bool{false, true}) {
		mods := extend ? shift : platform.Modifiers{}
		cmods := extend ? platform.Modifiers{.Ctrl, .Shift} : platform.Modifiers{.Ctrl}
		mv := Move.None
		switch {
		case ui.key_press(.Left, mods):       mv = .Left
		case ui.key_press(.Right, mods):      mv = .Right
		case ui.key_press(.Up, mods):         mv = .Up
		case ui.key_press(.Down, mods):       mv = .Down
		case ui.key_press(.Page_Up, mods):    mv = .Page_Up
		case ui.key_press(.Page_Down, mods):  mv = .Page_Down
		case ui.key_press(.Home, mods):       mv = .Home
		case ui.key_press(.End, mods):        mv = .End
		case ui.key_press(.Left, cmods):      mv = .Word_Left
		case ui.key_press(.Right, cmods):     mv = .Word_Right
		case ui.key_press(.Home, cmods):      mv = .Doc_Start
		case ui.key_press(.End, cmods):       mv = .Doc_End
		}
		if mv == .None { continue }
		doc_break_group(d)
		for &s in d.sels {
			h := s.head
			keep_cells := false
			// (a move without Shift from a selection goes to its side)
			if !extend && !sel_empty(s) && (mv == .Left || mv == .Right) {
				h = mv == .Left ? sel_lo(s) : sel_hi(s)
				s.anchor, s.head, s.cells = h, h, -1
				continue
			}
			switch mv {
			case .None:
			case .Left:       h = step_left(d, h)
			case .Right:      h = step_right(d, h)
			case .Up:         h = step_rows(d, &s, -1); keep_cells = true
			case .Down:       h = step_rows(d, &s, 1); keep_cells = true
			case .Page_Up:    h = step_rows(d, &s, -page); keep_cells = true
			case .Page_Down:  h = step_rows(d, &s, page); keep_cells = true
			case .Home:       h = home_of(d, h)
			case .End:        h = end_of(d, h)
			case .Word_Left:  h = word_left(d, h)
			case .Word_Right: h = word_right(d, h)
			case .Doc_Start:  h = {0, 0}
			case .Doc_End:    h = text.end_pos(d.version)
			}
			s.head = h
			if !keep_cells { s.cells = -1 }
			if !extend { s.anchor = h }
		}
		if mv == .Page_Up || mv == .Page_Down {
			dy := f32(page) * v.line_h * (mv == .Page_Up ? -1 : 1)
			sb.view_target.y = max(sb.view_target.y + dy, 0)
		}
		sels_normalize(d)
	}
	// carets added above and below (Ctrl+Alt+Up, Ctrl+Alt+Down)
	for dir in ([2]int{-1, 1}) {
		if !ui.key_press(dir < 0 ? .Up : .Down, {.Ctrl, .Alt}) { continue }
		edge := d.sels[dir < 0 ? 0 : len(d.sels) - 1]
		p := step_rows(d, &edge, dir)
		if p.line != edge.head.line {
			append(&d.sels, Sel{anchor = p, head = p, cells = edge.cells})
			sels_normalize(d)
			for s, i in d.sels { if s.head == p { d.primary = i } }
		}
	}
	if ui.key_press(.Escape) {
		if len(d.sels) > 1 {
			p := doc_primary(d)
			clear(&d.sels)
			append(&d.sels, p)
			d.primary = 0
		} else if len(d.sels) == 1 && !sel_empty(d.sels[0]) {
			d.sels[0].anchor = d.sels[0].head
		}
	}
	if ui.key_press(.A, {.Ctrl}) {
		clear(&d.sels)
		append(&d.sels, Sel{anchor = {0, 0}, head = text.end_pos(d.version), cells = -1})
		d.primary = 0
	}
}

// Home: the first character that is not blank, then the line's start (on a wrapped row: the row's start first).
@(private = "file")
home_of :: proc(d: ^Doc, h: text.Pos) -> text.Pos {
	l := text.line(d.version, h.line)
	if d.view.wrap > 0 {
		starts := row_starts(d, l)
		for i := len(starts) - 1; i > 0; i -= 1 {
			if h.col > starts[i] { return {h.line, starts[i]} }
			if h.col == starts[i] { break }
		}
	}
	_, first := text.indent_of(l, d.view.tab)
	if h.col == first { return {h.line, 0} }
	return {h.line, first}
}

@(private = "file")
end_of :: proc(d: ^Doc, h: text.Pos) -> text.Pos {
	l := text.line(d.version, h.line)
	if d.view.wrap > 0 {
		starts := row_starts(d, l)
		for i in 1 ..< len(starts) {
			if h.col < starts[i] - 1 { return {h.line, starts[i] - 1} }
		}
	}
	return {h.line, len(l)}
}

////////////////////////////////
// The clipboard

@(private = "file")
keys_clipboard :: proc(app: ^App, d: ^Doc, c: ^ui.Box) {
	if ui.key_press(.C, {.Ctrl}) || ui.key_press(.Insert, {.Ctrl}) { copy_selection(app, d, false) }
	if ui.key_press(.X, {.Ctrl}) || ui.key_press(.Delete, {.Shift}) { copy_selection(app, d, true) }
	if ui.key_press(.V, {.Ctrl}) || ui.key_press(.Insert, {.Shift}) { ui.paste_request(c.key) }
	if clip, ok := ui.paste_answer(c.key, {.Text}); ok {
		paste(app, d, clip.text)
		d.view.blink_from = ui.now_ms()
		app.follow_caret = true
		doc_changed(app, d)
	}
}

// The selections' text to the clipboard, a line each; an empty selection copies its whole line. "cut": taken away.
copy_selection :: proc(app: ^App, d: ^Doc, cut: bool) {
	b := strings.builder_make(context.temp_allocator)
	whole_lines := true
	for s in d.sels { if !sel_empty(s) { whole_lines = false } }
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for s, i in d.sels {
		if i > 0 { strings.write_byte(&b, '\n') }
		if whole_lines {
			l := s.head.line
			strings.write_string(&b, text.line(d.version, l))
			if len(d.sels) == 1 { strings.write_byte(&b, '\n') }
			if cut {
				n := text.line_count(d.version)
				from, to := text.Pos{l, 0}, l + 1 < n ? text.Pos{l + 1, 0} : text.Pos{l, len(text.line(d.version, l))}
				if l + 1 >= n && l > 0 { from = {l - 1, len(text.line(d.version, l - 1))} }
				append(&edits, text.Edit{from, to, ""})
			}
		} else {
			strings.write_string(&b, text.text_between(d.version, sel_lo(s), sel_hi(s), context.temp_allocator))
			if cut { append(&edits, text.Edit{sel_lo(s), sel_hi(s), ""}) }
		}
	}
	if !app.headless { platform.set_clipboard(app.main.win, strings.to_string(b)) }
	delete(app.clipboard, runtime.heap_allocator())
	app.clipboard = strings.clone(strings.to_string(b), runtime.heap_allocator())
	if cut {
		edits_unique(&edits)
		if doc_apply(d, edits[:], .Other) { doc_changed(app, d); app.follow_caret = true }
	}
}

// A text pasted: its line endings made the editor's; as many lines as carets: a line each.
paste :: proc(app: ^App, d: ^Doc, s: string) {
	clean, _ := strings.replace_all(s, "\r\n", "\n", context.temp_allocator)
	parts := strings.split(clean, "\n", context.temp_allocator)
	if len(d.sels) > 1 && len(parts) == len(d.sels) {
		edits := make([]text.Edit, len(d.sels), context.temp_allocator)
		for x, i in d.sels { edits[i] = {sel_lo(x), sel_hi(x), parts[i]} }
		doc_apply(d, edits, .Other)
		return
	}
	insert_text(app, d, clean, .Other)
}
