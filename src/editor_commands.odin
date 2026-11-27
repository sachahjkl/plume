package plume

// The editor's commands of the table (actions.odin): the selections grown to the same words, lines moved, duplicated,
// commented, joined, sorted, the case changed, folds. Each acts on every selection and is one undo step.

import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "gt:ui"
import text "text"

// The word at the caret selected; then the next place with the same text gets a selection too (Ctrl+D).
select_next :: proc(app: ^App, d: ^Doc) {
	p := doc_primary(d)
	if sel_empty(p) {
		l := text.line(d.version, p.head.line)
		lo, hi := word_at(l, p.head.col)
		if lo == hi { return }
		d.sels[d.primary] = {anchor = {p.head.line, lo}, head = {p.head.line, hi}, cells = -1}
		app.follow_caret = true
		return
	}
	needle := text.text_between(d.version, sel_lo(p), sel_hi(p), context.temp_allocator)
	last := sel_hi(d.sels[len(d.sels) - 1])
	if at, ok := find_after(d, needle, last); ok {
		append(&d.sels, Sel{anchor = at.from, head = at.to, cells = -1})
		sels_normalize(d)
		for s, i in d.sels { if s.head == at.to { d.primary = i } }
		app.follow_caret = true
	}
}

// The next place of a text after a place, around the end (a match spans one line only).
@(private = "file")
find_after :: proc(d: ^Doc, needle: string, from: text.Pos) -> (text.Range, bool) {
	if needle == "" || strings.index_byte(needle, '\n') >= 0 { return {}, false }
	n := text.line_count(d.version)
	for k in 0 ..= n {
		line := (from.line + k) % n
		l := text.line(d.version, line)
		start := k == 0 ? from.col : 0
		if start > len(l) { continue }
		if i := strings.index(l[start:], needle); i >= 0 {
			at := text.Range{{line, start + i}, {line, start + i + len(needle)}}
			for s in d.sels { if sel_lo(s) == at.from { return {}, false } }
			return at, true
		}
		if k == n { break }
	}
	return {}, false
}

// Every place with the selection's text selected (or the word at the caret's).
select_all_matches :: proc(app: ^App, d: ^Doc) {
	p := doc_primary(d)
	if sel_empty(p) { select_next(app, d); p = doc_primary(d) }
	if sel_empty(p) { return }
	needle := text.text_between(d.version, sel_lo(p), sel_hi(p), context.temp_allocator)
	f, err := text.finder_make({needle = needle, match_case = true})
	defer text.finder_destroy(&f)
	if err != .None { return }
	found := make([dynamic]text.Range, context.temp_allocator)
	text.find_all(d.version, &f, &found)
	if len(found) == 0 { return }
	clear(&d.sels)
	for r in found { append(&d.sels, Sel{anchor = r.from, head = r.to, cells = -1}) }
	d.primary = 0
	sels_normalize(d)
	app.follow_caret = true
}

// A caret at the end of each line a selection covers.
split_lines :: proc(app: ^App, d: ^Doc) {
	out := make([dynamic]Sel, context.temp_allocator)
	for s in d.sels {
		lo, hi := sel_lo(s), sel_hi(s)
		if lo.line == hi.line { append(&out, s); continue }
		for line in lo.line ..= hi.line {
			end := line == hi.line ? hi.col : len(text.line(d.version, line))
			append(&out, Sel{anchor = {line, end}, head = {line, end}, cells = -1})
		}
	}
	clear(&d.sels)
	append(&d.sels, ..out[:])
	d.primary = len(d.sels) - 1
	sels_normalize(d)
}

// The caret's line selected; again, the next one with it.
select_line :: proc(app: ^App, d: ^Doc) {
	n := text.line_count(d.version)
	for &s in d.sels {
		lo := sel_lo(s)
		hi := sel_hi(s)
		start := text.Pos{lo.line, 0}
		end_line := hi.line
		if !sel_empty(s) && hi.col == 0 { end_line = hi.line } else { end_line = hi.line + 1 }
		end := end_line < n ? text.Pos{end_line, 0} : text.end_pos(d.version)
		s.anchor, s.head, s.cells = start, end, -1
	}
	sels_normalize(d)
	app.follow_caret = true
}

