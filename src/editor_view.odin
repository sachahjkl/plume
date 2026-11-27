package plume

// The editor of a document: the margin (numbers, folds, changes), the text in a scroll box of the toolkit (its wheel, its
// glide, its bar and the find's ticks on it), and the minimap. Only the rows in view are read and drawn: a frame's work
// is the view's, whatever the file's length (src/md/features/editor.md).

import "core:fmt"
import "core:math"
import "core:strings"
import "core:unicode/utf8"
import "gt:draw"
import "gt:font"
import host "gt:host"
import lucide "gt:lucide"
import syntax "gt:syntax"
import "gt:ui"
import text "text"

// The minimap's width in logical pixels, and the height of a row in it.
MINIMAP_W   :: 96
MINIMAP_ROW :: 2
// The rows built beyond the view, for a glide that comes.
ROWS_AHEAD :: 4
// Blocks counted for wrap in a frame, beyond those in view.
COUNT_AHEAD_LINES :: 400

// What a build hands its draws: the document, its metrics and its colours (frame memory).
Editor_Draw :: struct {
	app:       ^App,
	d:         ^Doc,
	mono:      font.Font_Id,
	size:      f32,
	cell:      f32,
	lh:        f32,
	pad:       f32,
	baseline:  f32,
	pal:       Palette,
	focused:   bool,
	caret_on:  bool,
	gutter_w:  f32,
	digits:    int,
	bracket:   [2]text.Pos,
	has_bracket: bool,
	scroll:    ^ui.Box,   // the text's scroll box (its offset)
}

// The editor of "d", filling its parent. Returns its text's box (the keyboard's).
editor_build :: proc(app: ^App, d: ^Doc) {
	es := &app.settings.editor
	zoom := ui.zoom_zone(&app.zone, "")
	mono := ui.text_face(.Mono)
	if mono == 0 { mono = app.shared.font }
	size := math.round(es.font_size * zoom * ui.scale()) / ui.scale()
	fonts := &app.shared.fonts
	cell := font.text_width(fonts, mono, size, "0")
	if cell <= 0 { cell = size * 0.6 }
	lh := math.round(size * es.line_height)
	m := font.metrics(fonts, mono, size)
	pad := math.round(size * 0.5)
	v := &d.view
	v.cell, v.line_h, v.pad = cell, lh, pad

	// the wrap: the view's width as the last layout found it, or the column
	tab := d_tab(app, d)
	wrap := 0
	switch es.wrap {
	case .Off:
	case .Column: wrap = es.wrap_column
	case .Window:
		if sb := ui.box_from_key(ui.Key(v.box_key)); sb != nil && sb.size.x > 0 {
			wrap = max(int((sb.size.x - 2 * pad - ui.scrollbar_gutter()) / cell), 20)
		} else {
			wrap = 80
		}
	}
	if d.version.bytes > WRAP_MAX_BYTES { wrap = 0 }
	view_prepare(d, wrap, tab)

	draw_data := ui.frame_new(Editor_Draw)
	draw_data^ = {app = app, d = d, mono = mono, size = size, cell = cell, lh = lh, pad = pad,
		baseline = math.round((lh + m.ascent - m.descent) * 0.5), pal = palette_of(es.scheme, app.theme_shown.light)}

	// the margin's width: the digits of the last line, a fold's marker, a change's mark
	digits := max(len(fmt.tprintf("%d", text.line_count(d.version))), 3)
	gutter := es.numbers == .Off ? pad : f32(digits) * cell * 0.9 + pad * 2
	if es.folding { gutter += math.round(size * 1.1) }
	if es.git_gutter { gutter += math.round(size * 0.5) }
	draw_data.gutter_w, draw_data.digits = gutter, digits

	ui.next({width = ui.fill(), height = ui.fill(), bg = draw_data.pal.background})
	if ui.row(id = fmt.tprintf("###editor%d", d.id)) {
		ui.next({width = ui.px(gutter), height = ui.fill()})
		g := ui.custom(fmt.tprintf("###gutter%d", d.id), gutter_draw, draw_data, {.Clickable})
		gutter_input(app, d, g, draw_data)

		ui.next({width = ui.fill(), height = ui.fill()})
		flags := ui.Box_Flags{.Clip, .View_Scroll_Y, .View_Clamp_Y, .Allow_Overflow_Y, .Scrollbar_Reserve}
		if wrap == 0 { flags += {.View_Scroll_X, .View_Clamp_X, .Allow_Overflow_X} }
		sb := ui.build_box(flags, fmt.tprintf("###text%d", d.id))
		draw_data.scroll = sb
		v.box_key = u64(sb.key)
		_ = ui.signal(sb)
		view := [2]f32{sb.size.x, sb.size.y}
		if view.x <= 0 { view = {800, 600} }
		editor_follow(app, d, sb, view)
		d.scroll = sb.view_off
		if ui.parent(sb) {
			past := es.scroll_past_end ? max(view.y - lh * 2, 0) : 0
			w := view.x
			if wrap == 0 { w = max(view.x - ui.scrollbar_room(sb, .Y), 2 * pad + f32(v.max_cells + 4) * cell) }
			h := f32(v.visible) * lh + 2 * pad + past
			ui.next({width = ui.px(w), height = ui.px(h)})
			c := ui.custom(fmt.tprintf("###content%d", d.id), content_draw, draw_data, {.Clickable, .Focusable, .Text_Input})
			c.cursor = .Text
			if ui.a11y_wanted() { ui.a11y_set(c, {role = .Document, name = doc_title(d)}) }
			editor_input(app, d, c, sb, draw_data)
			draw_data.focused = ui.focus_key() == c.key
			app.editor_key = c.key
		}
		if es.minimap {
			ui.next({width = ui.px(MINIMAP_W), height = ui.fill()})
			mm := ui.custom(fmt.tprintf("###minimap%d", d.id), minimap_draw, draw_data, {.Clickable})
			minimap_input(app, d, mm, draw_data)
		}
	}
	caret_blink(app, d, draw_data)
	if es.brackets && len(d.sels) == 1 {
		at, pair, ok := doc_bracket(d)
		draw_data.bracket, draw_data.has_bracket = {at, pair}, ok
	}
	editor_ask(app, d, draw_data)
}

