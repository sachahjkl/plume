package plume

// Find and replace in the current document (src/md/features/find.md): a bar over the text with the needle, the
// replacement, and four switches (a pattern, the letters' case, whole words, inside the selection). The matches are
// found by a worker on the version shown (text.find_all) when the needle, a switch or the text changes; the bar counts
// them and steps through them. Replace all is made by a worker too, then applied as one edit. A match spans one line.

import "base:runtime"
import "core:fmt"
import "core:strings"
import "core:sync"
import host "gt:host"
import lucide "gt:lucide"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

Find_Bar :: struct {
	open:      bool,
	replace:   bool,          // the replacement's row shown
	needle:    ui.Line_Edit,
	with:      ui.Line_Edit,
	regex, match_case, whole_word, in_selection: bool,
	scope:     [dynamic]text.Range,   // the selections when "inside the selection" was turned on
	doc:       u32,           // the document the results are of
	focus:     bool,          // the next build gives the needle the keyboard
	asked:     string,        // the needle of the last find asked (heap)
	asked_opts: [4]bool,
	asked_rev: u64,
	error:     bool,          // the pattern does not compile
	serial:    u64,           // the finds asked: an older answer is let go
	stop:      ^bool,         // the find under way stops when set (heap, owned by its job)
}

Find_Result :: struct {
	ranges:   [dynamic]text.Range,
	revision: u64,    // the version the ranges are places of (a replace acts only on that one)
	current:  int,    // -1: none
	busy:     bool,
	full:     bool,   // text.FIND_MAX reached
}

find_result_clear :: proc(r: ^Find_Result) {
	delete(r.ranges)
	r^ = {current = -1}
}

find_destroy :: proc(f: ^Find_Bar) {
	ui.line_edit_destroy(&f.needle)
	ui.line_edit_destroy(&f.with)
	delete(f.scope)
	delete(f.asked, runtime.heap_allocator())
}

// The longest selection Ctrl+F takes as its needle: a selection of a line of megabytes put in the field ran out of
// memory.
FIND_SEED_MAX :: 1024

// Ctrl+F, Ctrl+H: the bar over the current document, its needle the selection's text (one line, short) and selected.
find_open :: proc(app: ^App, replace: bool) {
	d := current_doc(app)
	if d == nil { return }
	f := &app.find
	f.open, f.focus = true, true
	f.replace = f.replace || replace
	if replace && !f.replace { f.replace = true }
	p := doc_primary(d)
	if !sel_empty(p) && sel_lo(p).line == sel_hi(p).line && sel_hi(p).col - sel_lo(p).col <= FIND_SEED_MAX {
		ui.line_edit_set(&f.needle, text.text_between(d.version, sel_lo(p), sel_hi(p), context.temp_allocator))
	}
	ui.line_edit_select_all(&f.needle)
	find_refresh(app, d)
}

find_close :: proc(app: ^App) {
	f := &app.find
	f.open = false
	f.in_selection = false
	if d := doc_by_id(app, f.doc); d != nil { find_result_clear(&d.find) }
	focus_editor(app)
}

// The matches found again when they may have changed (the needle, a switch, the text).
find_refresh :: proc(app: ^App, d: ^Doc) {
	f := &app.find
	if !f.open || d == nil || d.version == nil { return }
	needle := ui.line_edit_string(&f.needle)
	opts := [4]bool{f.regex, f.match_case, f.whole_word, f.in_selection}
	if f.doc == d.id && f.asked == needle && f.asked_opts == opts && f.asked_rev == d.revision { return }
	if f.doc != d.id { if old := doc_by_id(app, f.doc); old != nil { find_result_clear(&old.find) } }
	context.allocator = runtime.heap_allocator()
	delete(f.asked)
	f.asked = strings.clone(needle)
	f.asked_opts, f.asked_rev, f.doc = opts, d.revision, d.id
	if f.stop != nil { sync.atomic_store(f.stop, true) }
	f.stop = nil
	f.serial += 1
	if needle == "" {
		find_result_clear(&d.find)
		f.error = false
		return
	}
	j := new(Find_Job)
	j^ = {app = app, id = d.id, serial = f.serial, revision = d.revision, version = text.retain(d.version), options = {needle = strings.clone(needle), regex = f.regex, match_case = f.match_case, whole_word = f.whole_word}}
	j.stop = new(bool)
	f.stop = j.stop
	if f.in_selection { append(&j.scope, ..f.scope[:]) }
	d.find.busy = true
	if !tasks.add(&app.bg, find_run, j, {urgent = true}) { find_job_free(j) }
}