// The lines the selections cover, as ranges of whole lines (with their line break).
@(private = "file")
line_ranges :: proc(d: ^Doc) -> [][2]int {
	out := make([dynamic][2]int, context.temp_allocator)
	for s in d.sels {
		lo, hi := sel_lo(s), sel_hi(s)
		last := hi.line
		if hi.col == 0 && hi.line > lo.line { last -= 1 }
		if len(out) > 0 && out[len(out) - 1][1] >= lo.line - 1 {
			out[len(out) - 1][1] = max(out[len(out) - 1][1], last)
			continue
		}
		append(&out, [2]int{lo.line, last})
	}
	return out[:]
}

delete_lines :: proc(app: ^App, d: ^Doc) {
	n := text.line_count(d.version)
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for r in line_ranges(d) {
		from, to := text.Pos{r[0], 0}, text.Pos{r[1] + 1, 0}
		if r[1] + 1 >= n {
			to = text.end_pos(d.version)
			if r[0] > 0 { from = {r[0] - 1, len(text.line(d.version, r[0] - 1))} }
		}
		append(&edits, text.Edit{from, to, ""})
	}
	if doc_apply(d, edits[:], .Other) { after_command(app, d) }
}

// The selections' text put again after them; an empty selection's line, under it.
duplicate :: proc(app: ^App, d: ^Doc) {
	edits := make([dynamic]text.Edit, context.temp_allocator)
	keep := slice.clone(d.sels[:], context.temp_allocator)
	whole := true
	for s in d.sels { if !sel_empty(s) { whole = false } }
	if whole {
		for r in line_ranges(d) {
			b := strings.builder_make(context.temp_allocator)
			for l in r[0] ..= r[1] { strings.write_byte(&b, '\n'); strings.write_string(&b, text.line(d.version, l)) }
			end := text.Pos{r[1], len(text.line(d.version, r[1]))}
			append(&edits, text.Edit{end, end, strings.to_string(b)})
		}
	} else {
		for s in d.sels {
			t := text.text_between(d.version, sel_lo(s), sel_hi(s), context.temp_allocator)
			append(&edits, text.Edit{sel_hi(s), sel_hi(s), t})
		}
	}
	if !doc_apply(d, edits[:], .Other) { return }
	if whole {
		// (the carets go down with their lines' copies)
		clear(&d.sels)
		for s in keep {
			shift := 0
			for r in line_ranges_of(keep) { if r[0] <= s.head.line && s.head.line <= r[1] { shift = r[1] - r[0] + 1 } }
			p := text.Pos{s.head.line + shift, s.head.col}
			append(&d.sels, Sel{anchor = p, head = p, cells = -1})
		}
		sels_normalize(d)
	}
	after_command(app, d)
}

@(private = "file")
line_ranges_of :: proc(sels: []Sel) -> [][2]int {
	out := make([dynamic][2]int, context.temp_allocator)
	for s in sels { append(&out, [2]int{sel_lo(s).line, sel_hi(s).line}) }
	return out[:]
}

// The lines of the selections moved a line up or down, the selections with them.
move_lines :: proc(app: ^App, d: ^Doc, dir: int) {
	n := text.line_count(d.version)
	ranges := line_ranges(d)
	if dir < 0 && ranges[0][0] == 0 { return }
	if dir > 0 && ranges[len(ranges) - 1][1] >= n - 1 { return }
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for r in ranges {
		if dir < 0 {
			above := text.line(d.version, r[0] - 1)
			block := text.text_between(d.version, {r[0], 0}, {r[1], len(text.line(d.version, r[1]))}, context.temp_allocator)
			append(&edits, text.Edit{{r[0] - 1, 0}, {r[1], len(text.line(d.version, r[1]))}, strings.concatenate({block, "\n", above}, context.temp_allocator)})
		} else {
			below := text.line(d.version, r[1] + 1)
			block := text.text_between(d.version, {r[0], 0}, {r[1], len(text.line(d.version, r[1]))}, context.temp_allocator)
			append(&edits, text.Edit{{r[0], 0}, {r[1] + 1, len(below)}, strings.concatenate({below, "\n", block}, context.temp_allocator)})
		}
	}
	keep := slice.clone(d.sels[:], context.temp_allocator)
	if !doc_apply(d, edits[:], .Other) { return }
	clear(&d.sels)
	for s in keep { append(&d.sels, Sel{anchor = {s.anchor.line + dir, s.anchor.col}, head = {s.head.line + dir, s.head.col}, cells = s.cells}) }
	sels_normalize(d)
	after_command(app, d)
}

