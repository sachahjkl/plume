package plume

// Find in the folder's files, a panel of the dock (src/md/features/find-in-files.md). A worker lists the files (git's
// list of the repository's files when the folder is in one: what .gitignore leaves out is left out; else a walk that
// skips hidden folders), reads each, and finds the needle line by line (text.find_in_line). It posts what it found as it
// goes; a newer find stops it. A click on a match opens its file at its place.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import fsx "gt:fsx"
import host "gt:host"
import lucide "gt:lucide"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

// Files larger than this are not searched; matches past this count are not listed.
SEARCH_FILE_MAX :: 8 * 1024 * 1024
SEARCH_MATCH_MAX :: 20_000
// The matches a batch posts at most.
SEARCH_BATCH :: 500

Search_Hit :: struct {
	path:  string,   // (heap; the file row's, shared by its matches: the row of the file owns it)
	line:  int,
	from, to: int,
	text:  string,   // the line, cut to SEARCH_LINE_SHOWN bytes around the match (heap)
	file:  bool,     // the row of a file: its path and its count
	count: int,
}

SEARCH_LINE_SHOWN :: 200

Search_Panel :: struct {
	needle:   ui.Line_Edit,
	regex, match_case, whole_word: bool,
	hits:     [dynamic]Search_Hit,
	ids:      [dynamic]u64,
	version:  u64,
	serial:   u64,
	stop:     ^bool,
	busy:     bool,
	files:    int,       // the files with a match
	error:    bool,
	focus:    bool,
	vl:       ui.Virtual_List,
}

search_destroy :: proc(s: ^Search_Panel) {
	ui.line_edit_destroy(&s.needle)
	hits_clear(s)
	delete(s.hits)
	delete(s.ids)
	ui.vlist_destroy(&s.vl)
	if s.stop != nil { sync.atomic_store(s.stop, true) }
}

@(private = "file")
hits_clear :: proc(s: ^Search_Panel) {
	context.allocator = runtime.heap_allocator()
	for h in s.hits {
		delete(h.text)
		if h.file { delete(h.path) }
	}
	clear(&s.hits)
	clear(&s.ids)
	s.files = 0
	s.version += 1
}

// Ctrl+Shift+F: the panel shown, its field with the keyboard (the selection's text in it).
search_open :: proc(app: ^App) {
	s := &app.search
	if app.folder == "" {
		if d := current_doc(app); d != nil && d.path != "" { folder_set(app, filepath.dir(d.path)) }
	}
	ui.view_open(&app.views, VIEW_SEARCH, app)
	if d := current_doc(app); d != nil && d.version != nil {
		p := doc_primary(d)
		if !sel_empty(p) && sel_lo(p).line == sel_hi(p).line {
			ui.line_edit_set(&s.needle, text.text_between(d.version, sel_lo(p), sel_hi(p), context.temp_allocator))
		}
	}
	ui.line_edit_select_all(&s.needle)
	s.focus = true
}

// The find started again (Enter in the field, a switch).
search_start :: proc(app: ^App) {
	s := &app.search
	if s.stop != nil { sync.atomic_store(s.stop, true) }
	s.stop = nil
	hits_clear(s)
	s.serial += 1
	s.error = false
	needle := ui.line_edit_string(&s.needle)
	if needle == "" || app.folder == "" { s.busy = false; return }
	context.allocator = runtime.heap_allocator()
	j := new(Search_Job)
	j^ = {app = app, serial = s.serial, folder = strings.clone(app.folder), options = {needle = strings.clone(needle), regex = s.regex, match_case = s.match_case, whole_word = s.whole_word}}
	j.stop = new(bool)
	s.stop = j.stop
	s.busy = true
	if !tasks.add(&app.bg, search_run, j) { s.busy = false; search_job_free(j) }
}

Search_Job :: struct {
	app:     ^App,
	serial:  u64,
	folder:  string,
	options: text.Find_Options,
	stop:    ^bool,   // (heap: the last batch frees it)
}

@(private = "file")
search_job_free :: proc(j: ^Search_Job) {
	context.allocator = runtime.heap_allocator()
	delete(j.folder)
	delete(j.options.needle)
	free(j.stop)
	free(j)
}

Search_Batch :: struct {
	app:    ^App,
	serial: u64,
	hits:   [dynamic]Search_Hit,
	done:   bool,
	error:  bool,
}

