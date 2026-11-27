package plume

// The program's own panel in the toolkit's debug window (Ctrl+Alt+Shift+D, gt:debug): the current document as the
// interface holds it, its view's caches, the workers' state, the opening's times, and acts a person or a tool presses.
// It reads only what the interface's thread holds already.

import debug "gt:debug"
import "core:time"
import text "text"

debug_panel_register :: proc(app: ^App) {
	debug.panel(&app.main.state, "Plume", debug_panel, app)
}

@(private = "file")
debug_panel :: proc(app: ^App) {
	if debug.section("Opening") {
		debug.watch("first text frame (ms)", time.duration_milliseconds(app.first_text_frame))
		debug.watch("frames", app.frames)
		debug.toggle("hold colours, git, tree", &app.hold_optional)
	}
	d := current_doc(app)
	if debug.section("Document") {
		if d == nil {
			debug.note("No document")
		} else {
			debug.watch("path", d.path)
			debug.watch("state", d.state)
			debug.watch("revision", d.revision)
			if d.version != nil {
				debug.watch("lines", text.line_count(d.version))
				debug.watch("bytes", d.version.bytes)
				debug.watch("blocks", len(d.version.blocks))
			}
			debug.watch("edited", doc_edited(d))
			debug.watch("encoding", d.encoding)
			debug.watch("ending", d.ending)
			debug.watch("language", d.has_language ? d.language.label : "")
			debug.watch("selections", len(d.sels))
			debug.watch("undo / redo", [2]int{len(d.undo), len(d.redo)})
			debug.watch("read in (ms)", d.loaded_ms - d.opened_ms)
			if debug.act("Read again") { load_ask(app, d) }
		}
	}
	if d == nil { return }
	if debug.section("View") {
		debug.watch("cached blocks", len(d.view.cache))
		debug.watch("rows shown", d.view.visible)
		debug.watch("wrap", d.view.wrap)
		debug.watch("folds", len(d.folds))
		debug.watch("git runs", len(d.marks.runs))
		debug.watch("matches", len(d.find.ranges))
		if debug.act("Forget the cache") { view_destroy(&d.view); d.view = {hover_mark = -1}; d.revision += 1 }
	}
}
