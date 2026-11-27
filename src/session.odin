package plume

// The session (src/md/features/session.md): the tabs, where each one's caret and view were, the panes, the folder, and
// the text of every tab that holds unsaved edits. A worker writes it a moment after a change rests and when plume ends:
// "session.txt" in the state folder, and the unsaved texts beside it in "unsaved/" (the model's lines byte for byte, one
// file per tab; their encoding, their ending and the file's time in the list). With no
// file given at the start, a worker reads it while the window opens; the shown tab is read first, the others after the
// first frame. Quitting with unsaved edits loses nothing: they come back at the next start.

import "base:runtime"
import "core:fmt"
import "core:path/filepath"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:time"
import fsx "gt:fsx"
import host "gt:host"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

SESSION_VERSION :: "plume-session 2"
// The rest before the session is written after a change.
SESSION_REST_MS :: 1500

Session :: struct {
	dirty:   bool,
	due_ms:  f64,
	writing: bool,
	lazy:    bool,   // tabs of the session still to read after the first frame
	dir:     string, // where it is written (heap; "": the state folder; a test's folder)
	run:     i64,    // this run's mark in the names of the unsaved texts: a name of an earlier run is never taken again
	kept:    map[u32]^text.Version,   // each tab's unsaved text as last written (held): the same text is not written again
	failed:  bool,   // the last write failed (said once)
}

session_destroy :: proc(s: ^Session) {
	context.allocator = runtime.heap_allocator()
	for _, v in s.kept { text.release(v) }
	delete(s.kept)
	delete(s.dir)
}

@(private = "file")
session_folder :: proc(app: ^App, allocator := context.temp_allocator) -> string {
	if app.session.dir != "" { return strings.clone(app.session.dir, allocator) }
	return state_path("session", allocator)
}

// A change the session keeps: written once the changes rest.
session_dirty :: proc(app: ^App) {
	if app.headless && app.session.dir == "" { return }
	app.session.dirty = true
	app.session.due_ms = ui.now_ms() + SESSION_REST_MS
	ui.wake_within(&app.main.state, SESSION_REST_MS + 1)
}

// At each build: the session written when it is due.
session_follow :: proc(app: ^App) {
	s := &app.session
	if !s.dirty || s.writing { return }
	now := ui.now_ms()
	if now < s.due_ms { ui.wake_within(&app.main.state, int(s.due_ms - now + 1)); return }
	s.dirty = false
	j := session_job_make(app)
	s.writing = true
	if !tasks.add(&app.io, session_write_run, j) { session_job_free(j); s.writing = false }
}

// At the end: written now, on the worker, waited for (tasks.stop waits for it).
session_write_now :: proc(app: ^App) {
	if app.headless && app.session.dir == "" { return }
	j := session_job_make(app)
	j.post = false
	if !tasks.add(&app.io, session_write_run, j) { session_job_free(j) }
}

Session_Tab :: struct {
	id:       u32,
	path:     string,          // (heap)
	caret:    text.Pos,
	scroll:   f32,
	unsaved:  ^text.Version,   // the text, when it holds edits (held)
	write:    bool,            // the text changed since it was last written
	name:     string,          // its file in unsaved/ ("": none; heap)
	encoding: text.Encoding,
	ending:   text.Ending,
	stamp:    i64,             // the file's time the edits were made on
	written:  bool,            // (the answer) the text is on the disk
}

Session_Job :: struct {
	app:    ^App,
	folder: string,
	dock:   string,
	active: u32,
	dir:    string,
	tabs:   [dynamic]Session_Tab,
	post:   bool,
	failed: bool,   // (the answer) a file of the session could not be written
}

// The name of a tab's unsaved text: this run's mark and its id.
@(private = "file")
unsaved_name :: proc(app: ^App, id: u32, allocator: runtime.Allocator) -> string {
	if app.session.run == 0 { app.session.run = time.time_to_unix_nano(time.now()) }
	return fmt.aprintf("%x-%d.txt", app.session.run, id, allocator = allocator)
}

@(private = "file")
session_job_make :: proc(app: ^App) -> ^Session_Job {
	context.allocator = runtime.heap_allocator()
	j := new(Session_Job)
	j^ = {app = app, folder = strings.clone(app.folder), active = app.current, dir = session_folder(app, context.allocator), post = true}
	j.dock = ui.dock_format(&app.dock, session_panel_name, app, context.allocator)
	for d in app.docs {
		t := Session_Tab{id = d.id, path = strings.clone(d.path), encoding = d.encoding, ending = d.ending, stamp = d.stamp}
		if d.version != nil {
			t.caret = doc_primary(d).head
			if doc_edited(d) || d.path == "" {
				t.unsaved = text.retain(d.version)
				t.name = unsaved_name(app, d.id, context.allocator)
				t.write = app.session.kept[d.id] != d.version
			}
		} else if len(d.sels) > 0 {
			t.caret = d.sels[0].head
		}
		t.scroll = d.scroll.y
		// (a tab not read yet keeps the unsaved text it came with: its file, not written again)
		if d.version == nil && d.restore != "" { t.name = strings.clone(filepath.base(d.restore)) }
		append(&j.tabs, t)
	}
	return j
}

