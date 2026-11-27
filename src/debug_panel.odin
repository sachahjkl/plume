package plume

// plume's panels in the toolkit's debug window (Ctrl+Alt+Shift+D, gt:debug): one per area of its own state, with acts
// that do things and values that change live. They read only what the interface's thread holds; an act that waits on
// the disk asks a worker, as the program's own commands do. Tools reach the same paths through the devtools
// ("Plume Document/Read again"). The tests press and set them on a headless window (debug_panel_test.odin).

import "base:runtime"
import "core:strings"
import "core:time"
import debug "gt:debug"
import host "gt:host"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

PANEL_OPENING  :: "Plume Opening"
PANEL_DOCUMENT :: "Plume Document"
PANEL_EDITOR   :: "Plume Editor"
PANEL_WORKERS  :: "Plume Workers"
PANEL_FIND     :: "Plume Find"
PANEL_GIT      :: "Plume Git"
PANEL_SESSION  :: "Plume Session"
PANEL_FOLDER   :: "Plume Folder"

debug_panel_register :: proc(app: ^App) {
	s := &app.main.state
	debug.panel(s, PANEL_OPENING, panel_opening, app)
	debug.panel(s, PANEL_DOCUMENT, panel_document, app)
	debug.panel(s, PANEL_EDITOR, panel_editor, app)
	debug.panel(s, PANEL_WORKERS, panel_workers, app)
	debug.panel(s, PANEL_FIND, panel_find, app)
	debug.panel(s, PANEL_GIT, panel_git, app)
	debug.panel(s, PANEL_SESSION, panel_session, app)
	debug.panel(s, PANEL_FOLDER, panel_folder, app)
}

ms :: proc(d: time.Duration) -> f64 { return time.duration_milliseconds(d) }

// The opening's steps, the frames' builds, and the switch that holds the optional work back.
@(private = "file")
panel_opening :: proc(app: ^App) {
	debug.watch("first text frame (ms)", ms(app.first_text_frame))
	debug.watch("first build (ms)", ms(app.first_build))
	if debug.section("Steps (ms from the start)") {
		for d, p in app.phases { debug.watch(strings.to_lower(fmt_enum(p), context.temp_allocator), ms(d)) }
	}
	debug.watch("frames", app.frames)
	debug.plot("build (ms)", &app.build_ms)
	debug.toggle("hold colours, git and the tree", &app.hold_optional)
}

@(private = "file")
fmt_enum :: proc(p: Phase) -> string {
	switch p {
	case .Settings:    return "Settings"
	case .Window:      return "Window"
	case .Watch:       return "Watch"
	case .Ready:       return "Ready"
	case .First_Frame: return "First_Frame"
	}
	return ""
}

// The current document: its file, its text, its format (switched live), its history; acts on it.
@(private = "file")
panel_document :: proc(app: ^App) {
	d := current_doc(app)
	debug.watch("documents", len(app.docs))
	if d == nil { debug.note("No document"); return }
	debug.watch("path", d.path)
	debug.watch("state", d.state)
	debug.watch("failure", d.failure)
	debug.watch("edited", doc_edited(d))
	debug.watch("revision", d.revision)
	if d.version != nil {
		debug.watch("lines", text.line_count(d.version))
		debug.watch("bytes", d.version.bytes)
		debug.watch("blocks", len(d.version.blocks))
	}
	enc := d.encoding
	if debug.choice("encoding", &enc) { doc_set_encoding(app, d, enc) }
	ending := d.ending
	if debug.choice("ending", &ending) { doc_set_ending(app, d, ending) }
	debug.toggle("read-only", &d.read_only)
	debug.watch("language", d.has_language ? d.language.label : "")
	debug.watch("selections", len(d.sels))
	debug.watch("undo / redo", [2]int{len(d.undo), len(d.redo)})
	debug.watch("read in (ms)", d.loaded_ms - d.opened_ms)
	if debug.act("Read again") { load_ask(app, d) }
	if d.path != "" && d.state == .Ready && debug.act("Save") { save_ask(app, d, d.path) }
	if debug.act("One caret") { if len(d.sels) > 0 { doc_caret(d, doc_primary(d).head) } }
	if debug.act("Forget the undo steps") { doc_clear_history(d) }
	if debug.act("Simulate a change on the disk") { disk_changed(app, d.path, d.stamp + 1) }
	if debug.act("Simulate an unreadable file") {
		d.state, d.failure = .Failed, .Unreadable
		host.host_settle(&app.main)
	}
}