Find_Job :: struct {
	app:     ^App,
	id:      u32,
	serial:  u64,
	revision: u64,
	version: ^text.Version,
	options: text.Find_Options,   // (its needle: heap)
	scope:   [dynamic]text.Range,
	stop:    ^bool,               // (heap; freed with the job)
	ranges:  [dynamic]text.Range,
	error:   bool,
}

@(private = "file")
find_job_free :: proc(j: ^Find_Job) {
	context.allocator = runtime.heap_allocator()
	text.release(j.version)
	delete(j.options.needle)
	delete(j.scope)
	delete(j.ranges)
	free(j.stop)
	free(j)
}

@(private = "file")
find_run :: proc(data: rawptr) {
	j := (^Find_Job)(data)
	context.allocator = runtime.heap_allocator()
	f, err := text.finder_make(j.options)
	if err != .None {
		j.error = true
	} else {
		text.find_all(j.version, &f, &j.ranges, j.stop)
		text.finder_destroy(&f)
		if len(j.scope) > 0 {
			kept := 0
			for r in j.ranges {
				inside := false
				for s in j.scope { if !text.pos_less(r.from, s.from) && !text.pos_less(s.to, r.to) { inside = true; break } }
				if inside { j.ranges[kept] = r; kept += 1 }
			}
			resize(&j.ranges, kept)
		}
	}
	if !ui.post(&j.app.main.state, find_done, j) { find_job_free(j) }
}

@(private = "file")
find_done :: proc(data: rawptr, _: u64) {
	j := (^Find_Job)(data)
	defer find_job_free(j)
	app := j.app
	f := &app.find
	if j.serial != f.serial { return }
	if f.stop == j.stop { f.stop = nil }
	d := doc_by_id(app, j.id)
	if d == nil { return }
	f.error = j.error
	r := &d.find
	clear(&r.ranges)
	append(&r.ranges, ..j.ranges[:])
	r.busy = false
	r.revision = j.revision
	r.full = len(r.ranges) >= text.FIND_MAX
	// the current match: the first at or after the caret
	r.current = -1
	if len(r.ranges) > 0 {
		head := sel_lo(doc_primary(d))
		r.current = 0
		for m, i in r.ranges { if !text.pos_less(m.from, head) { r.current = i; break } }
	}
	host.host_settle(&app.main)
}

// The first match on a line or after it (-1: none), for the rows drawn.
find_first_on :: proc(d: ^Doc, line: int) -> int {
	rs := d.find.ranges[:]
	lo, hi := 0, len(rs)
	for lo < hi {
		mid := (lo + hi) / 2
		if rs[mid].to.line < line { lo = mid + 1 } else { hi = mid }
	}
	return lo < len(rs) ? lo : -1
}

// F3, Shift+F3, Enter in the bar: the next match after the caret (or before it), selected and brought into view.
find_step :: proc(app: ^App, dir: int) {
	d := current_doc(app)
	if d == nil { return }
	if !app.find.open { find_open(app, false); return }
	r := &d.find
	if len(r.ranges) == 0 { return }
	p := doc_primary(d)
	i := -1
	if dir > 0 {
		for m, k in r.ranges { if text.pos_less(sel_lo(p), m.from) || (sel_empty(p) && m.from == p.head) { i = k; break } }
		if i < 0 { i = 0 }
	} else {
		#reverse for m, k in r.ranges { if text.pos_less(m.from, sel_lo(p)) { i = k; break } }
		if i < 0 { i = len(r.ranges) - 1 }
	}
	find_select(app, d, i)
}