// A panel's name in the session's layout: a document's id, or the panel's own.
session_panel_name :: proc(user: rawptr, panel: u32) -> string {
	switch panel {
	case u32(Panel.Files):  return "files"
	case u32(Panel.Search): return "search"
	}
	return fmt.tprintf("d%d", panel)
}

@(private = "file")
session_job_free :: proc(j: ^Session_Job) {
	context.allocator = runtime.heap_allocator()
	for t in j.tabs { delete(t.path); delete(t.name); text.release(t.unsaved) }
	delete(j.tabs)
	delete(j.folder)
	delete(j.dock)
	delete(j.dir)
	free(j)
}

// The unsaved texts first (each the model's lines joined by '\n', byte for byte, on the disk before the list names it),
// then the list, then the texts no tab names any more.
@(private = "file")
session_write_run :: proc(data: rawptr) {
	j := (^Session_Job)(data)
	context.allocator = runtime.heap_allocator()
	unsaved_dir := path_join({j.dir, "unsaved"}, context.temp_allocator)
	if !fsx.make_dirs(unsaved_dir) { j.failed = true }
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "%s\nfolder\t%s\nactive\t%d\ndock\t%s\n", SESSION_VERSION, j.folder, j.active, j.dock)
	kept := make(map[string]bool, context.temp_allocator)
	for &t in j.tabs {
		if t.unsaved != nil && t.write {
			bytes := text.whole_text(t.unsaved, "\n", context.temp_allocator)
			t.written = fsx.write_atomic(path_join({unsaved_dir, t.name}, context.temp_allocator), bytes, flush = true, private = true)
			if !t.written { j.failed = true }
		}
		if t.name != "" { kept[t.name] = true }
		fmt.sbprintf(&b, "tab\t%d\t%s\t%d\t%d\t%d\t%s\t%d\t%d\t%d\n", t.id, t.path, t.caret.line, t.caret.col, int(t.scroll), t.name, int(t.encoding), int(t.ending), t.stamp)
	}
	if !fsx.write_atomic(path_join({j.dir, "session.txt"}, context.temp_allocator), transmute([]u8)strings.to_string(b), flush = true, private = true) {
		j.failed = true
	} else if !j.failed {
		// (the texts of tabs gone or saved since: only once the list that no longer names them is on the disk)
		for f in fsx.list_files(unsaved_dir) { if !kept[f.name] { fsx.delete_file(path_join({unsaved_dir, f.name}, context.temp_allocator)) } }
	}
	if !j.post || !ui.post(&j.app.main.state, session_written, j) { session_job_free(j) }
}

@(private = "file")
session_written :: proc(data: rawptr, _: u64) {
	j := (^Session_Job)(data)
	defer session_job_free(j)
	app := j.app
	s := &app.session
	s.writing = false
	context.allocator = runtime.heap_allocator()
	// (what is on the disk now: the same text is not written again)
	gone := make([dynamic]u32, context.temp_allocator)
	for id in s.kept { append(&gone, id) }
	for id in gone {
		still := false
		for t in j.tabs { if t.id == id && t.unsaved != nil { still = true } }
		if !still { text.release(s.kept[id]); delete_key(&s.kept, id) }
	}
	for t in j.tabs {
		if !t.written { continue }
		text.release(s.kept[t.id])
		s.kept[t.id] = text.retain(t.unsaved)
	}
	if j.failed && !s.failed { say(app, tr("The session cannot be written: if plume stops now, the unsaved text is lost")) }
	s.failed = j.failed
	// (a failed write tries again at the next change)
}

////////////////////////////////
// Reading it at the start

Session_Read :: struct {
	app:    ^App,
	dir:    string,
	folder: string,
	folder_there: bool,
	dock:   string,
	active: u32,
	tabs:   [dynamic]Session_Entry,
}

Session_Entry :: struct {
	id:       u32,
	path:     string,
	caret:    text.Pos,
	scroll:   f32,
	unsaved:  string,   // the full path of its unsaved text ("": none)
	encoding: text.Encoding,
	ending:   text.Ending,
	stamp:    i64,
}

session_read_ask :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()
	r := new(Session_Read)
	r^ = {app = app, dir = session_folder(app, context.allocator)}
	if !tasks.add(&app.io, session_read_run, r, {urgent = true}) { session_read_free(r) }
}

@(private = "file")
session_read_free :: proc(r: ^Session_Read) {
	context.allocator = runtime.heap_allocator()
	for t in r.tabs { delete(t.path); delete(t.unsaved) }
	delete(r.tabs)
	delete(r.dir)
	delete(r.folder)
	delete(r.dock)
	free(r)
}

