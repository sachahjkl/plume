package plume

// The hints of a recipe's run in the editor (src/md/features/recipes.md, "Hints in the editor"): each place with a kind
// marks its line in the margin, puts a wavy line under its word and its message after the line's end; the pointer on
// any of them shows the whole message in a tooltip. The places are the run's (Shells.diagnostics); a document gets the
// hints of its path when they come and when it opens, and an edit moves them.

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:strings"
import "core:unicode/utf8"
import "gt:draw"
import "gt:font"
import lucide "gt:lucide"
import "gt:ui"
import text "text"

// A place of a run in an open document. Its strings are the document's (heap).
Hint :: struct {
	line, col: int,           // 0-based; col -1: none said (the line's first word)
	kind:      Place_Kind,
	message:   string,
	detail:    string,        // the rows the compiler wrote under it (its code, its caret), "" none
	recipe:    string,        // the recipe whose run said it
}

// How long the pointer rests on a hint before its tooltip shows.
HINT_TIP_MS :: 350.0
// The gap between a line's end and its hint's message, in cells.
HINT_GAP_CELLS :: 3

// Where the pointer rests on a hint (hints_hover).
Hint_Hover :: struct {
	doc:   u32,
	index: int,      // the hint in doc.hints (-1: none)
	since: f64,
	at:    ui.Rect,  // what the tooltip is about, in the window
}

hints_clear :: proc(d: ^Doc) {
	for h in d.hints { delete(h.message, runtime.heap_allocator()); delete(h.detail, runtime.heap_allocator()); delete(h.recipe, runtime.heap_allocator()) }
	clear(&d.hints)
}

// The run's hints of every open document (a run ended, or its places were cleared).
hints_apply_all :: proc(app: ^App) {
	for d in app.docs { hints_apply(app, d) }
}

// A document's hints: the run's places in its file, sorted by line.
hints_apply :: proc(app: ^App, d: ^Doc) {
	hints_clear(d)
	if d.path == "" || d.results { return }
	heap := runtime.heap_allocator()
	for p in app.shells.diagnostics {
		if p.kind == .Other || !paths_same(p.path, d.path) { continue }
		append(&d.hints, Hint{line = p.line - 1, col = p.col > 0 ? p.col - 1 : -1, kind = p.kind,
			message = strings.clone(p.message, heap), detail = strings.clone(p.detail, heap), recipe = strings.clone(p.recipe, heap)})
	}
	for i in 1 ..< len(d.hints) { for j := i; j > 0 && d.hints[j].line < d.hints[j - 1].line; j -= 1 { d.hints[j], d.hints[j - 1] = d.hints[j - 1], d.hints[j] } }
}

// An edit moves the hints below it; an edit on a hint's own line takes it away (what it said may no longer hold).
hints_follow :: proc(d: ^Doc, edits: []text.Edit) {
	if len(d.hints) == 0 { return }
	kept := 0
	for h in d.hints {
		shift := 0
		touched := false
		for e in edits {
			lo, hi := text.pos_min(e.from, e.to), text.pos_max(e.from, e.to)
			switch {
			case hi.line < h.line: shift += count_newlines(e.text) - (hi.line - lo.line)
			case lo.line > h.line:
			case: touched = true
			}
		}
		if touched {
			delete(h.message, runtime.heap_allocator()); delete(h.detail, runtime.heap_allocator()); delete(h.recipe, runtime.heap_allocator())
			continue
		}
		hh := h
		hh.line += shift
		d.hints[kept] = hh
		kept += 1
	}
	resize(&d.hints, kept)
}

// The first hint at `line` (-1: none).
hint_at :: proc(d: ^Doc, line: int) -> int {
	lo, hi := 0, len(d.hints)
	for lo < hi {
		mid := (lo + hi) / 2
		if d.hints[mid].line < line { lo = mid + 1 } else { hi = mid }
	}
	return lo < len(d.hints) && d.hints[lo].line == line ? lo : -1
}

