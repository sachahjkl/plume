package plume

// The session (src/md/features/session.md): the tabs, where each one's caret and view were, the panes, the folder, and
// the text of every tab that holds unsaved edits. A worker writes it a moment after a change rests and when plume ends:
// "session.txt" in the state folder, and the unsaved texts beside it in "unsaved/" (UTF-8, one file per tab). With no
// file given at the start, a worker reads it while the window opens; the shown tab is read first, the others after the
// first frame. Quitting with unsaved edits loses nothing: they come back at the next start.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import fsx "gt:fsx"
import host "gt:host"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

SESSION_VERSION :: "plume-session 1"
// The rest before the session is written after a change.
SESSION_REST_MS :: 1500

Session :: struct {
	dirty:   bool,
	due_ms:  f64,
	writing: bool,
	lazy:    bool,   // tabs of the session still to read after the first frame
	dir:     string, // where it is written (heap; "": the state folder; a test's folder)
}

session_destroy :: proc(s: ^Session) { delete(s.dir, runtime.heap_allocator()) }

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
	ending:   text.Ending,
}

Session_Job :: struct {
	app:    ^App,
	folder: string,
	dock:   string,
	active: u32,
	dir:    string,
	tabs:   [dynamic]Session_Tab,
	post:   bool,
}

@(private = "file")
session_job_make :: proc(app: ^App) -> ^Session_Job {
	context.allocator = runtime.heap_allocator()
	j := new(Session_Job)
	j^ = {app = app, folder = strings.clone(app.folder), active = app.current, dir = session_folder(app, context.allocator), post = true}
	j.dock = ui.dock_format(&app.dock, session_panel_name, app, context.allocator)
	for d in app.docs {
		t := Session_Tab{id = d.id, path = strings.clone(d.path), ending = d.ending}
		if d.version != nil {
			t.caret = doc_primary(d).head
			if doc_edited(d) || d.path == "" { t.unsaved = text.retain(d.version) }
		} else if len(d.sels) > 0 {
			t.caret = d.sels[0].head
		}
		t.scroll = d.scroll.y
		// (a tab not read yet keeps the unsaved text it came with)
		if d.version == nil && d.restore != "" { t.path = strings.concatenate({t.path, "\x00", d.restore}) }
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
	for t in j.tabs { delete(t.path); text.release(t.unsaved) }
	delete(j.tabs)
	delete(j.folder)
	delete(j.dock)
	delete(j.dir)
	free(j)
}

@(private = "file")
session_write_run :: proc(data: rawptr) {
	j := (^Session_Job)(data)
	context.allocator = runtime.heap_allocator()
	unsaved_dir := path_join({j.dir, "unsaved"}, context.temp_allocator)
	fsx.make_dirs(unsaved_dir)
	b := strings.builder_make(context.temp_allocator)
	fmt.sbprintf(&b, "%s\nfolder\t%s\nactive\t%d\ndock\t%s\n", SESSION_VERSION, j.folder, j.active, j.dock)
	kept := make(map[string]bool, context.temp_allocator)
	for t in j.tabs {
		unsaved := ""
		path := t.path
		if i := strings.index_byte(path, 0); i >= 0 { unsaved = path[i + 1:]; path = path[:i] }
		if t.unsaved != nil {
			unsaved = fmt.tprintf("%d.txt", t.id)
			bytes := text.whole_text(t.unsaved, text.ending_text(t.ending), context.temp_allocator)
			fsx.write_atomic(path_join({unsaved_dir, unsaved}, context.temp_allocator), bytes, private = true)
		}
		if unsaved != "" { kept[unsaved] = true }
		fmt.sbprintf(&b, "tab\t%d\t%s\t%d\t%d\t%d\t%s\n", t.id, path, t.caret.line, t.caret.col, int(t.scroll), unsaved)
	}
	fsx.write_atomic(path_join({j.dir, "session.txt"}, context.temp_allocator), transmute([]u8)strings.to_string(b), private = true)
	// (the texts of tabs gone or saved since)
	for f in fsx.list_files(unsaved_dir) { if !kept[f.name] { fsx.delete_file(path_join({unsaved_dir, f.name}, context.temp_allocator)) } }
	if !j.post || !ui.post(&j.app.main.state, session_written, j) { session_job_free(j) }
}

@(private = "file")
session_written :: proc(data: rawptr, _: u64) {
	j := (^Session_Job)(data)
	defer session_job_free(j)
	j.app.session.writing = false
}

////////////////////////////////
// Reading it at the start

Session_Read :: struct {
	app:    ^App,
	dir:    string,
	folder: string,
	dock:   string,
	active: u32,
	tabs:   [dynamic]Session_Entry,
}

Session_Entry :: struct {
	id:      u32,
	path:    string,
	caret:   text.Pos,
	scroll:  f32,
	unsaved: string,   // the full path of its unsaved text ("": none)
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
			if len(parts) < 7 { continue }
			e: Session_Entry
			n, _ := strconv.parse_int(parts[1])
			e.id = u32(n)
			e.path = strings.clone(parts[2])
			e.caret.line, _ = strconv.parse_int(parts[3])
			e.caret.col, _ = strconv.parse_int(parts[4])
			sc, _ := strconv.parse_int(parts[5])
			e.scroll = f32(sc)
			if parts[6] != "" { e.unsaved = path_join({r.dir, "unsaved", parts[6]}, context.allocator) }
			if e.path == "" && e.unsaved == "" { delete(e.path); continue }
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
	if r.folder != "" && os.exists(r.folder) { folder_set(app, r.folder) }
	ids := make(map[u32]u32, context.temp_allocator)   // the session's ids to the new ones
	active: ^Doc
	for e in r.tabs {
		d := doc_new(app, e.path)
		d.state = .Lazy
		delete(d.restore)
		d.restore = strings.clone(e.unsaved)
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
