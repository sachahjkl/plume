package plume

// The opening (src/md/features/opening.md): the text shows before anything optional, a large file shows its start at
// once and the window keeps drawing while the rest is read, a second start's files open as tabs of the first.

import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"
import "core:time"
import gt_base "gt:base"
import instance "gt:instance"
import "gt:testkit"
import session "gt:testkit/session"
import text "text"

// The day-one test of the budget: with the colours, git and the folder's tree held back (their workers never answer),
// the file's text is drawn all the same.
@(test)
the_text_shows_before_anything_optional :: proc(t: ^testing.T) {
	path := write_file(t, "held.odin", transmute([]u8)string("package held\n\nmain :: proc() {}\n"))
	s, app := start(t, {{path = path}})
	app.hold_optional = true
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.first_text_frame > 0 }, "a frame drew the text")
	d := current_doc(app)
	testing.expect(t, line_spans(d, 0) == nil, "no colour came: they were held back")
	testing.expect_value(t, len(d.marks.runs), 0)
	session.wait_text(s, "held.odin")
	// (the text's own words are drawn by the editor's box, not by labels: its first line is in the version shown)
	testing.expect_value(t, text.line(d.version, 0), "package held")
	// and once let go, the colours come
	app.hold_optional = false
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return line_spans(current_doc(app), 0) != nil }, "the colours come")
}

// A file of several megabytes shows its first screen from its start while the rest is read; no frame builds more rows
// than the view holds.
@(test)
a_large_file_shows_its_start_at_once :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 400_000 { fmt.sbprintf(&b, "%d the quill writes and the ink dries on the page while the window waits\n", i) }
	path := write_file(t, "large.txt", transmute([]u8)strings.to_string(b))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		d := current_doc(app)
		return d != nil && d.version != nil
	}, "the first screen")
	d := current_doc(app)
	testing.expect(t, d.state == .Partial || d.state == .Ready, "its start or the whole")
	testing.expect_value(t, text.line(d.version, 0), "0 the quill writes and the ink dries on the page while the window waits")
	session.wait_until(s, app, doc_ready, "the whole file")
	testing.expect_value(t, text.line_count(d.version), 400_001)
	// a jump to its end, a few edits: the view's cache holds the blocks in view, not the file's
	session.key(s, .End, {.Ctrl})
	session.type_text(s, "end")
	session.frames(s, 3)
	testing.expect_value(t, text.line(d.version, 400_000), "end")
	testing.expect(t, len(d.view.cache) < 64, fmt.tprintf("a few blocks in the cache, not %d", len(d.view.cache)))
	session.key(s, .Home, {.Ctrl})
	session.frames(s, 3)
	testing.expect(t, len(d.view.cache) < 128, fmt.tprintf("a few blocks in the cache, not %d", len(d.view.cache)))
}

// Opt-in (GUI_PERF=1): the first frame with the file's text, from the program's start, under the budget. A debug
// build of the tests is slower than the release that ships: the budget here is twice the release's.
@(test)
the_opening_is_within_its_budget :: proc(t: ^testing.T) {
	if gt_base.perf_skip("the opening's time") { return }
	body := SAMPLE_ODIN
	path := write_file(t, "budget.odin", transmute([]u8)body)
	started := time.tick_now()
	app := app_open({paths = {{path = path}}, headless = true, size = {1100, 800}, started = started})
	defer app_close(app)
	deadline := time.tick_now()
	for app.first_text_frame == 0 && time.tick_since(deadline) < 5 * time.Second {
		app_step(app)
		if app.first_text_frame == 0 { time.sleep(time.Millisecond / 2) }
	}
	ms := time.duration_milliseconds(app.first_text_frame)
	window := time.duration_milliseconds(app.phases[.Window] - app.phases[.Settings])
	own := time.duration_milliseconds(app.phases[.Settings] + app.phases[.Ready] - app.phases[.Window] + app.first_build)
	fmt.printfln("opening: first text frame %.1f ms; the window and its renderer %.1f ms (the toolkit's); plume's own %.1f ms", ms, window, own)
	testing.expect(t, ms > 0, "a frame drew the text")
	// (plume's part is held to a tenth of the budget; the window's is the toolkit's, and on the software renderer of a
	// headless test it alone is past the budget: src/md/features/opening.md)
	testing.expectf(t, own < OPENING_BUDGET_MS / 10, "plume's own part of the opening at %.1f ms", own)
}