// The colour of a hint's kind: the scheme's removed colour for an error, the theme's warn for a warning (a scheme's
// changed colour is blue in some), the margin's text for a note.
hint_colour :: proc(pal: Palette, k: Place_Kind) -> ui.Color {
	#partial switch k {
	case .Error:   return pal.removed
	case .Warning: return pal.warning
	}
	return pal.gutter_text
}

// The bytes [from, to) a hint's wavy line goes under: its column's word, else the line's first word.
hint_span :: proc(l: string, col: int) -> (from, to: int) {
	from = col
	if from < 0 || from >= len(l) {
		from = 0
		for from < len(l) && (l[from] == ' ' || l[from] == '\t') { from += 1 }
	}
	to = from
	word :: proc(c: u8) -> bool { return c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c >= 0x80 }
	for to < len(l) && word(l[to]) { to += 1 }
	if to == from { to = min(from + 1, len(l)) }
	if to == from && from > 0 { from -= 1 }
	return
}

// A wavy line from x0 to x1 at y: small steps up and down, a pixel and a half each.
hint_wave :: proc(dc: ^draw.Context, x0, x1, y: f32, c: ui.Color) {
	step := max(math.round(2 * ui.scale()), 2)
	up := true
	for x := x0; x < x1; x += step {
		yy := up ? y - step * 0.5 : y
		draw.rect(dc, {{x, yy}, {min(x + step, x1), yy + max(step * 0.6, 1)}}, c)
		up = !up
	}
}

// A hint's message after its line's end, cut at `right`.
hint_message_draw :: proc(dc: ^draw.Context, e: ^Editor_Draw, h: Hint, x, baseline, right: f32) {
	if x >= right { return }
	c := hint_colour(e.pal, h.kind)
	c.a *= 0.75
	msg := h.message != "" ? h.message : fmt.tprintf("%v", h.kind)
	// (the first line of the message only, cut by whole characters at the view's right edge)
	if i := strings.index_byte(msg, '\n'); i >= 0 { msg = msg[:i] }
	room := int((right - x) / e.cell) - 1
	if room <= 1 { return }
	if utf8.rune_count_in_string(msg) > room {
		k, n := 0, 0
		for _, i in msg { if n == room - 1 { k = i; break }; n += 1 }
		msg = fmt.tprintf("%s…", msg[:k])
	}
	draw.text(dc, e.mono, e.size, {math.round(x), baseline}, c, msg)
}

// The pointer on a hint (its wavy word, its message, or its mark in the margin): its tooltip, after HINT_TIP_MS of rest.
// `c` is the text's box, `g` the margin's; called in the build, after the editor's input.
hints_hover :: proc(app: ^App, d: ^Doc, c, g: ^ui.Box, e: ^Editor_Draw) {
	hv := &app.hint_hover
	if len(d.hints) == 0 || d.version == nil {
		if hv.doc == d.id { hv^ = {index = -1} }
		return
	}
	m := ui.mouse_pos()
	index := -1
	at: ui.Rect
	v := &d.view
	if ui.hot_within(c.key) {
		local := m - c.rect.min
		p, beyond := place_at(d, local)
		if i := hint_at(d, p.line); i >= 0 {
			l := text.line(d.version, p.line)
			from, to := hint_span(l, d.hints[i].col)
			on_word := p.col >= from && p.col <= to
			if on_word || beyond {
				index = i
				y := c.rect.min.y + v.pad + f32(vrow_of_line(d, p.line)) * v.line_h
				x0 := c.rect.min.x + v.pad + f32(text.cells_at(l, from, v.tab)) * v.cell
				x1 := c.rect.min.x + v.pad + f32(text.cells_at(l, beyond ? len(l) : to, v.tab) + (beyond ? HINT_GAP_CELLS + 8 : 0)) * v.cell
				at = {{x0, y}, {x1, y + v.line_h}}
			}
		}
	} else if ui.hot_within(g.key) {
		local := m - g.rect.min
		local.y += e.scroll != nil ? e.scroll.view_off.y : 0
		p, _ := place_at(d, {0, local.y})
		if i := hint_at(d, p.line); i >= 0 {
			index = i
			y := g.rect.min.y + v.pad + f32(vrow_of_line(d, p.line)) * v.line_h - (e.scroll != nil ? e.scroll.view_off.y : 0)
			at = {{g.rect.min.x, y}, {g.rect.max.x, y + v.line_h}}
		}
	}
	now := ui.now_ms()
	if index < 0 {
		if hv.doc == d.id { hv^ = {index = -1} }
		return
	}
	if hv.doc != d.id || hv.index != index { hv^ = {doc = d.id, index = index, since = now} }
	hv.at = at
	if now - hv.since < HINT_TIP_MS {
		ui.wake_within(&app.main.state, int(HINT_TIP_MS - (now - hv.since)) + 1)
		return
	}
	h := d.hints[index]
	if ui.tooltip_near(at) {
		hint_tooltip(app, h, d, e)
	}
}