@(private = "file")
search_run :: proc(data: rawptr) {
	j := (^Search_Job)(data)
	context.allocator = runtime.heap_allocator()
	defer search_job_free(j)
	f, err := text.finder_make(j.options)
	if err != .None {
		b := new(Search_Batch)
		b^ = {app = j.app, serial = j.serial, done = true, error = true}
		if !ui.post(&j.app.main.state, search_batch_done, b) { free(b) }
		return
	}
	defer text.finder_destroy(&f)
	files := search_files(j.folder)
	batch := new(Search_Batch)
	batch^ = {app = j.app, serial = j.serial}
	total := 0
	found := make([dynamic]text.Range, context.temp_allocator)
	for path in files {
		if sync.atomic_load(j.stop) { break }
		size, _, ok := fsx.stat(path)
		if !ok || size > SEARCH_FILE_MAX || size == 0 { continue }
		bytes, read_ok := fsx.read_all(path, context.temp_allocator)
		if !read_ok { continue }
		decoded, _, _, derr := text.decode(bytes, context.temp_allocator)
		if derr != .None { continue }
		file_path := ""
		line_no := 0
		rest := decoded
		for len(rest) > 0 || line_no == 0 {
			i := strings.index_byte(rest, '\n')
			l := i < 0 ? rest : rest[:i]
			clear(&found)
			text.find_in_line(&f, line_no, l, &found)
			for r in found {
				if file_path == "" {
					file_path = strings.clone(path)
					append(&batch.hits, Search_Hit{path = file_path, file = true})
				}
				a := max(r.from.col - 60, 0)
				z := min(len(l), a + SEARCH_LINE_SHOWN)
				for a > 0 && (l[a] & 0xc0) == 0x80 { a -= 1 }
				for z < len(l) && (l[z] & 0xc0) == 0x80 { z += 1 }
				shown := strings.trim_left_space(l[a:z])
				cut := len(l[a:z]) - len(shown)
				append(&batch.hits, Search_Hit{path = file_path, line = line_no, from = r.from.col - a - cut, to = r.to.col - a - cut, text = strings.clone(shown)})
				total += 1
			}
			if i < 0 { break }
			rest = rest[i + 1:]
			line_no += 1
			if total >= SEARCH_MATCH_MAX { break }
		}
		free_all(context.temp_allocator)
		found = make([dynamic]text.Range, context.temp_allocator)
		if len(batch.hits) >= SEARCH_BATCH {
			if !ui.post(&j.app.main.state, search_batch_done, batch) { batch_free(batch) }
			batch = new(Search_Batch)
			batch^ = {app = j.app, serial = j.serial}
		}
		if total >= SEARCH_MATCH_MAX { break }
	}
	for p in files { delete(p) }
	delete(files)
	batch.done = true
	if !ui.post(&j.app.main.state, search_batch_done, batch) { batch_free(batch) }
}

@(private = "file")
batch_free :: proc(b: ^Search_Batch) {
	context.allocator = runtime.heap_allocator()
	for h in b.hits { delete(h.text); if h.file { delete(h.path) } }
	delete(b.hits)
	free(b)
}

// The files of a folder: git's list when it is a repository's (the files it tracks and those it does not ignore), else
// (no repository, or git lists nothing) a walk that skips hidden folders. (heap)
search_files :: proc(folder: string) -> [dynamic]string {
	out := make([dynamic]string)
	state, stdout, _, err := os.process_exec({working_dir = folder, command = {"git", GIT_SAFE[0], GIT_SAFE[1], "ls-files", "-co", "--exclude-standard"}}, context.temp_allocator)
	if err == nil && state.success {
		for line in strings.split_lines(string(stdout), context.temp_allocator) {
			// (git writes '/' on every system, and "\r\n" may end its lines on Windows: the path made the system's)
			name := strings.trim_right(line, "\r")
			if name == "" { continue }
			append(&out, path_join({folder, name}, context.allocator))
		}
		// (no file at all: a repository above the folder that leaves it out, as a home folder kept in git with "*"
		// ignored; the folder's own files are walked)
		if len(out) > 0 { return out }
	}
	walk :: proc(dir: string, out: ^[dynamic]string, depth: int) {
		if depth > 32 { return }
		entries, rerr := fsx.read_folder(dir, context.temp_allocator)
		if rerr != nil { return }
		for e in entries {
			// (a name that starts with a dot is hidden on every system: Windows marks only by an attribute)
			if e.hidden || strings.has_prefix(e.name, ".") || e.name == "node_modules" { continue }
			path := path_join({dir, e.name}, context.allocator)
			#partial switch e.kind {
			case .Directory: walk(path, out, depth + 1); delete(path)
			case .File:      append(out, path)
			case:            delete(path)
			}
		}
	}
	walk(folder, &out, 0)
	return out
}

@(private = "file")
search_batch_done :: proc(data: rawptr, _: u64) {
	b := (^Search_Batch)(data)
	app := b.app
	s := &app.search
	if b.serial != s.serial { batch_free(b); return }
	for h in b.hits {
		append(&s.hits, h)
		append(&s.ids, u64(len(s.hits)))
		if h.file { s.files += 1 }
	}
	// (the file rows count their matches)
	clear(&b.hits)
	batch_free(b)
	file := -1
	for &h, i in s.hits {
		if h.file { file = i; h.count = 0; continue }
		if file >= 0 { s.hits[file].count += 1 }
	}
	if b.done { s.busy = false; s.stop = nil }
	s.error = b.error
	s.version += 1
	host.host_settle(&app.main)
}