// The editor's look, changed live for this run (the settings keep theirs), and the view's caches.
@(private = "file")
panel_editor :: proc(app: ^App) {
	es := &app.settings.editor
	changed := false
	changed |= debug.number("font size", &es.font_size, lo = 6, hi = 72, step = 0.5)
	changed |= debug.number("line height", &es.line_height, lo = 1, hi = 3, step = 0.05)
	changed |= debug.number("tab width", &es.tab_width, lo = 1, hi = 16)
	changed |= debug.choice("wrap", &es.wrap)
	changed |= debug.number("wrap column", &es.wrap_column, lo = 20, hi = 400)
	changed |= debug.choice("line numbers", &es.numbers)
	changed |= debug.choice("whitespace", &es.whitespace)
	changed |= debug.choice("caret", &es.cursor)
	changed |= debug.toggle("minimap", &es.minimap)
	changed |= debug.toggle("folding", &es.folding)
	changed |= debug.toggle("indent guides", &es.indent_guides)
	changed |= debug.toggle("changes in the margin", &es.git_gutter)
	changed |= debug.toggle("scroll past the end", &es.scroll_past_end)
	if changed {
		for d in app.docs { d.view.dirty = true }
		host.host_settle(&app.main)
	}
	d := current_doc(app)
	if d == nil { return }
	if debug.section("View") {
		debug.watch("cached blocks", len(d.view.cache))
		debug.watch("rows shown", d.view.visible)
		debug.watch("wrap (cells)", d.view.wrap)
		debug.watch("widest line (cells)", d.view.max_cells)
		debug.watch("folds", len(d.folds))
		if debug.act("Drop the cache") { view_drop(d); host.host_settle(&app.main) }
		if debug.act("Fold every block") && d.version != nil { fold_all(app, d) }
		if debug.act("Unfold everything") { folds_clear(d) }
	}
}

// A document's view emptied: its rows counted and its colours asked again.
view_drop :: proc(d: ^Doc) {
	view_destroy(&d.view)
	d.view = {hover_mark = -1}
	d.revision += 1
}

// The pools of workers: what waits and what runs.
@(private = "file")
panel_workers :: proc(app: ^App) {
	if debug.section("Files (io)") { debug.value("counts", tasks.counts(&app.io)) }
	if debug.section("Colours, git, finds (bg)") { debug.value("counts", tasks.counts(&app.bg)) }
	if debug.section("Launches") { debug.value("counts", tasks.counts(&app.pool)) }
	debug.watch("saves under way", app.saving)
	if debug.act("Colour again") {
		if d := current_doc(app); d != nil { for _, info in d.view.cache { spans_free(info.spans); info.spans = nil; info.asked = false } }
		host.host_settle(&app.main)
	}
}

// The find of the current document: its switches (live), its matches, its acts.
@(private = "file")
panel_find :: proc(app: ^App) {
	f := &app.find
	debug.toggle("open", &f.open)
	debug.watch("needle", ui.line_edit_string(&f.needle))
	changed := false
	changed |= debug.toggle("pattern", &f.regex)
	changed |= debug.toggle("match case", &f.match_case)
	changed |= debug.toggle("whole words", &f.whole_word)
	if changed { f.asked_rev = 0 }
	debug.watch("not a pattern", f.error)
	d := current_doc(app)
	if d == nil { return }
	debug.watch("matches", len(d.find.ranges))
	debug.watch("current", d.find.current)
	debug.watch("busy", d.find.busy)
	if debug.act("Find again") { f.asked_rev = 0; find_refresh(app, d) }
	if debug.act("Next match") { find_step(app, 1) }
	if debug.act("Replace all") { find_replace_all(app) }
}

// The margin's changes of the current document.
@(private = "file")
panel_git :: proc(app: ^App) {
	d := current_doc(app)
	if d == nil { debug.note("No document"); return }
	m := &d.marks
	debug.watch("in a repository", m.tracked)
	debug.watch("commit's text read", m.has_base)
	debug.watch("runs", len(m.runs))
	debug.watch("comparing", m.busy)
	debug.watch("due", m.dirty)
	if debug.act("Read the commit again") { git_ask(app, d, base = true) }
	if debug.act("Compare now") { m.dirty, m.due_ms = true, 0; host.host_settle(&app.main) }
	if debug.act("Forget the marks") { clear(&m.runs); host.host_settle(&app.main) }
}

// The session: where it is written, whether a write is due, and the acts that write it.
@(private = "file")
panel_session :: proc(app: ^App) {
	s := &app.session
	debug.watch("folder", s.dir != "" ? s.dir : state_path("session"))
	debug.watch("due", s.dirty)
	debug.watch("writing", s.writing)
	debug.watch("tabs still to read", s.lazy)
	if debug.act("Write it now") { s.dirty, s.due_ms = true, 0; session_follow(app) }
	if debug.act("Read the other tabs") { s.lazy = false; for d in app.docs { if d.state == .Lazy { load_ask(app, d) } } }
}

// The folder: its tree and find in its files.
@(private = "file")
panel_folder :: proc(app: ^App) {
	debug.watch("folder", app.folder)
	t := &app.tree
	debug.watch("rows", len(t.rows))
	debug.watch("folders read", len(t.read))
	if app.folder != "" && debug.act("Read the tree again") {
		folder := strings.clone(app.folder, runtime.heap_allocator())
		folder_set(app, folder)
		delete(folder, runtime.heap_allocator())
	}
	if debug.section("Find in files") {
		s := &app.search
		debug.watch("needle", ui.line_edit_string(&s.needle))
		debug.watch("files", s.files)
		debug.watch("matches", len(s.hits) - s.files)
		debug.watch("busy", s.busy)
		if debug.act("Find again") { search_start(app) }
		if s.busy && debug.act("Stop") { search_stop(app) }
	}
}
