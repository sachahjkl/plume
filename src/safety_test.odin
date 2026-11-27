package plume

// Data safety: a save never writes over what another program wrote, never writes a character its encoding cannot
// hold, makes a file that is not there; a file whose bytes would change is not opened.

import "core:os"
import "core:testing"
import "core:time"
import "gt:testkit"
import session "gt:testkit/session"
import text "text"

// The file as another program writes it: its bytes, and a time of its own (a write within the clock's tick would keep
// the time of the one before).
@(private = "file")
write_as_another :: proc(t: ^testing.T, path, s: string) {
	testing.expect(t, os.write_entire_file(path, transmute([]u8)s) == nil, "the other program writes")
	later := time.time_add(time.now(), 10 * time.Second)
	testing.expect(t, os.chtimes(path, later, later) == nil, "its time is its own")
}

@(private = "file")
saves_done :: proc(s: ^session.Session, app: ^App) -> bool { return app.saving == 0 }

@(private = "file")
file_text :: proc(path: string) -> string {
	data, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	return string(data)
}

@(test)
a_save_never_writes_over_a_change_it_did_not_see :: proc(t: ^testing.T) {
	path := write_file(t, "a.txt", transmute([]u8)string("one\n"))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file is read")
	d := current_doc(app)
	session.type_text(s, "mine ")
	// (no thread follows the disk in a test: the save itself sees the change)
	write_as_another(t, path, "theirs\n")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.saving == 0 && current_doc(app).disk_changed }, "the save sees the change")
	testing.expect_value(t, file_text(path), "theirs\n")
	testing.expect(t, doc_edited(d), "the edits are kept")
	// the person says: write over it
	session.wait_box(s, "confirm_act")
	// (the dialog comes in: pressed while it moves, the press falls outside it, which cancels)
	session.frames(s, 20)
	session.click(s, "confirm_act")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "written")
	testing.expect_value(t, file_text(path), "mine one\n")
}

@(test)
a_character_its_encoding_cannot_hold_is_not_written :: proc(t: ^testing.T) {
	path := write_file(t, "latin.txt", {'c', 'a', 'f', 0xe9, '\n'})
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file is read")
	d := current_doc(app)
	testing.expect_value(t, d.encoding, text.Encoding.Latin1)
	session.type_text(s, "€")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, saves_done, "the save ends")
	testing.expect_value(t, file_text(path), "caf\xe9\n")
	testing.expect(t, doc_edited(d), "nothing was written: the edits stay")
	// in UTF-8 it is written
	doc_set_encoding(app, d, .Utf8)
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "written")
	testing.expect_value(t, file_text(path), "€café\n")
}

@(test)
a_name_with_no_file_opens_empty_and_the_save_makes_it :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-new")
	path := path_join({dir, "new.md"}, context.allocator)
	defer delete(path)
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "an empty text")
	d := current_doc(app)
	testing.expect(t, !doc_edited(d), "nothing to save yet")
	session.type_text(s, "hello")
	// another program makes the file first: it is not written over
	write_as_another(t, path, "theirs")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.saving == 0 && current_doc(app).disk_changed }, "the save sees it")
	testing.expect_value(t, file_text(path), "theirs")
	session.wait_box(s, "confirm_act")
	session.frames(s, 20)
	session.click(s, "confirm_act")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "written")
	testing.expect_value(t, file_text(path), "hello")
}

@(test)
bytes_that_would_change_are_not_opened :: proc(t: ^testing.T) {
	path := write_file(t, "odd16.txt", {0xff, 0xfe, 'a', 0, 'b'})
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return d != nil && d.state == .Failed }, "the file is refused")
	testing.expect_value(t, current_doc(app).failure, Failure.Not_Exact)
}
