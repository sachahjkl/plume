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

// A first run on these files, an edit in each and in a new text, then its end (the session written); the next start
// with no file, as a session of the tests.
@(private = "file")
two_runs :: proc(t: ^testing.T, dir: string, paths: []Open_Request, edit: proc(app: ^App), between: proc(t: ^testing.T) = nil) -> (^session.Session, ^App) {
	context.allocator = runtime.heap_allocator()
	{
		app := app_open({paths = paths, headless = true, size = {900, 640}})
		app.session.dir = strings.clone(dir)
		ok := step_until(app, proc(app: ^App) -> bool {
			for d in app.docs { if d.state != .Ready { return false } }
			return true
		})
		testing.expect(t, ok, "the files are read")
		edit(app)
		app_close(app)
	}
	if between != nil { between(t) }
	app := app_open({headless = true, size = {900, 640}})
	app.session.dir = strings.clone(dir)
	session_read_ask(app)
	testing.cleanup(t, proc(p: rawptr) { app_close((^App)(p)) }, app)
	s := session.attach(t, {win = app.main.win, state = &app.main.state, renderer = &app.shared.r, user = app, allocator = context.allocator,
		frame = proc(user: rawptr) { app_step((^App)(user)) }})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		if len(app.docs) == 0 { return false }
		for d in app.docs { if d.state != .Ready { return false } }
		return true
	}, "the tabs, read")
	return s, app
}

@(test)
the_session_keeps_every_byte_and_the_encoding :: proc(t: ^testing.T) {
	// UTF-8 with a character across the 16 KB a start is guessed from; Latin-1 whose start is ASCII alone
	b := strings.builder_make(context.temp_allocator)
	for _ in 0 ..< 16383 { strings.write_byte(&b, 'a') }
	strings.write_string(&b, "é\nend\n")
	utf := write_file(t, "utf.txt", transmute([]u8)strings.to_string(b))
	strings.builder_reset(&b)
	for _ in 0 ..< 16500 { strings.write_byte(&b, 'b') }
	strings.write_string(&b, "\ncaf\xe9\n")
	latin := write_file(t, "latin.txt", transmute([]u8)strings.to_string(b))
	dir := testkit.temp_folder(t, "plume-session-bytes")
	s, app := two_runs(t, dir, {{path = utf}, {path = latin}}, proc(app: ^App) {
		for d in app.docs { insert_text(app, d, "x", .Insert) }
		u := doc_untitled(app)
		insert_text(app, u, "a nul \x00 and \xff kept", .Insert)
	})
	_ = s
	u, l: ^Doc
	for d in app.docs { if d.path == utf { u = d } else if d.path == latin { l = d } }
	if !testing.expect(t, u != nil && l != nil, "both files are back") { return }
	testing.expect_value(t, u.encoding, text.Encoding.Utf8)
	testing.expect_value(t, l.encoding, text.Encoding.Latin1)
	testing.expect_value(t, text.line(u.version, 0)[16384:], "é")
	testing.expect_value(t, text.line(l.version, 1), "café")
	n: ^Doc
	for d in app.docs { if d.path == "" { n = d } }
	testing.expect(t, n != nil && text.line(n.version, 0) == "a nul \x00 and \xff kept", "the new text, every byte")
}

@(test)
a_file_changed_since_the_session_is_not_written_over :: proc(t: ^testing.T) {
	path := write_file(t, "f.txt", transmute([]u8)string("first\n"))
	@(static) shared: string
	shared = path
	dir := testkit.temp_folder(t, "plume-session-changed")
	s, app := two_runs(t, dir, {{path = path}}, proc(app: ^App) {
		insert_text(app, app.docs[0], "mine ", .Insert)
	}, proc(t: ^testing.T) {
		testing.expect(t, os.write_entire_file(shared, transmute([]u8)string("theirs\n")) == nil, "another program writes it")
		later := time.time_add(time.now(), 10 * time.Second)
		_ = os.chtimes(shared, later, later)
	})
	d := doc_by_path(app, path)
	if !testing.expect(t, d != nil, "the tab is back") { return }
	testing.expect(t, d.disk_changed, "the person is told")
	testing.expect_value(t, text.line(d.version, 0), "mine first")
	save_ask(app, d, d.path)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.saving == 0 }, "the save ends")
	data, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect_value(t, string(data), "theirs\n")
}