@(private = "file")
find_select :: proc(app: ^App, d: ^Doc, i: int) {
	r := &d.find
	if i < 0 || i >= len(r.ranges) { return }
	r.current = i
	m := r.ranges[i]
	clear(&d.sels)
	append(&d.sels, Sel{anchor = m.from, head = m.to, cells = -1})
	d.primary = 0
	d.go_to = m.from
	d.center = true
}

// The current match replaced, then the next one selected.
find_replace_one :: proc(app: ^App) {
	d := current_doc(app)
	f := &app.find
	// (matches of a version before this one are places of another text: the find under way gives this one's)
	if d == nil || len(d.find.ranges) == 0 || d.find.revision != d.revision { return }
	i := d.find.current
	if i < 0 { find_step(app, 1); return }
	m := d.find.ranges[i]
	p := doc_primary(d)
	if sel_lo(p) != m.from || sel_hi(p) != m.to { find_select(app, d, i); return }
	finder, err := text.finder_make({needle = ui.line_edit_string(&f.needle), regex = f.regex, match_case = f.match_case, whole_word = f.whole_word})
	defer text.finder_destroy(&finder)
	if err != .None { return }
	with := text.replacement(&finder, text.line(d.version, m.from.line), m.from.col, m.to.col, ui.line_edit_string(&f.with), context.temp_allocator)
	if doc_apply(d, {{m.from, m.to, with}}, .Other) {
		after_command(app, d)
		d.find.current = i
	}
}

// Every match replaced, by a worker; the new version comes back as one edit.
find_replace_all :: proc(app: ^App) {
	d := current_doc(app)
	f := &app.find
	if d == nil || len(d.find.ranges) == 0 || !doc_writable(d) { return }
	if d.find.revision != d.revision { say(app, tr("The matches are being found again: replace once they are")); return }
	context.allocator = runtime.heap_allocator()
	j := new(Replace_Job)
	j^ = {app = app, id = d.id, revision = d.revision, version = text.retain(d.version), with = strings.clone(ui.line_edit_string(&f.with)),
		options = {needle = strings.clone(ui.line_edit_string(&f.needle)), regex = f.regex, match_case = f.match_case, whole_word = f.whole_word}}
	append(&j.ranges, ..d.find.ranges[:])
	if !tasks.add(&app.bg, replace_run, j, {urgent = true}) { replace_job_free(j) }
}

Replace_Job :: struct {
	app:      ^App,
	id:       u32,
	revision: u64,
	version:  ^text.Version,
	options:  text.Find_Options,
	with:     string,
	ranges:   [dynamic]text.Range,
	result:   ^text.Version,
}

@(private = "file")
replace_job_free :: proc(j: ^Replace_Job) {
	context.allocator = runtime.heap_allocator()
	text.release(j.version)
	text.release(j.result)
	delete(j.options.needle)
	delete(j.with)
	delete(j.ranges)
	free(j)
}

@(private = "file")
replace_run :: proc(data: rawptr) {
	j := (^Replace_Job)(data)
	context.allocator = runtime.heap_allocator()
	f, err := text.finder_make(j.options)
	if err == .None {
		edits := make([]text.Edit, len(j.ranges), context.temp_allocator)
		for r, i in j.ranges {
			edits[i] = {r.from, r.to, text.replacement(&f, text.line(j.version, r.from.line), r.from.col, r.to.col, j.with, context.temp_allocator)}
		}
		j.result = text.replace_many(j.version, edits)
		text.finder_destroy(&f)
	}
	if !ui.post(&j.app.main.state, replace_done, j) { replace_job_free(j) }
}