// A hint's tooltip: its kind and where it comes from, its whole message, and the rows the compiler wrote under it.
@(private = "file")
hint_tooltip :: proc(app: ^App, h: Hint, d: ^Doc, e: ^Editor_Draw) {
	em := ui.font_size()
	colour := hint_colour(e.pal, h.kind)
	icon, word := lucide.INFO, tr("Note")
	#partial switch h.kind {
	case .Error:   icon, word = lucide.ALERT_OCTAGON, tr("Error")
	case .Warning: icon, word = lucide.ALERT_TRIANGLE, tr("Warning")
	}
	ui.next({width = ui.children_sum(), height = ui.children_sum(), axis = .Y, gap = em * 0.35})
	if ui.column(id = "###hint_tip") {
		ui.next({width = ui.children_sum(), height = ui.px(em * 1.4)})
		if ui.row(.Center, id = "###hint_head") {
			ui.next({width = ui.px(em * 1.3), height = ui.pct(1), font = ui.lucide_icons(), text_align = .Center, fg = colour})
			ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###hint_icon", icon))
			ui.space(ui.SPACE_1)
			ui.next({fg = colour})
			if ui.tags("bright") { ui.label(fmt.tprintf("%s###hint_kind", word)) }
			ui.space(ui.SPACE_2)
			said := fmt.tprintf("%s:%d%s", d.title, h.line + 1, h.col >= 0 ? fmt.tprintf(":%d", h.col + 1) : "")
			if h.recipe != "" { said = fmt.tprintf("%s · %s", h.recipe, said) }
			if ui.tags("weak") { ui.label(fmt.tprintf("%s###hint_where", said)) }
		}
		if h.message != "" { ui.tooltip_text(h.message) }
		if h.detail != "" {
			// (the compiler's own rows, in the editor's face: its caret stays under the word it points at)
			w: f32
			rest := h.detail
			for row in strings.split_lines_iterator(&rest) { w = max(w, font.text_width(&app.shared.fonts, e.mono, e.size * 0.9, strings.expand_tabs(row, 4, context.temp_allocator))) }
			ui.next({width = ui.px(math.ceil(min(w + em, em * 48))), height = ui.children_sum(), axis = .Y})
			if ui.column(id = "###hint_detail") {
				// (the rows as the compiler wrote them, less the indent they all share: the caret stays under its word)
				rows := strings.split_lines(strings.expand_tabs(h.detail, 4, context.temp_allocator), context.temp_allocator)
				shared := max(int)
				for row in rows {
					if strings.trim_space(row) == "" { continue }
					shared = min(shared, len(row) - len(strings.trim_left(row, " ")))
				}
				if shared == max(int) { shared = 0 }
				for row, k in rows {
					ui.next({width = ui.fill(), height = ui.text_size(), font = e.mono, font_size = e.size * 0.9, text_align = .Left})
					if ui.tags("weak") { ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###hint_row%d", row[min(shared, len(row)):], k)) }
				}
			}
		}
	}
}