// A second start hands its files to the first: they open as tabs, the caret at the place asked.
@(test)
a_second_start_opens_its_files_here :: proc(t: ^testing.T) {
	a := write_file(t, "a.txt", transmute([]u8)string("one\n"))
	b := write_file(t, "b.txt", transmute([]u8)string("one\ntwo\nthree\n"))
	s, app := start(t, {{path = a}})
	session.wait_until(s, app, doc_ready, "the first file")
	message := app_message_make("", {{path = b, line = 3, col = 2}}, false)
	app_message(app, transmute([]u8)message)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.docs) == 2 && doc_ready(s, app) }, "the second file, in a tab")
	d := current_doc(app)
	testing.expect_value(t, doc_primary(d).head, text.Pos{2, 1})
}

@(test)
places_are_read_from_the_command_line :: proc(t: ^testing.T) {
	context.allocator = context.temp_allocator   // (parse_place's absolute paths: the test's alone)
	dir := testkit.temp_folder(t, "plume")
	plain := fmt.tprintf("%s/a.txt", dir)
	odd := fmt.tprintf("%s/b:2", dir)
	_ = os.write_entire_file(plain, transmute([]u8)string("x"))
	_ = os.write_entire_file(odd, transmute([]u8)string("x"))
	r := parse_place(fmt.tprintf("%s:12:5", plain))
	testing.expect_value(t, r.path, path_clean(plain))
	testing.expect_value(t, r.line, 12)
	testing.expect_value(t, r.col, 5)
	r = parse_place(fmt.tprintf("%s:7", plain))
	testing.expect_value(t, r.line, 7)
	r = parse_place(odd)
	testing.expect_value(t, r.path, path_clean(odd))   // (a file whose name ends with ":2" is that file)
	testing.expect_value(t, r.line, 0)
	line, col, ok := parse_line_col(":120:5")
	testing.expect(t, ok && line == 120 && col == 5, "the palette's place")
}

// Opt-in (GUI_PERF=1): a second start's hand-over through the single instance (its socket, under a test's own name), and
// the frames until the running window drew the new tab's text.
@(test)
a_second_open_is_quick :: proc(t: ^testing.T) {
	if gt_base.perf_skip("the second open's time") { return }
	a := write_file(t, "first.odin", transmute([]u8)string("package first\n"))
	b := write_file(t, "second.odin", transmute([]u8)string("package second\n"))
	s, app := start(t, {{path = a}})
	session.wait_until(s, app, doc_ready, "the first file")
	name := instance.key(fmt.tprintf("plume.test.%d", time.tick_now()._nsec), testkit.temp_folder(t, "instance"))
	outcome, owner := instance.acquire({name = name}, nil)
	testing.expect_value(t, outcome, instance.Outcome.First)
	server := instance.serve_start(owner, app_message, app)
	defer instance.serve_stop(server)
	t0 := time.tick_now()
	second, _ := instance.acquire({name = name}, transmute([]u8)app_message_make("", {{path = b}}, false))
	handed := time.tick_since(t0)
	testing.expect_value(t, second, instance.Outcome.Forwarded)
	frames := 0
	for !(len(app.docs) == 2 && doc_ready(s, app)) && frames < 1000 { session.frames(s, 1); frames += 1 }
	shown := time.tick_since(t0)
	fmt.printfln("second open: handed over in %.2f ms, its text drawn %.2f ms after the second start (%d frames)", time.duration_milliseconds(handed), time.duration_milliseconds(shown), frames)
	testing.expect(t, time.duration_milliseconds(shown) < OPENING_BUDGET_MS, "the second open is within the budget")
}

// A path in two forms is one file: one tab (on Windows "C:\\a/b.txt" and "C:\\a\\b.txt", a test's folder and a listing).
@(test)
a_path_in_two_forms_is_one_tab :: proc(t: ^testing.T) {
	path := write_file(t, "one.txt", transmute([]u8)string("one\n"))
	dir := filepath.dir(path)
	other := strings.concatenate({dir, "/./", "one.txt"}, context.allocator)
	defer delete(other)
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file")
	open_request(app, {path = other})
	when ODIN_OS == .Windows { open_request(app, {path = strings.to_upper(path, context.temp_allocator)}) }
	session.frames(s, 2)
	testing.expect_value(t, len(app.docs), 1)
	testing.expect_value(t, current_doc(app).path, path_clean(path))
}
