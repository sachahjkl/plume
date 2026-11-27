package plume

// The opening (src/md/features/opening.md): the text shows before anything optional, a large file shows its start at
// once and the window keeps drawing while the rest is read, a second start's files open as tabs of the first.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "core:time"
import gt_base "gt:base"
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
	testing.expectf(t, ms > 0 && ms < 2 * OPENING_BUDGET_MS, "the first text frame at %.1f ms (budget %d ms for a release)", ms, OPENING_BUDGET_MS)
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
	testing.expect_value(t, r.path, plain)
	testing.expect_value(t, r.line, 12)
	testing.expect_value(t, r.col, 5)
	r = parse_place(fmt.tprintf("%s:7", plain))
	testing.expect_value(t, r.line, 7)
	r = parse_place(odd)
	testing.expect_value(t, r.path, odd)   // (a file whose name ends with ":2" is that file)
	testing.expect_value(t, r.line, 0)
	line, col, ok := parse_line_col(":120:5")
	testing.expect(t, ok && line == 120 && col == 5, "the palette's place")
}