@(private = "file")
replace_done :: proc(data: rawptr, _: u64) {
	j := (^Replace_Job)(data)
	defer replace_job_free(j)
	d := doc_by_id(j.app, j.id)
	if d == nil || j.result == nil { return }
	if d.revision != j.revision { say(j.app, tr("The text changed meanwhile: nothing was replaced")); return }
	n := len(j.ranges)
	doc_take_version(d, j.result)
	after_command(j.app, d)
	say(j.app, tr("%d replaced"), n)
}

////////////////////////////////
// The bar

// The bar over the current document's text. Its fields start at the text's column (the margin's width less the
// replace's chevron): what is found reads under what is typed. The switches are inside the field, as small toggles.
find_bar_build :: proc(app: ^App, d: ^Doc) {
	f := &app.find
	if !f.open { return }
	em := ui.font_size()
	before := ui.line_edit_string(&f.needle)
	h := ui.dense(em * 2.0)
	btn := em * 1.7
	lead := max(d.view.gutter_w + d.view.pad - btn - em * 0.25, em * 0.5)
	ui.next({width = ui.fill(), height = ui.children_sum(), bg = ui.color("background")})
	if ui.column(id = "###find_bar") {
		// (the field as wide as the pane leaves it beside the count and the arrows, 26 ems at most)
		room := ui.parent_box().size.x
		if room <= 0 { room = em * 60 }
		field_w := clamp(room - lead - btn - em * 11, em * 9, em * 26)
		ui.space(ui.SPACE_1)
		changed := false
		ui.next({width = ui.fill(), height = ui.px(h)})
		if ui.row(.Center) {
			ui.spacer(ui.px(lead), exact = true)
			ui.next({width = ui.px(btn), height = ui.px(btn), radius = em * 0.3})
			if ui.button("find_more", icon = f.replace ? lucide.CHEVRON_DOWN : lucide.CHEVRON_RIGHT, o = {face = .Ghost, tip = f.replace ? tr("Hide the replacement") : tr("Replace (Ctrl+H)"), icon_font = ui.lucide_icons()}).clicked { f.replace = !f.replace }
			ui.spacer(ui.px(em * 0.25), exact = true)
			ui.next({width = ui.px(field_w), height = ui.px(h), radius = em * 0.35})
			if ui.input_frame("###find_frame") {
				ui.spacer(ui.px(em * 0.4), exact = true)
				ui.next({width = ui.fill(), height = ui.pct(1), text_align = .Left})
				res: ui.Edit_Result
				if ui.tags("bare") { res = ui.line_edit("###find_needle", &f.needle, {placeholder = tr("Find"), placeholder_focused = true}) }
				if f.focus { ui.set_focus(res.box.key); f.focus = false }
				if ui.focus_key() == res.box.key {
					if ui.key_press(.Return) { find_step(app, 1) }
					if ui.key_press(.Return, {.Shift}) { find_step(app, -1) }
				}
				toggle :: proc(id, icon, tip: string, on: ^bool) -> bool {
					em := ui.font_size()
					ui.next({width = ui.px(em * 1.6), height = ui.px(em * 1.6), radius = em * 0.25})
					if ui.button(id, icon = icon, o = {face = .Ghost, tip = tip, icon_font = ui.lucide_icons(), lit = on^}).clicked { on^ = !on^; return true }
					return false
				}
				changed |= toggle("find_case", lucide.CASE_SENSITIVE, tr("Match the case (Alt+C)"), &f.match_case)
				changed |= toggle("find_word", lucide.WHOLE_WORD, tr("Whole words (Alt+W)"), &f.whole_word)
				changed |= toggle("find_regex", lucide.REGEX, tr("A pattern (Alt+R)"), &f.regex)
				if toggle("find_sel", lucide.SQUARE_DASHED_TEXT, tr("Inside the selection (Alt+L)"), &f.in_selection) { scope_take(app, d); changed = true }
				ui.spacer(ui.px(em * 0.2), exact = true)
			}
			if ui.key_press(.C, {.Alt}) { f.match_case = !f.match_case; changed = true }
			if ui.key_press(.W, {.Alt}) { f.whole_word = !f.whole_word; changed = true }
			if ui.key_press(.R, {.Alt}) { f.regex = !f.regex; changed = true }
			if ui.key_press(.L, {.Alt}) { f.in_selection = !f.in_selection; scope_take(app, d); changed = true }
			ui.space(ui.SPACE_2)
			r := &d.find
			count: string
			tag := ""
			switch {
			case f.error:                       count, tag = tr("Not a pattern"), "bad"
			case ui.line_edit_string(&f.needle) == "": count = ""
			case r.busy && len(r.ranges) == 0:  count, tag = "…", "weak"
			case len(r.ranges) == 0:            count, tag = tr("No results"), "warn"
			case:                               count = fmt.tprintf(tr("%d of %d%s"), r.current + 1, len(r.ranges), r.full ? "+" : "")
			}
			ui.next({width = ui.text_size(), height = ui.pct(1)})
			if ui.tags(tag) { ui.label(fmt.tprintf("%s###find_count", count)) }
			ui.space(ui.SPACE_1)
			nav :: proc(id, icon, tip: string) -> bool {
				em := ui.font_size()
				ui.next({width = ui.px(em * 1.7), height = ui.px(em * 1.7), radius = em * 0.3})
				return ui.button(id, icon = icon, o = {face = .Ghost, tip = tip, icon_font = ui.lucide_icons()}).clicked
			}
			if nav("find_prev", lucide.ARROW_UP, ui.command_tip(ACTIONS[.Find_Previous])) { find_step(app, -1) }
			if nav("find_next", lucide.ARROW_DOWN, ui.command_tip(ACTIONS[.Find_Next])) { find_step(app, 1) }
			ui.spacer(ui.fill())
			if nav("find_close", lucide.X, ui.key_tip(tr("Close"), {.Escape, {}})) { find_close(app) }
			ui.space(ui.SPACE_2)
		}
		if changed { f.asked_rev = 0 }
		if f.replace {
			ui.space(ui.SPACE_1)
			ui.next({width = ui.fill(), height = ui.px(h)})
			if ui.row(.Center) {
				ui.spacer(ui.px(lead + btn + em * 0.25), exact = true)
				ui.next({width = ui.px(field_w), height = ui.px(h), radius = em * 0.35})
				wres := ui.line_edit("###find_with", &f.with, {placeholder = f.regex ? tr("Replace with ($1 a group)") : tr("Replace with")})
				if ui.focus_key() == wres.box.key && ui.key_press(.Return) { find_replace_one(app) }
				ui.space(ui.SPACE_2)
				ui.next({height = ui.px(em * 1.7), radius = em * 0.3})
				if ui.button("replace_one", tr("Replace"), o = {disabled = !doc_writable(d), tip = tr("The current match, then the next (Enter)")}).clicked { find_replace_one(app) }
				ui.space(ui.SPACE_1)
				ui.next({height = ui.px(em * 1.7), radius = em * 0.3})
				if ui.button("replace_all", tr("Replace all"), o = {disabled = !doc_writable(d), tip = tr("Every match, as one undo step")}).clicked { find_replace_all(app) }
			}
		}
		ui.space(ui.SPACE_1)
	}
	ui.hline(ui.fill())
	if ui.line_edit_string(&f.needle) != before { f.asked_rev = 0 }
	if ui.key_press(.Escape) { find_close(app) }
	find_refresh(app, d)
}

// "Inside the selection" turned on: the selections now are where the find looks.
@(private = "file")
scope_take :: proc(app: ^App, d: ^Doc) {
	f := &app.find
	clear(&f.scope)
	if !f.in_selection { return }
	for s in d.sels { if !sel_empty(s) { append(&f.scope, text.Range{sel_lo(s), sel_hi(s)}) } }
	if len(f.scope) == 0 { f.in_selection = false }
}
