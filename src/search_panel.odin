package plume

// Find in the folder's files (src/md/features/find-in-files.md): a bar above the status bar asks the question, the answer is the document
// "Find results", read only, filled as a worker finds. The worker lists the files (git's list of the repository's files
// when the folder is in one: what .gitignore leaves out is left out; else a walk that skips hidden folders), reads each,
// finds the needle line by line (text.find_in_line), and posts the results' text with the lines around each match; the
// interface's thread appends it at the document's end. A newer find stops it and starts the document again.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import fsx "gt:fsx"
import host "gt:host"
import i18n "gt:i18n"
import lucide "gt:lucide"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

// Files larger than this are not searched; matches past this count are not written.
SEARCH_FILE_MAX :: 8 * 1024 * 1024
SEARCH_MATCH_MAX :: 20_000
// The bytes of results a batch posts at most (then it posts at the end of its file).
SEARCH_BATCH_BYTES :: 64 * 1024
// The width of a line's number in the results: "  1234: the line".
SEARCH_NUMBER_WIDTH :: 6
// A line longer than this is cut in the results (a minified file's line).
SEARCH_LINE_MOST :: 400

Search_Panel :: struct {
	needle:   ui.Line_Edit,
	regex, match_case, whole_word: bool,
	serial:   u64,
	stop:     ^bool,
	busy:     bool,
	matches:  int,
	files:    int,       // the files with a match
	searched: int,       // the files read
	error:    bool,
	focus:    bool,
	doc:      u32,       // the "Find results" document (0: none yet)
	open:     bool,      // the bar is shown (above the status bar)
}

search_destroy :: proc(s: ^Search_Panel) {
	ui.line_edit_destroy(&s.needle)
	if s.stop != nil { sync.atomic_store(s.stop, true) }
}

// Ctrl+Shift+F: the panel shown, its field with the keyboard (the selection's text in it).
search_open :: proc(app: ^App) {
	s := &app.search
	if app.folder == "" {
		if d := current_doc(app); d != nil && d.path != "" { folder_set(app, filepath.dir(d.path)) }
	}
	s.open = true
	if d := current_doc(app); d != nil && d.version != nil && !d.results {
		p := doc_primary(d)
		if !sel_empty(p) && sel_lo(p).line == sel_hi(p).line {
			ui.line_edit_set(&s.needle, text.text_between(d.version, sel_lo(p), sel_hi(p), context.temp_allocator))
		}
	}
	ui.line_edit_select_all(&s.needle)
	s.focus = true
}

// The results' document, made when there is none; its text emptied.
@(private = "file")
results_doc :: proc(app: ^App) -> ^Doc {
	s := &app.search
	d := doc_by_id(app, s.doc)
	if d == nil {
		d = doc_untitled(app)
		d.results, d.read_only = true, true
		context.allocator = runtime.heap_allocator()
		delete(d.title)
		d.title = strings.clone(i18n.tr("Find results"))
		s.doc = d.id
	}
	empty := text.from_text("")
	doc_set_version(d, empty, true)
	text.release(empty)
	find_result_clear(&d.find)
	return d
}

// The find started again (Enter in the field, a switch).
search_start :: proc(app: ^App) {
	s := &app.search
	if s.stop != nil { sync.atomic_store(s.stop, true) }
	s.stop = nil
	s.serial += 1
	s.error, s.matches, s.files, s.searched = false, 0, 0, 0
	needle := ui.line_edit_string(&s.needle)
	if needle == "" || app.folder == "" { s.busy = false; return }
	d := results_doc(app)
	ui.dock_activate(&app.dock, d.id)
	app.current = d.id
	context.allocator = runtime.heap_allocator()
	j := new(Search_Job)
	j^ = {app = app, serial = s.serial, folder = strings.clone(app.folder), context_lines = app.settings.find_context,
		options = {needle = strings.clone(needle), regex = s.regex, match_case = s.match_case, whole_word = s.whole_word}}
	j.stop = new(bool)
	s.stop = j.stop
	s.busy = true
	if !tasks.add(&app.bg, search_run, j) { s.busy = false; search_job_free(j) }
}

Search_Job :: struct {
	app:           ^App,
	serial:        u64,
	folder:        string,
	context_lines: int,
	options:       text.Find_Options,
	stop:          ^bool,   // (heap: the job frees it)
}

@(private = "file")
search_job_free :: proc(j: ^Search_Job) {
	context.allocator = runtime.heap_allocator()
	delete(j.folder)
	delete(j.options.needle)
	free(j.stop)
	free(j)
}