// The bracket at the caret and its pair, brackets in strings and comments left out (by the colours, where a line has
// them). Found when the text, the caret or the colours change, not at each frame: a scan reads up to text.SCAN_BYTES.
doc_bracket :: proc(d: ^Doc) -> (at, pair: text.Pos, ok: bool) {
	b := &d.view.bracket
	head := doc_primary(d).head
	if b.revision != d.revision || b.head != head || b.colours != d.view.colours {
		b.at, b.pair, b.ok = text.match_bracket(d.version, head, in_string_or_comment, d)
		b.revision, b.head, b.colours = d.revision, head, d.view.colours
	}
	return b.at, b.pair, b.ok
}

// Whether a byte of a line is in a string or a comment, by the line's colours (a line not coloured yet: code).
@(private = "file")
in_string_or_comment :: proc(user: rawptr, line, col: int) -> bool {
	spans := line_spans((^Doc)(user), line)
	lo, hi := 0, len(spans)
	for lo < hi {
		mid := (lo + hi) / 2
		if spans[mid].end <= col { lo = mid + 1 } else { hi = mid }
	}
	return lo < len(spans) && spans[lo].start <= col && (spans[lo].class == .Str || spans[lo].class == .Comment)
}

// Files past this size do not wrap: a wrap counts rows of blocks the view reaches, and a reach of the whole file would
// count it all.
WRAP_MAX_BYTES :: 16 * 1024 * 1024

// The tab width of a document: its own (found in its text) or the settings'.
d_tab :: proc(app: ^App, d: ^Doc) -> int { return max(app.settings.editor.tab_width, 1) }

// The caret's on and off: blinking only while the window has the keyboard, waking the window at each change.
@(private = "file")
caret_blink :: proc(app: ^App, d: ^Doc, e: ^Editor_Draw) {
	e.caret_on = true
	if !e.focused || !app.settings.editor.cursor_blink { return }
	t := ui.now_ms() - d.view.blink_from
	if t < 500 { ui.wake_within(&app.main.state, int(501 - t)); return }
	phase := math.mod(t - 500, 1060)
	e.caret_on = phase >= 530
	ui.wake_within(&app.main.state, int(530 - math.mod(phase, 530)) + 1)
}

// The rows of the view: their count, and the blocks they reach counted and coloured.
@(private = "file")
editor_ask :: proc(app: ^App, d: ^Doc, e: ^Editor_Draw) {
	sb := e.scroll
	if sb == nil { return }
	first_v := max(int(sb.view_off.y / e.lh) - ROWS_AHEAD, 0)
	last_v := first_v + int(max(sb.size.y, 600) / e.lh) + 2 * ROWS_AHEAD
	first, _ := line_of_vrow(d, first_v)
	last, _ := line_of_vrow(d, last_v)
	n := text.line_count(d.version)
	if view_count_blocks(d, first, min(last + COUNT_AHEAD_LINES, n - 1)) { host.host_settle(&app.main) }
	if d.view.wrap == 0 { view_measure_blocks(d, first, min(last, n - 1)) }
	minimap_lines := app.settings.editor.minimap ? int(max(sb.size.y, 600) / MINIMAP_ROW) : 0
	highlight_ask(app, d, max(first - minimap_lines / 2, 0), min(last + minimap_lines, n - 1))
}

