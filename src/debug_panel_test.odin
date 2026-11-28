package plume

// Each panel, read and driven as a tool does (debug.list, debug.set, debug.press) on a headless window.

import "core:os"
import "core:strings"
import "core:testing"
import debug "gt:debug"
import session "gt:testkit/session"
import text "text"

@(private = "file")
listed :: proc(app: ^App) -> string {
	sb := strings.builder_make(context.temp_allocator)
	debug.list(&app.main.state, &sb)
	return strings.to_string(sb)
}

@(test)
the_debug_panels_read_and_act :: proc(t: ^testing.T) {
	path := write_file(t, "dbg.odin", transmute([]u8)string("package dbg\n\nmain :: proc() {\n\tx := 1\n}\n"))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file")
	all := listed(app)
	for name in ([]string{PANEL_OPENING, PANEL_DOCUMENT, PANEL_EDITOR, PANEL_WORKERS, PANEL_FIND, PANEL_GIT, PANEL_SESSION, PANEL_FOLDER}) {
		testing.expectf(t, !strings.has_prefix(name, "Plume "), "panel %s has no redundant Plume prefix", name)
		testing.expectf(t, strings.contains(all, name), "the panel %s is listed", name)
	}
	testing.expect(t, strings.contains(all, "dbg.odin"), "the document panel names the file")
	d := current_doc(app)

	// Document: the format switched live is an edit; the encoding's choice by its name
	testing.expect_value(t, debug.set(&app.main.state, PANEL_DOCUMENT + "/ending", "Crlf"), "")
	testing.expect_value(t, d.ending, text.Ending.Crlf)
	testing.expect(t, doc_edited(d), "a new ending is an edit")
	testing.expect_value(t, debug.press(&app.main.state, PANEL_DOCUMENT + "/Save"), "")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "saved")
	data, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect(t, strings.contains(string(data), "\r\n"), "written with CRLF")
	testing.expect_value(t, debug.press(&app.main.state, PANEL_DOCUMENT + "/Simulate an unreadable file"), "")
	testing.expect_value(t, d.state, Doc_State.Failed)
	testing.expect_value(t, debug.press(&app.main.state, PANEL_DOCUMENT + "/Read again"), "")
	session.wait_until(s, app, doc_ready, "read again")

	// Editor: a value changed live; the cache dropped and made again
	testing.expect_value(t, debug.set(&app.main.state, PANEL_EDITOR + "/tab width", "8"), "")
	testing.expect_value(t, app.settings.editor.tab_width, 8)
	session.frames(s, 2)
	testing.expect_value(t, debug.press(&app.main.state, PANEL_EDITOR + "/View/Drop the cache"), "")
	testing.expect_value(t, len(d.view.cache), 0)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return line_spans(current_doc(app), 0) != nil }, "the colours come again")
	testing.expect_value(t, debug.press(&app.main.state, PANEL_EDITOR + "/View/Fold every block"), "")
	testing.expect(t, len(d.folds) > 0, "a block folded")

	// Workers: the colours asked again
	testing.expect_value(t, debug.press(&app.main.state, PANEL_WORKERS + "/Colour again"), "")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return line_spans(current_doc(app), 0) != nil }, "the colours, again")

	// Find: opened and its switch set by a tool
	testing.expect_value(t, debug.set(&app.main.state, PANEL_FIND + "/open", "true"), "")
	testing.expect_value(t, debug.set(&app.main.state, PANEL_FIND + "/pattern", "true"), "")
	testing.expect(t, app.find.open && app.find.regex, "the find, open, with a pattern")

	// Git: no repository here
	testing.expect(t, strings.contains(listed(app), "in a repository"), "the git panel")
	testing.expect_value(t, debug.press(&app.main.state, PANEL_GIT + "/Compare now"), "")

	// Opening: the switch that holds the optional work
	testing.expect_value(t, debug.set(&app.main.state, PANEL_OPENING + "/hold colours, git and the tree", "true"), "")
	testing.expect(t, app.hold_optional, "held")
	app.hold_optional = false

	// Session and folder: their acts run
	testing.expect_value(t, debug.press(&app.main.state, PANEL_SESSION + "/Read the other tabs"), "")
	testing.expect(t, strings.contains(listed(app), "Find in files"), "the folder panel")
}