@(private = "file")
session_read_run :: proc(data: rawptr) {
	r := (^Session_Read)(data)
	context.allocator = runtime.heap_allocator()
	bytes, ok := fsx.read_all(path_join({r.dir, "session.txt"}, context.temp_allocator), context.temp_allocator)
	if ok { session_parse(r, string(bytes)) }
	r.folder_there = r.folder != "" && fsx.path_kind(r.folder) == .Directory
	// (the window opens meanwhile: its posts wait for it)
	sync.one_shot_event_wait(&r.app.ready)
	if !ui.post(&r.app.main.state, session_read_done, r) { session_read_free(r) }
}

// The session's lines read into "r" (a line it does not know is skipped).
session_parse :: proc(r: ^Session_Read, s: string) {
	lines := strings.split_lines(s, context.temp_allocator)
	if len(lines) == 0 || lines[0] != SESSION_VERSION { return }
	for line in lines[1:] {
		parts := strings.split(line, "\t", context.temp_allocator)
		switch parts[0] {
		case "folder": if len(parts) > 1 { r.folder = strings.clone(parts[1]) }
		case "dock":   if len(parts) > 1 { r.dock = strings.clone(parts[1]) }
		case "active": if len(parts) > 1 { n, _ := strconv.parse_int(parts[1]); r.active = u32(n) }
		case "tab":
			if len(parts) < 10 { continue }
			e: Session_Entry
			n, _ := strconv.parse_int(parts[1])
			e.id = u32(n)
			e.caret.line, _ = strconv.parse_int(parts[3])
			e.caret.col, _ = strconv.parse_int(parts[4])
			sc, _ := strconv.parse_int(parts[5])
			e.scroll = f32(sc)
			enc, _ := strconv.parse_int(parts[7])
			ending, _ := strconv.parse_int(parts[8])
			e.encoding = text.Encoding(clamp(enc, 0, len(text.Encoding) - 1))
			e.ending = text.Ending(clamp(ending, 0, len(text.Ending) - 1))
			e.stamp, _ = strconv.parse_i64(parts[9])
			// (a name of the folder alone: the list cannot point a read elsewhere)
			if parts[6] != "" && parts[6] == filepath.base(parts[6]) { e.unsaved = path_join({r.dir, "unsaved", parts[6]}, context.allocator) }
			if parts[2] == "" && e.unsaved == "" { continue }
			e.path = strings.clone(parts[2])
			append(&r.tabs, e)
		}
	}
}

// On the interface's thread: the tabs made (not read), the dock as it was, the shown tab read first.
@(private = "file")
session_read_done :: proc(data: rawptr, _: u64) {
	r := (^Session_Read)(data)
	defer session_read_free(r)
	app := r.app
	context.allocator = runtime.heap_allocator()
	if len(app.docs) > 0 || len(r.tabs) == 0 { return }   // (a file opened meanwhile: the session waits for another start)
	if r.folder_there { folder_set(app, r.folder) }
	ids := make(map[u32]u32, context.temp_allocator)   // the session's ids to the new ones
	active: ^Doc
	for e in r.tabs {
		d := doc_new(app, e.path)
		d.state = .Lazy
		delete(d.restore)
		d.restore = strings.clone(e.unsaved)
		// (the format and the file's time the unsaved text was kept with: load_run takes them)
		d.encoding, d.ending, d.stamp = e.encoding, e.ending, e.stamp
		append(&d.sels, Sel{anchor = e.caret, head = e.caret, cells = -1})
		d.go_to = e.caret
		ids[e.id] = d.id
		if e.id == r.active { active = d }
	}
	if r.dock != "" {
		Mapping :: struct { app: ^App, ids: map[u32]u32 }
		m := Mapping{app, ids}
		id_of :: proc(user: rawptr, name: string) -> (u32, bool) {
			m := (^Mapping)(user)
			switch name {
			case "files":  return u32(Panel.Files), true
			case "search": return u32(Panel.Search), true
			}
			if len(name) > 1 && name[0] == 'd' {
				n, ok := strconv.parse_int(name[1:])
				if ok { if id, has := m.ids[u32(n)]; has { return id, true } }
			}
			return 0, false
		}
		ui.dock_parse(&app.dock, r.dock, id_of, &m)
		for d in app.docs { if !ui.dock_has(&app.dock, d.id) { ui.dock_add(&app.dock, d.id, ui.dock_with(&app.dock, 0)) } }
	}
	if active == nil { active = app.docs[len(app.docs) - 1] }
	ui.dock_activate(&app.dock, active.id)
	app.current = active.id
	load_ask(app, active)
	app.session.lazy = true
	doc_titles(app)
	host.host_settle(&app.main)
}

// After the first frame that drew the text: the session's other tabs read, one after the other.
session_lazy_follow :: proc(app: ^App) {
	if !app.session.lazy || app.first_text_frame == 0 { return }
	app.session.lazy = false
	for d in app.docs { if d.state == .Lazy { load_ask(app, d) } }
}