// The view brought to a place asked (an open at line:col, a find, a go to), or to the caret after a move by the keys.
@(private = "file")
editor_follow :: proc(app: ^App, d: ^Doc, sb: ^ui.Box, view: [2]f32) {
	v := &d.view
	target: text.Pos
	center := false
	jump := false
	if p, ok := d.go_to.?; ok {
		target, center, jump = text.clamp_pos(d.version, p), d.center, true
		d.go_to = nil
		d.center = false
		if line_hidden(d, target.line) { folds_open_at(d, target.line); view_prepare(d, v.wrap, v.tab) }
	} else if app.follow_caret {
		target = doc_primary(d).head
	} else {
		return
	}
	app.follow_caret = false
	row, x := caret_place(d, target)
	y := f32(row) * v.line_h + v.pad
	off := sb.view_target
	if center {
		off.y = max(y - view.y / 2 + v.line_h, 0)
	} else {
		margin := v.line_h * 2
		if y - margin < off.y { off.y = max(y - margin, 0) }
		if y + v.line_h + margin > off.y + view.y { off.y = y + v.line_h + margin - view.y }
	}
	if v.wrap == 0 {
		mx := v.cell * 4
		if x - mx < off.x { off.x = max(x - mx, 0) }
		if x + mx > off.x + view.x - ui.scrollbar_gutter() { off.x = x + mx - view.x + ui.scrollbar_gutter() }
	}
	sb.view_target = off
	if jump { sb.view_off = off }
	ui.scrollbar_reveal(sb)
}

// The row shown of a place, and its x in the content (pixels from the content's left).
caret_place :: proc(d: ^Doc, p: text.Pos) -> (row: int, x: f32) {
	v := &d.view
	l := text.line(d.version, p.line)
	row = vrow_of_line(d, p.line)
	start := 0
	if v.wrap > 0 {
		starts := row_starts(d, l)
		for s, i in starts {
			if s <= p.col && (i == len(starts) - 1 || p.col < starts[i + 1]) { row += i; start = s; break }
		}
	}
	x = v.pad + f32(text.cells_at(l, p.col, v.tab) - text.cells_at(l, start, v.tab)) * v.cell
	return
}

// The place under a point of the content (pixels from its top left), and whether the point is past its line's end.
place_at :: proc(d: ^Doc, p: [2]f32) -> (pos: text.Pos, past: bool) {
	v := &d.view
	vrow := max(int((p.y - v.pad) / v.line_h), 0)
	line, sub := line_of_vrow(d, min(vrow, v.visible - 1))
	l := text.line(d.version, line)
	starts := row_starts(d, l)
	sub = min(sub, len(starts) - 1)
	a := starts[sub]
	b := sub + 1 < len(starts) ? starts[sub + 1] : len(l)
	base := text.cells_at(l, a, v.tab)
	cells := int(math.round((p.x - v.pad) / v.cell)) + base
	col, beyond := text.col_at_cells(l, max(cells, base), v.tab)
	if col > b || (col == b && sub + 1 < len(starts)) {
		col = sub + 1 < len(starts) ? max(b - 1, a) : b
		beyond = true
	}
	return {line, col}, beyond
}

////////////////////////////////
// The text