// The language's line comment put before each line of the selections, or taken away when every one has it.
toggle_comment :: proc(app: ^App, d: ^Doc) {
	mark := d.has_language ? d.language.line_comment : ""
	if mark == "" { mark = "#" }
	lines := selected_lines(d)
	all := true
	min_indent := max(int)
	for line in lines {
		l := text.line(d.version, line)
		if text.blank(l) { continue }
		_, bytes := text.indent_of(l, d.view.tab)
		min_indent = min(min_indent, bytes)
		if !strings.has_prefix(l[bytes:], mark) { all = false }
	}
	if min_indent == max(int) { return }
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for line in lines {
		l := text.line(d.version, line)
		if text.blank(l) { continue }
		if all {
			_, bytes := text.indent_of(l, d.view.tab)
			n := len(mark)
			if bytes + n < len(l) && l[bytes + n] == ' ' { n += 1 }
			append(&edits, text.Edit{{line, bytes}, {line, bytes + n}, ""})
		} else {
			at := min(min_indent, len(l))
			append(&edits, text.Edit{{line, at}, {line, at}, strings.concatenate({mark, " "}, context.temp_allocator)})
		}
	}
	keep := slice.clone(d.sels[:], context.temp_allocator)
	if !doc_apply(d, edits[:], .Other) { return }
	clear(&d.sels)
	for s in keep { append(&d.sels, Sel{anchor = text.clamp_pos(d.version, s.anchor), head = text.clamp_pos(d.version, s.head), cells = -1}) }
	sels_normalize(d)
	after_command(app, d)
}

// Each selection's lines joined by a space (an empty selection: its line and the next).
join_lines :: proc(app: ^App, d: ^Doc) {
	n := text.line_count(d.version)
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for r in line_ranges(d) {
		last := r[1] > r[0] ? r[1] : r[0] + 1
		if last >= n { continue }
		for line in r[0] ..< last {
			l := text.line(d.version, line)
			next := text.line(d.version, line + 1)
			_, ind := text.indent_of(next, d.view.tab)
			end := len(strings.trim_right(l, " \t"))
			append(&edits, text.Edit{{line, end}, {line + 1, ind}, " "})
		}
	}
	if doc_apply(d, edits[:], .Other) { after_command(app, d) }
}

// A new line below (or above) the caret's, with its indentation, the caret on it.
open_line :: proc(app: ^App, d: ^Doc, above: bool) {
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for s in d.sels {
		line := s.head.line
		l := text.line(d.version, line)
		_, bytes := text.indent_of(l, d.view.tab)
		indent := l[:bytes]
		if above {
			append(&edits, text.Edit{{line, 0}, {line, 0}, strings.concatenate({indent, "\n"}, context.temp_allocator)})
		} else {
			append(&edits, text.Edit{{line, len(l)}, {line, len(l)}, strings.concatenate({"\n", indent}, context.temp_allocator)})
		}
	}
	if !doc_apply(d, edits[:], .Other) { return }
	if above {
		for &s in d.sels {
			p := text.Pos{s.head.line - 1, len(text.line(d.version, s.head.line - 1))}
			s.anchor, s.head = p, p
		}
	}
	after_command(app, d)
}

go_to_bracket :: proc(app: ^App, d: ^Doc) {
	at, pair, ok := text.match_bracket(d.version, doc_primary(d).head)
	if !ok { return }
	_ = at
	doc_caret(d, pair)
	app.follow_caret = true
}