// The panel: its title row, the field and its switches, what was found.
search_view :: proc(v: ^ui.View, app: ^App) {
	s := &app.search
	em := ui.font_size()
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
	if ui.column(id = "###search") {
		if side_header("###search_head", tr("Find in files")) {
			if s.busy && side_act("search_stop", lucide.SQUARE, tr("Stop")) { search_stop(app) }
			if side_act("search_again", lucide.REFRESH_CW, tr("Find again")) { search_start(app) }
			if side_act("search_clear", lucide.X, tr("Clear")) { ui.line_edit_clear(&s.needle); search_start(app) }
		}
		side_header_end()
		ui.next({width = ui.fill(), height = ui.children_sum()})
		if ui.row(.Center) {
			ui.space(ui.SPACE_2)
			ui.next({width = ui.fill()})
			res := ui.line_edit("###search_needle", &s.needle, {placeholder = tr("Find in the folder's files"), placeholder_focused = true})
			if s.focus { ui.set_focus(res.box.key); s.focus = false }
			if res.committed || (ui.focus_key() == res.box.key && ui.key_press(.Return)) { search_start(app) }
			toggle :: proc(id, icon, tip: string, on: ^bool) -> bool {
				if ui.button(id, icon = icon, o = {tip = tip, icon_font = ui.lucide_icons(), lit = on^}).clicked { on^ = !on^; return true }
				return false
			}
			if toggle("search_case", lucide.CASE_SENSITIVE, tr("Match the case"), &s.match_case) { search_start(app) }
			if toggle("search_word", lucide.WHOLE_WORD, tr("Whole words"), &s.whole_word) { search_start(app) }
			if toggle("search_regex", lucide.REGEX, tr("A pattern"), &s.regex) { search_start(app) }
			ui.space(ui.SPACE_1)
		}
		ui.next({width = ui.fill(), height = ui.px(em * 1.8)})
		if ui.row(.Center) {
			ui.space(ui.SPACE_2)
			words: string
			matches := len(s.hits) - s.files
			switch {
			case s.error:                 words = tr("Not a pattern")
			case s.busy:                  words = fmt.tprintf(tr("%d found so far…"), matches)
			case ui.line_edit_string(&s.needle) == "": words = app.folder != "" ? filepath.base(app.folder) : ""
			case matches == 0:            words = tr("No results")
			case:                         words = fmt.tprintf(tr("%d in %d files"), matches, s.files)
			}
			if ui.tags(s.error ? "bad" : "weak") { ui.label(fmt.tprintf("%s###search_count", words)) }
		}
		ui.next({width = ui.fill(), height = ui.fill()})
		if rows, ok := ui.vlist("###search_list", &s.vl, s.ids[:], nil, nil, s.version); ok {
			mono := ui.text_face(.Mono)
			for i in rows.first ..< rows.last {
				h := s.hits[i]
				ui.next({width = ui.fill(), height = ui.px(ui.dense(em * 1.6))})
				row := ui.list_row(&s.vl, i, "", true)
				if ui.parent(row.box) {
					ui.next({width = ui.fill(), height = ui.pct(1)})
					if ui.row(.Center) {
						if h.file {
							ui.space(ui.SPACE_2)
							rel, _ := filepath.rel(app.folder, h.path, context.temp_allocator)
							ui.next({width = ui.fill()})
							if ui.tags("bright") { ui.label(fmt.tprintf("%s###sf%d", rel, i)) }
							if ui.tags("weak") { ui.label(fmt.tprintf("%d###sc%d", h.count, i)) }
							ui.space(ui.SPACE_2)
						} else {
							ui.spacer(ui.px(em * 1.4), exact = true)
							ui.next({width = ui.px(em * 3), text_align = .Right})
							if ui.tags("weak") { ui.label(fmt.tprintf("%d###sl%d", h.line + 1, i)) }
							ui.space(ui.SPACE_1)
							ui.next({width = ui.fill(), font = mono})
							ui.label(fmt.tprintf("%s###st%d", h.text, i))
						}
					}
				}
				if (row.clicked) && !h.file { open_request(app, {path = h.path, line = h.line + 1, col = 1}); search_select(app, h) }
			}
		}
	}
}

// The match opened selected in its tab.
@(private = "file")
search_select :: proc(app: ^App, h: Search_Hit) {
	d := doc_by_path(app, h.path)
	if d == nil { return }
	// (the column of the shown line is not the file's when the line was cut: the find of the tab finds it again)
	if d.version != nil && h.line < text.line_count(d.version) {
		l := text.line(d.version, h.line)
		needle := h.text[max(h.from, 0):min(h.to, len(h.text))]
		if i := strings.index(l, needle); i >= 0 {
			clear(&d.sels)
			append(&d.sels, Sel{anchor = {h.line, i}, head = {h.line, i + len(needle)}, cells = -1})
			d.primary = 0
		}
	}
}

// The find under way stopped (what was found stays).
search_stop :: proc(app: ^App) {
	s := &app.search
	if s.stop != nil { sync.atomic_store(s.stop, true) }
	s.stop = nil
	s.busy = false
	s.serial += 1
}
