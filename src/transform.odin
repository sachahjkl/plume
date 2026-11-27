package plume

// The commands that read the whole text (sort the lines, convert the indentation, select every same text) run on a
// worker: the interface's thread never goes over a file. The worker gets the version shown (held) and the selections;
// its answer is taken only if the text did not change meanwhile, as one undo step.

import "base:runtime"
import "core:slice"
import "core:strings"
import host "gt:host"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

Transform_Kind :: enum u8 { Sort, Indent_Spaces, Indent_Tabs, Matches }

Transform :: struct {
	app:      ^App,
	id:       u32,
	kind:     Transform_Kind,
	revision: u64,
	version:  ^text.Version,     // (held)
	first, last: int,            // Sort: the lines
	tab:      int,
	needle:   string,            // Matches (heap)
	result:   ^text.Version,     // Sort, Indent (held)
	ranges:   [dynamic]text.Range,
}

transform_ask :: proc(app: ^App, d: ^Doc, kind: Transform_Kind, first := 0, last := 0, needle := "") {
	if d.version == nil { return }
	context.allocator = runtime.heap_allocator()
	j := new(Transform)
	j^ = {app = app, id = d.id, kind = kind, revision = d.revision, version = text.retain(d.version), first = first, last = last, tab = d_tab(app, d), needle = strings.clone(needle)}
	if !tasks.add(&app.bg, transform_run, j, {urgent = true}) { transform_free(j) }
}

@(private = "file")
transform_free :: proc(j: ^Transform) {
	context.allocator = runtime.heap_allocator()
	text.release(j.version)
	text.release(j.result)
	delete(j.needle)
	delete(j.ranges)
	free(j)
}

@(private = "file")
transform_run :: proc(data: rawptr) {
	j := (^Transform)(data)
	context.allocator = runtime.heap_allocator()
	v := j.version
	switch j.kind {
	case .Sort:
		lines := make([]string, j.last - j.first + 1, context.temp_allocator)
		for i in j.first ..= j.last { lines[i - j.first] = text.line(v, i) }
		slice.sort(lines)
		joined := strings.join(lines, "\n", context.temp_allocator)
		j.result, _ = text.replace(v, {j.first, 0}, {j.last, len(text.line(v, j.last))}, joined)
	case .Indent_Spaces, .Indent_Tabs:
		edits := make([dynamic]text.Edit, context.temp_allocator)
		n := text.line_count(v)
		for i in 0 ..< n {
			l := text.line(v, i)
			cells, bytes := text.indent_of(l, j.tab)
			if bytes == 0 { continue }
			want: string
			if j.kind == .Indent_Spaces {
				want = strings.repeat(" ", cells, context.temp_allocator)
			} else {
				want = strings.concatenate({strings.repeat("\t", cells / j.tab, context.temp_allocator), strings.repeat(" ", cells % j.tab, context.temp_allocator)}, context.temp_allocator)
			}
			if want != l[:bytes] { append(&edits, text.Edit{{i, 0}, {i, bytes}, want}) }
		}
		if len(edits) > 0 { j.result = text.replace_many(v, edits[:]) }
	case .Matches:
		f, err := text.finder_make({needle = j.needle, match_case = true})
		if err == .None {
			text.find_all(v, &f, &j.ranges)
			text.finder_destroy(&f)
		}
	}
	if !ui.post(&j.app.main.state, transform_done, j) { transform_free(j) }
}

@(private = "file")
transform_done :: proc(data: rawptr, _: u64) {
	j := (^Transform)(data)
	defer transform_free(j)
	app := j.app
	d := doc_by_id(app, j.id)
	if d == nil { return }
	if d.revision != j.revision { say(app, tr("The text changed meanwhile: nothing was done")); return }
	switch j.kind {
	case .Sort:
		doc_take_version(d, j.result)
		clear(&d.sels)
		append(&d.sels, Sel{anchor = {j.first, 0}, head = {j.last, len(text.line(d.version, j.last))}, cells = -1})
		d.primary = 0
		after_command(app, d)
	case .Indent_Spaces, .Indent_Tabs:
		if j.result == nil { return }
		doc_take_version(d, j.result)
		after_command(app, d)
	case .Matches:
		if len(j.ranges) == 0 { return }
		clear(&d.sels)
		for r in j.ranges { append(&d.sels, Sel{anchor = r.from, head = r.to, cells = -1}) }
		d.primary = 0
		sels_normalize(d)
		app.follow_caret = true
	}
	host.host_settle(&app.main)
}