@(private = "file")
content_draw :: proc(b: ^ui.Box, user: rawptr, dc: ^draw.Context) {
	e := (^Editor_Draw)(user)
	d := e.d
	v := &d.view
	sb := e.scroll
	if sb == nil || d.version == nil { return }
	es := &e.app.settings.editor
	fonts := &e.app.shared.fonts
	clip := sb.rect
	draw.push_clip(dc, clip)
	defer draw.pop_clip(dc)
	origin := b.rect.min
	first_v := max(int((clip.min.y - origin.y - e.pad) / e.lh) - 1, 0)
	last_v := min(int((clip.max.y - origin.y - e.pad) / e.lh) + 1, v.visible - 1)
	vx0, vx1 := clip.min.x, clip.max.x

	// rulers, under the text
	for col in es.rulers {
		x := math.round(origin.x + e.pad + f32(col) * e.cell)
		if x > vx0 && x < vx1 { draw.rect(dc, {{x, clip.min.y}, {x + 1, clip.max.y}}, e.pal.ruler) }
	}
	if first_v > last_v { return }
	primary := doc_primary(d)
	line, sub := line_of_vrow(d, first_v)
	n := text.line_count(d.version)
	matches := find_first_on(d, line)
	for vrow := first_v; vrow <= last_v && line < n; {
		l := text.line(d.version, line)
		starts := row_starts(d, l)
		for ; sub < len(starts) && vrow <= last_v; sub += 1 {
			y := origin.y + e.pad + f32(vrow) * e.lh
			a := starts[sub]
			z := sub + 1 < len(starts) ? starts[sub + 1] : len(l)
			last_row := sub == len(starts) - 1
			base := text.cells_at(l, a, v.tab)
			// (the row's bytes in view: a line of megabytes is read as far as the view's right edge, and nothing left of
			// the view is drawn: millions of marks there were past what a frame's buffer holds)
			rv := row_view(e, l, a, z, base, origin.x, vx0, vx1)
			zv := rv.zv
			x_of := proc(e: ^Editor_Draw, l: string, col, base: int, x0: f32, rv: Row_View) -> f32 {
				switch {
				case col < rv.av: return x0 + e.pad + f32(rv.cells_av - base - 1) * e.cell
				case col > rv.zv: return x0 + e.pad + f32(rv.cells_zv - base + 1) * e.cell
				}
				return x0 + e.pad + f32(cells_from(l, rv.av, rv.cells_av, col, e.d.view.tab) - base) * e.cell
			}
			// the caret's line
			if es.current_line && primary.head.line == line && sel_empty(primary) {
				draw.rect(dc, {{clip.min.x, y}, {clip.max.x, y + e.lh}}, e.pal.current_line)
			}
			// the find's matches
			for matches >= 0 && matches < len(d.find.ranges) && d.find.ranges[matches].to.line < line { matches += 1 }
			for i := matches; i >= 0 && i < len(d.find.ranges); i += 1 {
				m := d.find.ranges[i]
				if m.from.line > line || (m.from.line == line && m.from.col > zv) { break }
				if m.from.line != line || m.to.col < max(a, rv.av) || m.from.col > z { continue }
				c0, c1 := max(m.from.col, a), min(m.to.col, z)
				// (a light tint under the letters and an edge around them: the text keeps its own colour and reads on it;
				// the current match has a stronger edge)
				x0, x1 := x_of(e, l, c0, base, origin.x, rv), x_of(e, l, c1, base, origin.x, rv)
				r := ui.Rect{{x0, y + 1}, {max(x1, x0 + 2), y + e.lh - 1}}
				draw.rect(dc, r, e.pal.match, radius = 2)
				edge := e.pal.match_current
				if i != d.find.current { edge.a *= 0.55 }
				draw.rect(dc, r, edge, radius = 2, border = i == d.find.current ? 2 : 1)
			}
			// the selections (from the first that reaches this line: 200 000 carets cost the ones on it)
			for k := sels_from_line(d, line); k < len(d.sels); k += 1 {
				s := d.sels[k]
				lo, hi := sel_lo(s), sel_hi(s)
				if lo.line > line { break }
				if sel_empty(s) || line > hi.line { continue }
				c0 := line == lo.line ? lo.col : 0
				c1 := line == hi.line ? hi.col : len(l)
				c0, c1 = max(c0, a), min(c1, z)
				if c1 < c0 { continue }
				x0, x1 := x_of(e, l, c0, base, origin.x, rv), x_of(e, l, c1, base, origin.x, rv)
				if hi.line > line && last_row { x1 += e.cell * 0.5 }   // (the line break, selected)
				draw.rect(dc, {{x0, y}, {x1, y + e.lh}}, e.pal.selection)
			}
			// the bracket and its pair
			if e.has_bracket {
				for p in e.bracket {
					if p.line != line || p.col < a || p.col >= z { continue }
					x0, x1 := x_of(e, l, p.col, base, origin.x, rv), x_of(e, l, p.col + 1, base, origin.x, rv)
					draw.rect(dc, {{x0, y}, {x1, y + e.lh}}, e.pal.bracket, radius = 2)
				}
			}
			// the indentation's guides
			if es.indent_guides && sub == 0 {
				ind, _ := text.indent_of(l, v.tab)
				if text.blank(l) { ind = 0 }
				// (the stops in view only: a line indented by a million spaces is one more row)
				k0 := max(int((vx0 - origin.x - e.pad) / e.cell) / v.tab * v.tab, v.tab)
				k1 := min(ind, int((vx1 - origin.x - e.pad) / e.cell) + 1)
				for k := k0; k < k1; k += v.tab {
					x := math.round(origin.x + e.pad + f32(k) * e.cell)
					draw.rect(dc, {{x, y}, {x + 1, y + e.lh}}, e.pal.guide)
				}
			}
			// the text, its colours
			spans := line_spans(d, line)
			draw_row_text(dc, e, fonts, l, rv.av, zv, base, rv.cells_av, {origin.x, y + e.baseline}, spans, vx0, vx1)
			if es.whitespace != .Off { draw_whitespace(dc, e, fonts, l, line, rv.av, zv, base, rv.cells_av, {origin.x, y + e.baseline}) }
			// a fold's mark at its line's end
			if last_row && fold_at(d, line) >= 0 {
				x := x_of(e, l, len(l), base, origin.x, rv) + e.cell
				draw.rect(dc, {{x, y + e.lh * 0.2}, {x + e.cell * 3, y + e.lh * 0.8}}, e.pal.guide, radius = 3)
				draw.text(dc, e.mono, e.size, {x + e.cell * 0.5, y + e.baseline}, e.pal.gutter_text, "...")
			}
			// the carets
			if e.caret_on {
				for k := sels_from_line(d, line); k < len(d.sels); k += 1 {
					s := d.sels[k]
					if sel_lo(s).line > line { break }
					h := s.head
					if h.line != line || h.col < max(a, rv.av) || h.col > min(z, zv) || (h.col == z && !last_row) { continue }
					x := x_of(e, l, h.col, base, origin.x, rv)
					caret_draw(dc, e, x, y, l, h.col)
				}
			}
			vrow += 1
		}
		if vrow > last_v { break }
		// the next line shown (a fold's lines skipped)
		line += 1
		for line < n && line_hidden(d, line) { line += 1 }
		sub = 0
	}
}

