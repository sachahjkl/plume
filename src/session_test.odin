package plume

// The session: the tabs, their carets and their unsaved text come back at the next start.

import "base:runtime"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"
import "gt:testkit"
import session "gt:testkit/session"
import text "text"

// Frames of an app with no session of the tests, until "done" or a bound.
@(private = "file")
step_until :: proc(app: ^App, done: proc(app: ^App) -> bool) -> bool {
	start := time.tick_now()
	for !done(app) {
		if time.tick_since(start) > 10 * time.Second { return false }
		app_step(app)
		time.sleep(time.Millisecond)
	}
	return true
}

@(test)
the_session_keeps_the_tabs_and_their_unsaved_text :: proc(t: ^testing.T) {
	saved := write_file(t, "saved.txt", transmute([]u8)string("first line\nsecond line\n"))
	edited := write_file(t, "edited.txt", transmute([]u8)string("as on the disk\n"))
	dir := testkit.temp_folder(t, "plume-session")
	context.allocator = runtime.heap_allocator()
	{
		app := app_open({paths = {{path = saved, line = 2, col = 3}, {path = edited}}, headless = true, size = {900, 640}})
		app.session.dir = strings.clone(dir)
		ok := step_until(app, proc(app: ^App) -> bool { return len(app.docs) == 2 && app.docs[0].state == .Ready && app.docs[1].state == .Ready })
		testing.expect(t, ok, "both files are read")
		e := doc_by_path(app, edited)
		insert_text(app, e, "typed, never saved ", .Insert)
		u := doc_untitled(app)
		insert_text(app, u, "a text with no file", .Insert)
		// (the end writes the session, on its worker, waited for)
		app_close(app)
	}
	data, rerr := os.read_entire_file_from_path(edited, context.temp_allocator)
	testing.expect(t, rerr == nil && string(data) == "as on the disk\n", "the file is left as it was")

	// the next start, with no file: the session comes back
	app := app_open({headless = true, size = {900, 640}})
	app.session.dir = strings.clone(dir)
	session_read_ask(app)
	testing.cleanup(t, proc(p: rawptr) { app_close((^App)(p)) }, app)
	s := session.attach(t, {win = app.main.win, state = &app.main.state, renderer = &app.shared.r, user = app, allocator = context.allocator,
		frame = proc(user: rawptr) { app_step((^App)(user)) }})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		if len(app.docs) != 3 { return false }
		for d in app.docs { if d.state != .Ready { return false } }
		return true
	}, "the three tabs, read")
	e := doc_by_path(app, edited)
	testing.expect(t, e != nil && doc_edited(e), "the edited tab holds its edits")
	if e != nil { testing.expect_value(t, text.line(e.version, 0), "typed, never saved as on the disk") }
	var_u: ^Doc
	for d in app.docs { if d.path == "" { var_u = d } }
	testing.expect(t, var_u != nil && text.line(var_u.version, 0) == "a text with no file", "the text with no file is back")
	sv := doc_by_path(app, saved)
	testing.expect(t, sv != nil && !doc_edited(sv), "the saved tab is as its file")
	if sv != nil { testing.expect_value(t, doc_primary(sv).head, text.Pos{1, 2}) }
}