// A piece of the results' text, its matches as places in it (lines from the piece's first) and in their files.
Search_Batch :: struct {
	app:     ^App,
	serial:  u64,
	body:    strings.Builder,
	lines:   int,                   // the piece's line breaks
	ranges:  [dynamic]text.Range,   // in the piece
	places:  [dynamic]Found_Place,  // the matches in their files (paths owned by `arena`)
	arena:   runtime.Arena,
	matches, files, searched: int,
	done:    bool,
	error:   bool,
}

@(private = "file")
batch_new :: proc(j: ^Search_Job) -> ^Search_Batch {
	b := new(Search_Batch, runtime.heap_allocator())
	b^ = {app = j.app, serial = j.serial}
	b.body = strings.builder_make(runtime.heap_allocator())
	b.ranges = make([dynamic]text.Range, runtime.heap_allocator())
	b.places = make([dynamic]Found_Place, runtime.heap_allocator())
	return b
}

@(private = "file")
batch_free :: proc(b: ^Search_Batch) {
	strings.builder_destroy(&b.body)
	delete(b.ranges)
	delete(b.places)
	runtime.arena_destroy(&b.arena)
	free(b, runtime.heap_allocator())
}

@(private = "file")
batch_post :: proc(j: ^Search_Job, b: ^Search_Batch) {
	if !ui.post(&j.app.main.state, search_batch_done, b) { batch_free(b) }
}

// A line of the results: its number, ':' after a matched one, the line itself (cut past SEARCH_LINE_MOST).
@(private = "file")
write_line :: proc(b: ^Search_Batch, n: int, l: string, matched: bool) -> (text_at: int) {
	fmt.sbprintf(&b.body, "%*d%c ", SEARCH_NUMBER_WIDTH, n + 1, matched ? ':' : ' ')
	text_at = SEARCH_NUMBER_WIDTH + 2
	shown := l
	if len(shown) > SEARCH_LINE_MOST {
		cut := SEARCH_LINE_MOST
		for cut > 0 && (shown[cut] & 0xc0) == 0x80 { cut -= 1 }
		shown = shown[:cut]
	}
	strings.write_string(&b.body, shown)
	if len(shown) < len(l) { strings.write_string(&b.body, " …") }
	strings.write_byte(&b.body, '\n')
	b.lines += 1
	return
}