@(private = "file")
caret_draw :: proc(dc: ^draw.Context, e: ^Editor_Draw, x, y: f32, l: string, col: int) {
	w := max(1, math.round(e.size / 8))
	switch e.app.settings.editor.cursor {
	case .Line:      draw.rect(dc, {{math.round(x), y}, {math.round(x) + w, y + e.lh}}, e.pal.caret)
	case .Underline: draw.rect(dc, {{x, y + e.lh - w}, {x + e.cell, y + e.lh}}, e.pal.caret)
	case .Block:
		c := e.pal.caret
		c.a *= 0.55
		cells := 1
		if col < len(l) { r, _ := utf8.decode_rune_in_string(l[col:]); cells = max(text.rune_cells(r), 1) }
		draw.rect(dc, {{x, y}, {x + e.cell * f32(cells), y + e.lh}}, c)
	}
}

// The bytes [a, z) of a line, from its cell "base" on, coloured by its spans: each piece at its cell, so that the grid
// holds whatever the face's advances (a character outside ASCII is drawn alone at its own place).
@(private = "file")
draw_row_text :: proc(dc: ^draw.Context, e: ^Editor_Draw, fonts: ^font.State, l: string, a, z, base, a_cells: int, at: [2]f32, spans: []syntax.Span, vx0, vx1: f32) {
	tab := e.d.view.tab
	cells := a_cells
	piece_start := a
	piece_cells := a_cells
	color_of :: proc(e: ^Editor_Draw, spans: []syntax.Span, col: int, k: ^int) -> (ui.Color, int) {
		for k^ < len(spans) && spans[k^].end <= col { k^ += 1 }
		if k^ < len(spans) && spans[k^].start <= col { return e.pal.classes[int(spans[k^].class)], spans[k^].end }
		if k^ < len(spans) { return e.pal.classes[0], spans[k^].start }
		return e.pal.classes[0], max(int)
	}
	k := 0
	color, until := color_of(e, spans, a, &k)
	flush :: proc(dc: ^draw.Context, e: ^Editor_Draw, l: string, from, to, cells, base: int, at: [2]f32, color: ui.Color, vx0, vx1: f32) {
		if to <= from { return }
		x := at.x + e.pad + f32(cells - base) * e.cell
		if x > vx1 { return }
		if x + f32(to - from) * e.cell * 2 < vx0 { return }
		draw.text(dc, e.mono, e.size, {math.round(x), at.y}, color, l[from:to])
	}
	i := a
	for i < z {
		r, size := utf8.decode_rune_in_string(l[i:])
		if i >= until {
			flush(dc, e, l, piece_start, i, piece_cells, base, at, color, vx0, vx1)
			color, until = color_of(e, spans, i, &k)
			piece_start, piece_cells = i, cells
		}
		if r == '\t' || r >= 0x80 {
			flush(dc, e, l, piece_start, i, piece_cells, base, at, color, vx0, vx1)
			if r != '\t' { flush(dc, e, l, i, i + size, cells, base, at, color, vx0, vx1) }
			cells = r == '\t' ? (cells / tab + 1) * tab : cells + text.rune_cells(r)
			i += size
			piece_start, piece_cells = i, cells
			continue
		}
		cells += 1
		i += size
	}
	flush(dc, e, l, piece_start, z, piece_cells, base, at, color, vx0, vx1)
}

