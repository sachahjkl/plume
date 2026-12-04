package plume

// The program's tests: the whole program, headless (no window of the system, no system dialog), on files the tests
// write into their own folders. One interface at a time: -define:ODIN_TEST_THREADS=1 (plumetool test does it).

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:testing"
import config "gt:config"
import prefs_page "gt:prefs_page"
import "gt:testkit"
import session "gt:testkit/session"
import "gt:ui"
import text "text"

// The program on files, in a session that ends with the test.
start :: proc(t: ^testing.T, paths: []Open_Request = nil, size := [2]int{900, 640}, prefs: []string = nil, loc := #caller_location) -> (s: ^session.Session, app: ^App) {
	context.allocator = runtime.heap_allocator()
	app = app_open({paths = paths, headless = true, size = size, pref_args = prefs})
	if !testing.expect(t, app != nil, "plume opens", loc = loc) { session.stop_test(t, "no application", loc) }
	testing.cleanup(t, proc(p: rawptr) { app_close((^App)(p)) }, app)
	s = session.attach(t, {win = app.main.win, state = &app.main.state, renderer = &app.shared.r, user = app, allocator = context.allocator,
		frame = proc(user: rawptr) { app_step((^App)(user)) }}, loc)
	return
}

// A file of the test's folder with these bytes.
write_file :: proc(t: ^testing.T, name: string, bytes: []u8) -> string {
	dir := testkit.temp_folder(t, "plume")
	// (not the temporary allocator: each frame of the program empties it)
	path := fmt.aprintf("%s/%s", dir, name, allocator = runtime.heap_allocator())
	testing.cleanup(t, proc(p: rawptr) { s := (^string)(p); delete(s^, runtime.heap_allocator()); free(s, runtime.heap_allocator()) }, new_clone(path, runtime.heap_allocator()))
	testing.expect(t, os.write_entire_file(path, bytes) == nil, "the file is written")
	return path
}

// The current document once its text is there.
doc_ready :: proc(s: ^session.Session, app: ^App) -> bool {
	d := current_doc(app)
	return d != nil && d.state == .Ready && d.version != nil
}

whole :: proc(d: ^Doc) -> string { return string(text.whole_text(d.version, "\n", context.temp_allocator)) }

@(test)
a_file_opens_edits_saves_and_reopens :: proc(t: ^testing.T) {
	path := write_file(t, "notes.odin", transmute([]u8)string("package notes\n\nmain :: proc() {\n}\n"))
	s, app := start(t, {{path = path, line = 3, col = 17}})
	session.wait_until(s, app, doc_ready, "the file is read")
	d := current_doc(app)
	testing.expect_value(t, doc_primary(d).head, text.Pos{2, 16})
	testing.expect(t, d.has_language && d.language.label == "Odin", "its language is known by its name")
	session.type_text(s, "!")
	session.key(s, .Return)
	session.type_text(s, "x := 1")
	testing.expect_value(t, text.line(d.version, 2), "main :: proc() {!")
	testing.expect_value(t, text.line(d.version, 3), "x := 1")
	testing.expect(t, doc_edited(d), "edited")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "the file is saved")
	data, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect_value(t, string(data), "package notes\n\nmain :: proc() {!\nx := 1\n}\n")
	session.key(s, .Z, {.Ctrl})
	testing.expect(t, doc_edited(d), "an undo after the save is an edit")
	session.key(s, .Z, {.Ctrl, .Shift})
	testing.expect(t, !doc_edited(d), "a redo back to the saved text is not")
	session.save_png(s, "edited.png")
}

@(test)
compact_rows_toggles_with_ctrl_shift_alt_r :: proc(t: ^testing.T) {
	s, app := start(t)
	session.frames(s, 2)
	testing.expect(t, config.float_of(&app.prefs, "appearance.density") >= 1, "starts at default density")
	session.key(s, .R, {.Ctrl, .Shift, .Alt})
	testing.expect(t, config.float_of(&app.prefs, "appearance.density") < 1, "Ctrl+Shift+Alt+R enables compact rows")
	session.key(s, .R, {.Ctrl, .Shift, .Alt})
	testing.expect(t, config.float_of(&app.prefs, "appearance.density") >= 1, "Ctrl+Shift+Alt+R restores default density")
}

@(test)
about_opens_a_modal_and_closes_with_escape :: proc(t: ^testing.T) {
	s, app := start(t)
	session.frames(s, 2)
	session.key(s, .F1, {.Shift})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.about_open }, "about modal opens")
	session.wait_box(s, "about_close")
	session.wait_text(s, APP_VERSION)
	testing.expect(t, session.find_text(s, ui.VERSION) != nil, "toolkit version shown")
	session.key(s, .Escape)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.about_open }, "Escape closes about modal")

	// Reopen and click What's new: About closes and Settings opens directly on the built-in What's new page.
	session.key(s, .F1, {.Shift})
	session.wait_box(s, "about_whats_new")
	session.frames(s, 2)
	session.click(s, "about_whats_new")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return !app.about_open && app.settings_open && ui.view_is_open(&app.views, VIEW_SETTINGS)
	}, "What's new closes About and opens Settings")
	testing.expect_value(t, app.settings_page.current, prefs_page.CHANGELOG_PAGE)
	session.wait_text(s, "What's new")
}

@(test)
first_open_shows_program_logo_not_lucide_icon :: proc(t: ^testing.T) {
	s, app := start(t)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return ui.logo_ready(&app.main.state)
	}, "program logo decodes")
	session.wait_box(s, "empty_logo")
	testing.expect(t, session.find(s, "empty_icon") == nil, "first-open view must not draw a Lucide icon")
	testing.expect(t, session.find(s, "empty_action0") != nil, "New text action is present")
}

ui_Box :: ui.Box

ui_line_set :: proc(e: ^ui.Line_Edit, s: string) { ui.line_edit_set(e, s) }