@(private = "file")
search_run :: proc(data: rawptr) {
	j := (^Search_Job)(data)
	context.allocator = runtime.heap_allocator()
	defer search_job_free(j)
	f, err := text.finder_make(j.options)
	if err != .None {
		b := batch_new(j)
		b.done, b.error = true, true
		batch_post(j, b)
		return
	}
	defer text.finder_destroy(&f)
	files := search_files(j.folder)
	defer { for p in files { delete(p) }; delete(files) }
	b := batch_new(j)
	fmt.sbprintf(&b.body, i18n.tr("Searching %d files for \"%s\""), len(files), j.options.needle)
	strings.write_byte(&b.body, '\n')
	b.lines += 1
	total := 0
	found := make([dynamic]text.Range, context.temp_allocator)
	Matched :: struct { line: int, ranges: [dynamic]text.Range }
	for path in files {
		if sync.atomic_load(j.stop) { break }
		b.searched += 1
		size, _, ok := fsx.stat(path)
		if !ok || size > SEARCH_FILE_MAX || size == 0 { continue }
		bytes, read_ok := fsx.read_all(path, context.temp_allocator)
		if !read_ok { continue }
		decoded, _, _, derr := text.decode(bytes, context.temp_allocator)
		if derr != .None { continue }
		// the lines of the file, then the matched ones
		lines := strings.split(decoded, "\n", context.temp_allocator)
		matched := make([dynamic]Matched, context.temp_allocator)
		for l, n in lines {
			clear(&found)
			text.find_in_line(&f, n, l, &found)
			if len(found) == 0 { continue }
			m := Matched{line = n, ranges = make([dynamic]text.Range, context.temp_allocator)}
			append(&m.ranges, ..found[:])
			append(&matched, m)
			total += len(found)
			if total >= SEARCH_MATCH_MAX { break }
		}
		if len(matched) > 0 {
			rel, rerr := filepath.rel(j.folder, path, context.temp_allocator)
			if rerr != .None { rel = path }
			fmt.sbprintf(&b.body, "\n%s:\n", rel)
			b.lines += 2
			b.files += 1
			// each match with its lines around: runs closer than twice the context share their lines
			ctx := max(j.context_lines, 0)
			last := -1   // the last line written
			for m, k in matched {
				from := max(m.line - ctx, last + 1, 0)
				if last >= 0 && from > last + 1 {
					strings.write_string(&b.body, strings.repeat(" ", SEARCH_NUMBER_WIDTH - 2, context.temp_allocator))
					strings.write_string(&b.body, "..\n")
					b.lines += 1
				}
				for n in from ..< m.line { write_line(b, n, lines[n], false) }
				at := b.lines
				text_at := write_line(b, m.line, lines[m.line], true)
				for r in m.ranges {
					if r.from.col > SEARCH_LINE_MOST { continue }
					to := min(r.to.col, SEARCH_LINE_MOST)
					append(&b.ranges, text.Range{from = {at, text_at + r.from.col}, to = {at, text_at + to}})
					append(&b.places, Found_Place{path = strings.clone(path, runtime.arena_allocator(&b.arena)), line = m.line + 1, col = r.from.col + 1, kind = .Other})
				}
				b.matches += len(m.ranges)
				last = m.line
				// the lines after, up to the next match's own lines
				next := k + 1 < len(matched) ? matched[k + 1].line - ctx : len(lines)
				for n in m.line + 1 ..< min(m.line + 1 + ctx, len(lines), max(next, m.line + 1)) {
					if n == len(lines) - 1 && lines[n] == "" { break }   // (the file's last line break)
					write_line(b, n, lines[n], false)
					last = n
				}
			}
		}
		free_all(context.temp_allocator)
		found = make([dynamic]text.Range, context.temp_allocator)
		if strings.builder_len(b.body) >= SEARCH_BATCH_BYTES {
			batch_post(j, b)
			b = batch_new(j)
		}
		if total >= SEARCH_MATCH_MAX { break }
	}
	b.done = true
	batch_post(j, b)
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

// A batch at the results' end: its text appended (one edit), its matches the document's find ranges, its places the
// places list's (F8).
@(private = "file")
search_batch_done :: proc(data: rawptr, _: u64) {
	b := (^Search_Batch)(data)
	defer batch_free(b)
	app := b.app
	s := &app.search
	if b.serial != s.serial { return }
	d := doc_by_id(app, s.doc)
	if b.done {
		total := s.matches + b.matches
		files := s.files + b.files
		strings.write_byte(&b.body, '\n')
		switch {
		case b.error:    strings.write_string(&b.body, i18n.tr("Not a pattern"))
		case total == 0: strings.write_string(&b.body, i18n.tr("No results"))
		case:            fmt.sbprintf(&b.body, i18n.tr("%d matches in %d files"), total, files)
		}
		strings.write_byte(&b.body, '\n')
		b.lines += 2
	}
	if d != nil && d.version != nil {
		n := text.line_count(d.version)
		base := n - 1   // (the text ends with a line break: its last line is empty, the batch starts there)
		at := text.Pos{base, 0}
		edits := [1]text.Edit{{from = at, to = at, text = strings.to_string(b.body)}}
		afters: [1]text.Pos
		v := text.replace_many(d.version, edits[:], afters[:])
		doc_set_version(d, v, true)
		text.release(v)
		context.allocator = runtime.heap_allocator()
		for r in b.ranges { append(&d.find.ranges, text.Range{from = {r.from.line + base, r.from.col}, to = {r.to.line + base, r.to.col}}) }
		d.find.revision = d.revision
	}
	// the places, the list F8 walks: a find's matches replace a recipe's errors
	sh := &app.shells
	if s.matches == 0 && len(b.places) > 0 {
		runtime.arena_free_all(&sh.places_arena)
		clear(&sh.places)
		sh.place_at = -1
	}
	for p in b.places {
		q := p
		q.path = strings.clone(p.path, runtime.arena_allocator(&sh.places_arena))
		append(&sh.places, q)
	}
	s.matches += b.matches
	s.files += b.files
	s.searched += b.searched
	if b.done { s.busy = false; s.stop = nil }
	s.error = b.error
	host.host_settle(&app.main)
}

// A line of the results: its file and its line, read from the text (the header above it, the number at its start).
// false: a line that names none (the title, a header, the count).
results_place :: proc(app: ^App, d: ^Doc, line: int) -> (r: Open_Request, ok: bool) {
	if d.version == nil || line >= text.line_count(d.version) { return }
	l := text.line(d.version, line)
	if len(l) == 0 || (l[0] != ' ' && (l[0] < '0' || l[0] > '9')) { return }
	digits := strings.trim_left(l, " ")
	end := 0
	for end < len(digits) && digits[end] >= '0' && digits[end] <= '9' { end += 1 }
	n, nok := strconv.parse_int(digits[:end])
	if !nok { return }
	for k := line - 1; k >= 0; k -= 1 {
		h := text.line(d.version, k)
		if len(h) == 0 || h[0] == ' ' || !strings.has_suffix(h, ":") { continue }
		rel := h[:len(h) - 1]
		path := rel
		if !filepath.is_abs(rel) { joined, _ := filepath.join({app.folder, rel}, context.temp_allocator); path = joined }
		// (the column of the first match of the line, when the line is a match's)
		col := 1
		for fr in d.find.ranges { if fr.from.line == line { col = fr.from.col - (len(l) - len(digits)) - end - 2 + 1; break } }
		return {path = path_clean(path), line = n, col = max(col, 1)}, true
	}
	return
}

// Enter, a double click or Ctrl and a click on a line of the results: its file at its line.
results_go :: proc(app: ^App, d: ^Doc, line: int) -> bool {
	r, ok := results_place(app, d, line)
	if !ok { return false }
	open_request(app, r)
	return true
}

// The bar above the status bar: the field, its switches, where the find is, and its close button. Escape in the bar
// closes it and gives the keyboard back to the text. The answer is the document "Find results", not the bar.
search_bar_build :: proc(app: ^App, em: f32) {
	s := &app.search
	if !s.open { return }
	ui.hline(ui.fill())
	ui.next({width = ui.fill(), height = ui.px(ui.dense(em * 2.2)), bg = ui.color("background")})
	if ui.row(.Center, id = "###search_bar") {
		ui.space(ui.SPACE_2)
		ui.next({width = ui.px(em * 1.2), height = ui.pct(1), font = ui.lucide_icons(), text_align = .Center})
		if ui.tags("weak") { ui.build_box({.Draw_Text, .No_Text_Trunc}, lucide.FILE_SEARCH + "###search_icon") }
		ui.space(ui.SPACE_1)
		ui.next({width = ui.fill()})
		res := ui.line_edit("###search_needle", &s.needle, {placeholder = tr("Find in the folder's files"), placeholder_focused = true})
		if s.focus { ui.set_focus(res.box.key); s.focus = false }
		focused := ui.focus_key() == res.box.key
		if res.committed || (focused && ui.key_press(.Return)) { search_start(app) }
		// (the field takes Escape itself: it says so, and lets the keyboard go)
		if res.cancelled { search_close(app) }
		toggle :: proc(id, icon, tip: string, on: ^bool) -> bool {
			if ui.button(id, icon = icon, o = {tip = tip, icon_font = ui.lucide_icons(), lit = on^}).clicked { on^ = !on^; return true }
			return false
		}
		if toggle("search_case", lucide.CASE_SENSITIVE, tr("Match the case"), &s.match_case) { search_start(app) }
		if toggle("search_word", lucide.WHOLE_WORD, tr("Whole words"), &s.whole_word) { search_start(app) }
		if toggle("search_regex", lucide.REGEX, tr("A pattern"), &s.regex) { search_start(app) }
		ui.space(ui.SPACE_2)
		words: string
		switch {
		case s.error:                 words = tr("Not a pattern")
		case s.busy:                  words = fmt.tprintf(tr("%d found so far…"), s.matches)
		case app.folder == "":        words = tr("No folder")
		case s.matches == 0 && s.serial > 0 && ui.line_edit_string(&s.needle) != "": words = tr("No results")
		case s.matches > 0:           words = fmt.tprintf(tr("%d in %d files"), s.matches, s.files)
		case:                         words = filepath.base(app.folder)
		}
		ui.next({width = ui.px(em * 9), text_align = .Right})
		if ui.tags(s.error ? "bad" : "weak") { ui.label(fmt.tprintf("%s###search_count", words)) }
		ui.space(ui.SPACE_1)
		if s.busy && ui.button("search_stop", icon = lucide.SQUARE, o = {face = .Ghost, tip = tr("Stop"), icon_font = ui.lucide_icons()}).clicked { search_stop(app) }
		if ui.button("search_close", icon = lucide.X, o = {face = .Ghost, tip = tr("Close"), icon_font = ui.lucide_icons()}).clicked { search_close(app) }
		ui.space(ui.SPACE_1)
	}
}

// The bar closed; the keyboard back to the text.
search_close :: proc(app: ^App) {
	app.search.open = false
	app.focus_editor = true
}

// The find under way stopped (what was found stays).
search_stop :: proc(app: ^App) {
	s := &app.search
	if s.stop != nil { sync.atomic_store(s.stop, true) }
	s.stop = nil
	s.busy = false
	s.serial += 1
}