// The bytes of a row [a, z) in view: the first whose right edge is past the view's left edge, and the one where its
// right edge falls (z when the row ends before it), with their cells.
@(private = "file")
Row_View :: struct {
	av, zv:             int,
	cells_av, cells_zv: int,
}

@(private = "file")
row_view :: proc(e: ^Editor_Draw, l: string, a, z, base: int, x0, vx0, vx1: f32) -> (rv: Row_View) {
	tab := e.d.view.tab
	cells := base
	rv.av, rv.cells_av = -1, base
	i := a
	for i < z {
		if x0 + e.pad + f32(cells - base) * e.cell > vx1 { break }
		r, size := utf8.decode_rune_in_string(l[i:])
		next := r == '\t' ? (cells / tab + 1) * tab : cells + text.rune_cells(r)
		if rv.av < 0 && x0 + e.pad + f32(next - base) * e.cell >= vx0 { rv.av, rv.cells_av = i, cells }
		cells = next
		i += size
	}
	if rv.av < 0 { rv.av, rv.cells_av = i, cells }
	rv.zv, rv.cells_zv = i, cells
	return
}

// The cells at byte "col" of a line, counted from byte "from" whose cells are known.
@(private = "file")
cells_from :: proc(l: string, from, from_cells, col, tab: int) -> int {
	cells := from_cells
	for r, i in l[from:] {
		if from + i >= col { break }
		cells = r == '\t' ? (cells / tab + 1) * tab : cells + text.rune_cells(r)
	}
	return cells
}

// Spaces as dots and tabs as arrows, where the settings show them.
@(private = "file")
draw_whitespace :: proc(dc: ^draw.Context, e: ^Editor_Draw, fonts: ^font.State, l: string, line, a, z, base, a_cells: int, at: [2]f32) {
	mode := e.app.settings.editor.whitespace
	trailing := len(l)
	for trailing > 0 && (l[trailing - 1] == ' ' || l[trailing - 1] == '\t') { trailing -= 1 }
	tab := e.d.view.tab
	cells := a_cells
	for i := a; i < z; {
		r, size := utf8.decode_rune_in_string(l[i:])
		next := r == '\t' ? (cells / tab + 1) * tab : cells + text.rune_cells(r)
		if r == ' ' || r == '\t' {
			show := false
			switch mode {
			case .Off:
			case .All:       show = true
			case .Trailing:  show = i >= trailing
			case .Selection: show = in_selection(e.d, {line, i})
			}
			if show {
				x := at.x + e.pad + f32(cells - base) * e.cell
				if r == ' ' {
					draw.rect(dc, {{x + e.cell * 0.4, at.y - e.size * 0.3}, {x + e.cell * 0.6, at.y - e.size * 0.3 + max(1, e.size * 0.12)}}, e.pal.whitespace, radius = 1)
				} else {
					w := f32(next - cells) * e.cell
					yy := at.y - e.size * 0.28
					draw.rect(dc, {{x + e.cell * 0.2, yy}, {x + w - e.cell * 0.3, yy + 1}}, e.pal.whitespace)
					draw.rect(dc, {{x + w - e.cell * 0.5, yy - e.size * 0.12}, {x + w - e.cell * 0.3, yy + e.size * 0.12 + 1}}, e.pal.whitespace)
				}
			}
		}
		cells = next
		i += size
	}
}

@(private = "file")
in_selection :: proc(d: ^Doc, p: text.Pos) -> bool {
	for k := sels_from_line(d, p.line); k < len(d.sels); k += 1 {
		s := d.sels[k]
		if text.pos_less(p, sel_lo(s)) { break }
		if !sel_empty(s) && text.pos_less(p, sel_hi(s)) { return true }
	}
	return false
}

// The first selection that ends on this line or after it. The selections are in the text's order and do not overlap
// (sels_normalize; a column is made in order), so their ends are in order too: a binary search.
sels_from_line :: proc(d: ^Doc, line: int) -> int {
	lo, hi := 0, len(d.sels)
	for lo < hi {
		mid := (lo + hi) / 2
		if sel_hi(d.sels[mid]).line < line { lo = mid + 1 } else { hi = mid }
	}
	return lo
}

// The colours of a line when its block has them ("": none yet).
line_spans :: proc(d: ^Doc, line: int) -> []syntax.Span {
	b, k := text.block_of(d.version, line)
	blk := d.version.blocks[b]
	info, ok := d.view.cache[blk]
	if !ok || info.serial != blk.serial || info.spans == nil || k >= len(info.spans) { return nil }
	return info.spans[k]
}