change_case :: proc(app: ^App, d: ^Doc, upper: bool) {
	edits := make([dynamic]text.Edit, context.temp_allocator)
	for s in d.sels {
		lo, hi := sel_lo(s), sel_hi(s)
		if sel_empty(s) {
			l := text.line(d.version, s.head.line)
			a, b := word_at(l, s.head.col)
			lo, hi = {s.head.line, a}, {s.head.line, b}
		}
		t := text.text_between(d.version, lo, hi, context.temp_allocator)
		changed := upper ? strings.to_upper(t, context.temp_allocator) : strings.to_lower(t, context.temp_allocator)
		append(&edits, text.Edit{lo, hi, changed})
	}
	keep := slice.clone(d.sels[:], context.temp_allocator)
	if !doc_apply(d, edits[:], .Other) { return }
	clear(&d.sels)
	for s in keep { append(&d.sels, Sel{anchor = text.clamp_pos(d.version, s.anchor), head = text.clamp_pos(d.version, s.head), cells = -1}) }
	after_command(app, d)
}

// The selected lines sorted (by their text; the whole text with no selection).
sort_lines :: proc(app: ^App, d: ^Doc) {
	p := doc_primary(d)
	first, last := 0, text.line_count(d.version) - 1
	if !sel_empty(p) {
		first, last = sel_lo(p).line, sel_hi(p).line
		if sel_hi(p).col == 0 && last > first { last -= 1 }
	}
	if last - first > 1_000_000 { return }
	lines := make([]string, last - first + 1, context.temp_allocator)
	for i in first ..= last { lines[i - first] = text.line(d.version, i) }
	slice.sort(lines)
	joined := strings.join(lines, "\n", context.temp_allocator)
	edit := text.Edit{{first, 0}, {last, len(text.line(d.version, last))}, joined}
	if doc_apply(d, {edit}, .Other) {
		d.sels[0] = {anchor = {first, 0}, head = {last, len(text.line(d.version, last))}, cells = -1}
		after_command(app, d)
	}
}

// The block the caret is in folded (by the nearest line above it that starts a fold), or the fold there opened.
fold_here :: proc(app: ^App, d: ^Doc, fold: bool) {
	line := doc_primary(d).head.line
	if !fold {
		for f, i in d.folds { if f.line <= line && line <= f.end { ordered_remove(&d.folds, i); d.revision += 1; return } }
		return
	}
	tab := max(d.view.tab, 1)
	for l := line; l >= 0 && line - l < text.SCAN_LINES; l -= 1 {
		if end, ok := text.fold_end(d.version, l, tab); ok && end >= line {
			if fold_at(d, l) < 0 { fold_toggle(d, l) }
			return
		}
	}
}

// Every block of the outermost level folded.
fold_all :: proc(app: ^App, d: ^Doc) {
	tab := max(d.view.tab, 1)
	n := text.line_count(d.version)
	for l := 0; l < n && l < 200_000; {
		if end, ok := text.fold_end(d.version, l, tab); ok {
			if fold_at(d, l) < 0 { fold_toggle(d, l) }
			l = end + 1
			continue
		}
		l += 1
	}
}

// The folds that hide a line opened (a find or a go to reaches it).
folds_open_at :: proc(d: ^Doc, line: int) {
	kept := 0
	for f in d.folds {
		if line > f.line && line <= f.end { continue }
		d.folds[kept] = f
		kept += 1
	}
	if kept != len(d.folds) { resize(&d.folds, kept); d.revision += 1 }
}

// The current tab moved to a pane beside the one it is in (a new pane when there is none).
split_move :: proc(app: ^App, d: ^Doc, side: ui.Dock_Place) {
	if d == nil { return }
	others := 0
	if leaf := ui.dock_leaf_of(&app.dock, d.id); leaf != ui.DOCK_NONE { others = len(ui.dock_tabs(&app.dock, leaf)) - 1 }
	if others == 0 { return }
	ui.dock_move(&app.dock, d.id, ui.dock_beside(&app.dock, d.id, side))
	ui.dock_activate(&app.dock, d.id)
	focus_editor(app)
}

_ :: utf8
