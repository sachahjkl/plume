package plume

// Opt-in (GUI_PERF=1): frames over large files. A frame reads the rows in view, whatever the file's length
// (src/md/features/editor.md): its time over a file of a million lines, over one line of 30 MB, with many carets, the
// find's matches, the minimap and wrap, is printed beside a small file's. Each frame here is built and drawn on the
// software renderer of the tests; the build alone is printed too.

import "core:fmt"
import "core:slice"
import "core:strings"
import "core:testing"
import "core:time"
import gt_base "gt:base"
import session "gt:testkit/session"
import "gt:ui"

@(private = "file")
Frames :: struct { frame, build: f64 }

// The median frame and build of "n" frames, each after "act".
@(private = "file")
measure :: proc(s: ^session.Session, app: ^App, n: int, act: proc(s: ^session.Session, app: ^App) = nil) -> Frames {
	frames := make([]f64, n, context.temp_allocator)
	builds := make([]f64, n, context.temp_allocator)
	for i in 0 ..< n {
		if act != nil { act(s, app) }
		t0 := time.tick_now()
		session.frame(s)
		frames[i] = time.duration_milliseconds(time.tick_since(t0))
		builds[i] = time.duration_milliseconds(app.last_build)
	}
	slice.sort(frames)
	slice.sort(builds)
	return {frames[n / 2], builds[n / 2]}
}

@(private = "file")
report :: proc(what: string, f: Frames) { fmt.printfln("  %-58s frame %7.2f ms, build %6.2f ms", what, f.frame, f.build) }

@(private = "file")
open_large :: proc(t: ^testing.T, name, body: string, prefs: []string = nil) -> (^session.Session, ^App) {
	path := write_file(t, name, transmute([]u8)body)
	s, app := start(t, {{path = path}}, size = {1100, 800}, prefs = prefs)
	session.wait_until(s, app, doc_ready, "the whole file", 60 * time.Second)
	session.frames(s, 5)
	return s, app
}

@(test)
frames_over_large_files_read_the_view :: proc(t: ^testing.T) {
	if gt_base.perf_skip("frames over large files") { return }
	fmt.println("frames over large files (median of 20):")
	b := strings.builder_make()
	defer strings.builder_destroy(&b)
	for i in 0 ..< 1_000_000 { fmt.sbprintf(&b, "%d the quill writes, the ink dries\n", i) }
	million := strings.clone(strings.to_string(b))
	defer delete(million)
	{
		s, app := open_large(t, "small.txt", "a small file\nof two lines\n")
		report("a small file", measure(s, app, 20))
	}
	{
		s, app := open_large(t, "million.txt", million, {"--pref", "editor.minimap=true"})
		report("1M lines, at rest", measure(s, app, 20))
		report("1M lines, Page Down", measure(s, app, 20, proc(s: ^session.Session, app: ^App) { session.key(s, .Page_Down) }))
		session.key(s, .End, {.Ctrl})
		session.frames(s, 3)
		report("1M lines, at the end", measure(s, app, 20))
		find_open(app, false)
		ui.line_edit_set(&app.find.needle, "ink")
		app.find.asked_rev = 0
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return !d.find.busy && len(d.find.ranges) > 0 }, "the matches", 60 * time.Second)
		report(fmt.tprintf("1M lines, %d matches shown", len(current_doc(app).find.ranges)), measure(s, app, 20, proc(s: ^session.Session, app: ^App) { session.key(s, .Page_Up) }))
		find_close(app)
		// every "quill" a caret (the find's bound: 200 000), then a letter typed at each
		d := current_doc(app)
		doc_caret(d, {0, 6})
		transform_ask(app, d, .Matches, needle = "quill")
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(current_doc(app).sels) > 1000 }, "the carets", 60 * time.Second)
		carets := len(d.sels)
		report(fmt.tprintf("1M lines, %d carets, at rest", carets), measure(s, app, 20))
		t0 := time.tick_now()
		session.type_text(s, "Q")
		typed := time.duration_milliseconds(time.tick_since(t0))
		fmt.printfln("  %-58s %7.2f ms", fmt.tprintf("a letter typed at %d carets (input to its frame)", carets), typed)
		report(fmt.tprintf("1M lines, %d carets, after the edit", carets), measure(s, app, 20))
	}
	{
		s, app := open_large(t, "wrapped.txt", million, {"--pref", "editor.wrap=window"})
		report("1M lines, wrap", measure(s, app, 20, proc(s: ^session.Session, app: ^App) { session.key(s, .Page_Down) }))
	}
	{
		strings.builder_reset(&b)
		for i in 0 ..< 1_500_000 { fmt.sbprintf(&b, "{\"k%d\": [1, 2]}, ", i % 10) }
		one := strings.to_string(b)
		s, app := open_large(t, "one_line.json", one, {"--pref", "editor.minimap=true"})
		report(fmt.tprintf("one line of %d MB, its start", len(one) >> 20), measure(s, app, 20))
		// every byte selected: the view goes to its end (each frame counts the cells from the line's start there,
		// src/md/features/editor.md), its spaces marked as far as the view shows them
		session.key(s, .A, {.Ctrl})
		session.frames(s, 3)
		report("one line, all selected, at its end", measure(s, app, 5))
		// (Ctrl+F with the 52 MB selected: the needle stays the one typed)
		find_open(app, false)
		testing.expect(t, len(ui.line_edit_string(&app.find.needle)) <= FIND_SEED_MAX, "the needle is not the line")
		ui.line_edit_set(&app.find.needle, ",")
		app.find.asked_rev = 0
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return !d.find.busy && len(d.find.ranges) > 0 }, "the matches", 60 * time.Second)
		report(fmt.tprintf("one line, %d matches on it", len(current_doc(app).find.ranges)), measure(s, app, 5))
	}
}