////////////////////////////////
// The margin

@(private = "file")
gutter_draw :: proc(b: ^ui.Box, user: rawptr, dc: ^draw.Context) {
	e := (^Editor_Draw)(user)
	d := e.d
	v := &d.view
	sb := e.scroll
	if sb == nil || d.version == nil { return }
	es := &e.app.settings.editor
	draw.rect(dc, b.rect, e.pal.background)
	draw.push_clip(dc, b.rect)
	defer draw.pop_clip(dc)
	off := sb.view_off.y
	top := b.rect.min.y + e.pad - off
	first_v := max(int((off - e.pad) / e.lh) - 1, 0)
	last_v := min(int((off + (b.rect.max.y - b.rect.min.y)) / e.lh) + 1, v.visible - 1)
	if first_v > last_v { return }
	nsize := math.round(e.size * 0.9)
	fonts := &e.app.shared.fonts
	nm := font.metrics(fonts, e.mono, nsize)
	nbase := math.round((e.lh + nm.ascent - nm.descent) * 0.5)
	primary := doc_primary(d).head.line
	marks_x := b.rect.min.x
	fold_w := es.folding ? math.round(e.size * 1.1) : 0
	num_right := b.rect.max.x - fold_w - e.pad * 0.6
	line, sub := line_of_vrow(d, first_v)
	n := text.line_count(d.version)
	for vrow := first_v; vrow <= last_v && line < n; {
		l := text.line(d.version, line)
		rows := 1
		if v.wrap > 0 { rows = len(row_starts(d, l)) }
		for ; sub < rows && vrow <= last_v; sub += 1 {
			y := top + f32(vrow) * e.lh
			if sub == 0 {
				if es.numbers != .Off {
					num := line + 1
					if es.numbers == .Relative && line != primary { num = abs(line - primary) }
					label := fmt.tprintf("%d", num)
					w := font.text_width(fonts, e.mono, nsize, label)
					col := line == primary ? e.pal.text : e.pal.gutter_text
					draw.text(dc, e.mono, nsize, {math.round(num_right - w), y + nbase}, col, label)
				}
				if es.folding {
					folded := fold_at(d, line) >= 0
					if folded || text.fold_starts(d.version, line, v.tab) {
						icon := folded ? lucide.CHEVRON_RIGHT : lucide.CHEVRON_DOWN
						isize := math.round(e.size * 0.85)
						im := font.metrics(fonts, ui.lucide_icons(), isize)
						x := b.rect.max.x - fold_w + (fold_w - isize) * 0.5
						draw.text(dc, ui.lucide_icons(), isize, {math.round(x), y + math.round((e.lh + im.ascent - im.descent) * 0.5)}, folded ? e.pal.text : e.pal.gutter_text, icon)
					}
				}
			}
			if es.git_gutter { git_mark_draw(dc, e, d, line, sub, {marks_x, y}) }
			vrow += 1
		}
		if vrow > last_v { break }
		line += 1
		for line < n && line_hidden(d, line) { line += 1 }
		sub = 0
	}
}

// A press in the margin: on a fold's marker it folds or unfolds; on a change's mark it shows what was there; on a
// number it selects the line (a drag, the lines).
@(private = "file")
gutter_input :: proc(app: ^App, d: ^Doc, g: ^ui.Box, e: ^Editor_Draw) {
	sig := ui.signal(g)
	sb := ui.box_from_key(ui.Key(d.view.box_key))
	if sb == nil { return }
	if !(sig.pressed || sig.dragging || sig.hovering) { return }
	y := sig.mouse.y + sb.view_off.y
	vrow := int((y - e.pad) / e.lh)
	if vrow < 0 || vrow >= d.view.visible { return }
	line, _ := line_of_vrow(d, vrow)
	es := &app.settings.editor
	fold_w := es.folding ? math.round(e.size * 1.1) : 0
	mark_w := es.git_gutter ? math.round(e.size * 0.5) : 0
	w := g.rect.max.x - g.rect.min.x
	if sig.pressed {
		switch {
		case es.folding && sig.mouse.x >= w - fold_w:
			if fold_toggle(d, line) { host.host_settle(&app.main) }
		case es.git_gutter && sig.mouse.x < mark_w && git_mark_at(d, line) != .None:
			git_preview_open(app, d, line)
		case:
			select_lines(d, line, line, sig.mods)
			d.view.drag = .Line
			ui.set_focus(app.editor_key)
		}
	} else if sig.dragging && d.view.drag == .Line {
		s := &d.sels[d.primary]
		anchor_line := s.anchor.line
		if text.pos_less(s.head, s.anchor) { anchor_line = max(s.anchor.line - 1, 0) }
		select_lines(d, anchor_line, line, {})
		app.follow_caret = true
	}
	if sig.released { d.view.drag = .None }
}

////////////////////////////////
// The minimap

@(private = "file")
minimap_draw :: proc(b: ^ui.Box, user: rawptr, dc: ^draw.Context) {
	e := (^Editor_Draw)(user)
	d := e.d
	sb := e.scroll
	if sb == nil || d.version == nil { return }
	draw.rect(dc, b.rect, e.pal.background)
	draw.push_clip(dc, b.rect)
	defer draw.pop_clip(dc)
	first, rows, view_rows := minimap_window(d, b, sb, e.lh)
	// the view's band
	top := b.rect.min.y + f32(vrow_top(sb, e) - first) * MINIMAP_ROW
	band := e.pal.selection
	band.a *= 0.5
	draw.rect(dc, {{b.rect.min.x, top}, {b.rect.max.x, top + f32(view_rows) * MINIMAP_ROW}}, band)
	cw: f32 = 1
	line, sub := line_of_vrow(d, first)
	n := text.line_count(d.version)
	for r := 0; r < rows && line < n; r += 1 {
		if sub == 0 {
			l := text.line(d.version, line)
			spans := line_spans(d, line)
			y := b.rect.min.y + f32(r) * MINIMAP_ROW
			ind, at := text.indent_of(l, d.view.tab)
			x := b.rect.min.x + 4 + f32(ind) * cw
			// runs of characters as bars, in their class's colour
			k := 0
			run_start := at
			// (the map is MINIMAP_W cells wide: past that, a line of megabytes is not read)
			end := min(len(l), at + 4 * MINIMAP_W)
			for i := at; i <= end; i += 1 {
				gap := i == end || l[i] == ' ' || l[i] == '\t'
				if !gap { continue }
				if i > run_start {
					for k < len(spans) && spans[k].end <= run_start { k += 1 }
					col := e.pal.classes[0]
					if k < len(spans) && spans[k].start <= run_start { col = e.pal.classes[int(spans[k].class)] }
					col.a *= 0.7
					x0 := b.rect.min.x + 4 + f32(text.cells_at(l, run_start, d.view.tab)) * cw
					x1 := b.rect.min.x + 4 + f32(text.cells_at(l, i, d.view.tab)) * cw
					if x0 > b.rect.max.x { break }
					draw.rect(dc, {{x0, y}, {min(x1, b.rect.max.x), y + MINIMAP_ROW - 0.5}}, col)
				}
				run_start = i + 1
			}
			_ = x
		}
		// next row shown
		rows_of := d.view.wrap > 0 ? len(row_starts(d, text.line(d.version, line))) : 1
		sub += 1
		if sub >= rows_of {
			sub = 0
			line += 1
			for line < n && line_hidden(d, line) { line += 1 }
		}
	}
}

@(private = "file")
vrow_top :: proc(sb: ^ui.Box, e: ^Editor_Draw) -> int { return int(max(sb.view_off.y - e.pad, 0) / e.lh) }

// The rows the minimap shows: it follows the view, and scrolls by the share the view has scrolled.
@(private = "file")
minimap_window :: proc(d: ^Doc, b: ^ui.Box, sb: ^ui.Box, lh: f32) -> (first, rows, view_rows: int) {
	rows = int((b.rect.max.y - b.rect.min.y) / MINIMAP_ROW)
	view_rows = int(sb.size.y / lh)
	total := d.view.visible
	top := int(max(sb.view_off.y, 0) / lh)
	if total <= rows { return 0, rows, view_rows }
	scrollable := max(total - view_rows, 1)
	share := f32(top) / f32(scrollable)
	first = clamp(int(share * f32(total - rows)), 0, total - rows)
	return
}

@(private = "file")
minimap_input :: proc(app: ^App, d: ^Doc, mm: ^ui.Box, e: ^Editor_Draw) {
	sig := ui.signal(mm)
	sb := ui.box_from_key(ui.Key(d.view.box_key))
	if sb == nil || !(sig.pressed || sig.dragging) { return }
	first, _, view_rows := minimap_window(d, mm, sb, e.lh)
	row := first + int(sig.mouse.y / MINIMAP_ROW) - view_rows / 2
	y := max(f32(row) * e.lh, 0)
	sb.view_target.y = y
	if sig.dragging { sb.view_off.y = y }
	host.host_settle(&app.main)
}

doc_title :: proc(d: ^Doc) -> string { return d.title }

_ :: strings
