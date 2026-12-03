package plume

// The editor's commands on a document: several carets, a column, the lines, the comments, find and replace.

import "core:fmt"
import "core:log"
import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"
import "gt:draw"
import "gt:font"
import host "gt:host"
import session "gt:testkit/session"
import "gt:ui"
import text "text"

@(private = "file")
open_text :: proc(t: ^testing.T, body: string, name := "t.txt") -> (^session.Session, ^App, ^Doc) {
	path := write_file(t, name, transmute([]u8)body)
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file")
	session.frames(s, 2)
	return s, app, current_doc(app)
}

@(test)
several_carets_type_at_once :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "alpha beta alpha\nalpha\n")
	session.key(s, .D, {.Ctrl})   // the word
	session.key(s, .D, {.Ctrl})   // the next one
	session.key(s, .D, {.Ctrl})
	testing.expect_value(t, len(d.sels), 3)
	session.type_text(s, "omega")
	testing.expect_value(t, whole(d), "omega beta omega\nomega\n")
	session.key(s, .Z, {.Ctrl})
	testing.expect_value(t, whole(d), "alpha beta alpha\nalpha\n")
	// carets below, then a line break kept by each
	session.key(s, .Escape)
	doc_caret(d, {0, 0})
	session.key(s, .Down, {.Ctrl, .Alt})
	testing.expect_value(t, len(d.sels), 2)
	session.type_text(s, "> ")
	testing.expect_value(t, whole(d), "> alpha beta alpha\n> alpha\n")
	_ = app
}

@(test)
a_column_is_selected_with_alt_shift :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "abcdef\nabcdef\nabcdef\n")
	v := &d.view
	sb := session.get(s, "text100")
	k := app.main.state.scale
	at :: proc(sb: ^ui_Box, v: ^Doc_View, line, cells: int, k: f32) -> [2]f32 {
		return {(sb.rect.min.x + v.pad + f32(cells) * v.cell) * k, (sb.rect.min.y + v.pad + (f32(line) + 0.5) * v.line_h) * k}
	}
	press := at(sb, v, 0, 1, k)
	// (Alt and Shift held: a column)
	session.event(s, {kind = .Mouse_Move, pos = press, mods = {.Alt, .Shift}})
	session.frames(s, 1)
	session.event(s, {kind = .Mouse_Press, pos = press, button = .Left, mods = {.Alt, .Shift}, buttons = {.Left}})
	session.frames(s, 1)
	session.event(s, {kind = .Mouse_Move, pos = at(sb, v, 1, 2, k), mods = {.Alt, .Shift}, buttons = {.Left}})
	session.frames(s, 1)
	session.event(s, {kind = .Mouse_Move, pos = at(sb, v, 2, 3, k), mods = {.Alt, .Shift}, buttons = {.Left}})
	session.frames(s, 1)
	session.event(s, {kind = .Mouse_Release, pos = at(sb, v, 2, 3, k), button = .Left, mods = {.Alt, .Shift}})
	session.frames(s, 2)
	testing.expect_value(t, len(d.sels), 3)
	session.type_text(s, "X")
	testing.expect_value(t, whole(d), "aXdef\naXdef\naXdef\n")
}

@(test)
lines_move_duplicate_and_comment :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "one\ntwo\nthree\n", "t.py")
	doc_caret(d, {0, 1})
	session.key(s, .Down, {.Alt})
	testing.expect_value(t, whole(d), "two\none\nthree\n")
	session.key(s, .D, {.Ctrl, .Shift})
	testing.expect_value(t, whole(d), "two\none\none\nthree\n")
	session.key(s, .Slash, {.Ctrl})
	testing.expect_value(t, text.line(d.version, 2), "# one")
	session.key(s, .Slash, {.Ctrl})
	testing.expect_value(t, text.line(d.version, 2), "one")
	session.key(s, .K, {.Ctrl, .Shift})
	testing.expect_value(t, whole(d), "two\none\nthree\n")
	_ = app
}

@(test)
find_and_replace_with_a_pattern :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "x = 10\ny = 200\nz = 3\n")
	session.key(s, .H, {.Ctrl})
	session.type_text(s, "([a-z]) = ([0-9]+)")
	session.key(s, .R, {.Alt})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(current_doc(app).find.ranges) == 3 }, "three matches")
	ui_line_set(&app.find.with, "$2 -> $1")
	find_replace_all(app)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return text.line(current_doc(app).version, 0) == "10 -> x" }, "replaced")
	testing.expect_value(t, whole(d), "10 -> x\n200 -> y\n3 -> z\n")
	// (Ctrl+Z in the find's field undoes the field: the command undoes the text)
	action_run(app, .Undo)
	testing.expect_value(t, whole(d), "x = 10\ny = 200\nz = 3\n")
}

@(test)
a_find_inside_the_selection_stays_there :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "cat\ncat\ncat\ncat\n")
	select_lines(d, 1, 2, {})
	session.key(s, .F, {.Ctrl})
	session.type_text(s, "cat")
	session.key(s, .L, {.Alt})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !current_doc(app).find.busy && app.find.in_selection && len(current_doc(app).find.ranges) == 2 }, "two matches, in the selection")
	testing.expect_value(t, d.find.ranges[0].from.line, 1)
}

// A file the person cannot write opens read-only and takes no edit. The fact is given: whoever runs the tests (root in
// the release's container writes a file of mode 444).
@(test)
a_read_only_file_takes_no_edit :: proc(t: ^testing.T) {
	path := write_file(t, "locked.txt", transmute([]u8)string("keep\n"))
	s, app := start(t)
	app.writable = proc(path: string) -> bool { return false }
	open_request(app, {path = path})
	session.wait_until(s, app, doc_ready, "the file")
	d := current_doc(app)
	testing.expect(t, d.read_only, "it is read-only")
	session.frames(s, 2)
	session.type_text(s, "nope")
	testing.expect_value(t, whole(d), "keep\n")
	session.wait_text(s, "Read-only")
}

// The system's answer: a file of mode 444 (Windows: marked read-only) is one the person cannot write, unless the
// person is root, whom the system lets write it.
@(test)
the_system_says_what_cannot_be_written :: proc(t: ^testing.T) {
	path := write_file(t, "locked.txt", transmute([]u8)string("keep\n"))
	testing.expect(t, writable(path), "a file of the test's is writable")
	_ = os.chmod(path, {.Read_User, .Read_Group, .Read_Other})
	if running_as_root() {
		log.info("as root, a file of mode 444 is writable: its read-only case is not checked here")
		testing.expect(t, writable(path), "root writes it")
	} else {
		testing.expect(t, !writable(path), "mode 444 is read-only")
	}
	_ = os.chmod(path, {.Read_User, .Write_User})
}

@(test)
a_file_changed_on_the_disk_is_read_again_or_asked :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "first\n")
	path := d.path
	_ = os.write_entire_file(path, transmute([]u8)string("second\n"))
	disk_changed(app, path, d.stamp + 1)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return doc_ready(s, app) && text.line(current_doc(app).version, 0) == "second" }, "the new text, read")
	session.type_text(s, "mine ")
	_ = os.write_entire_file(path, transmute([]u8)string("third\n"))
	disk_changed(app, path, d.stamp + 1)
	testing.expect(t, d.disk_changed, "with edits, the person chooses")
	session.wait_text(s, "Keep my edits")
	session.click_text(s, "Read it again")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return doc_ready(s, app) && text.line(current_doc(app).version, 0) == "third" }, "the third text, read")
}

@(test)
encodings_and_endings_survive_an_edit :: proc(t: ^testing.T) {
	bytes := []u8{0xff, 0xfe, 'a', 0, '\r', 0, '\n', 0, 0xe9, 0, '\r', 0, '\n', 0}
	path := write_file(t, "utf16.txt", bytes)
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file")
	d := current_doc(app)
	testing.expect_value(t, d.encoding, text.Encoding.Utf16_Le)
	testing.expect_value(t, d.ending, text.Ending.Crlf)
	session.wait_text(s, "UTF-16 LE")
	session.wait_text(s, "CRLF")
	session.type_text(s, "b")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "saved")
	out, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	want1 := []u8{0xff, 0xfe, 'b', 0, 'a', 0, '\r', 0, '\n', 0, 0xe9, 0, '\r', 0, '\n', 0}
	testing.expect_value(t, string(out), string(want1))
	// the ending switched: the file is written with LF
	doc_set_ending(app, d, .Lf)
	testing.expect(t, doc_edited(d), "a new ending is an edit")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "saved again")
	out, _ = os.read_entire_file_from_path(path, context.temp_allocator)
	want2 := []u8{0xff, 0xfe, 'b', 0, 'a', 0, '\n', 0, 0xe9, 0, '\n', 0}
	testing.expect_value(t, string(out), string(want2))
}

@(test)
saving_trims_and_ends_with_a_line_break_when_asked :: proc(t: ^testing.T) {
	path := write_file(t, "trim.txt", transmute([]u8)string("a  \nb\t"))
	s, app := start(t, {{path = path}}, prefs = {"--pref", "files.trim_whitespace=true", "--pref", "files.final_newline=true"})
	session.wait_until(s, app, doc_ready, "the file")
	session.type_text(s, "x")
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "saved")
	out, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect_value(t, string(out), "xa\nb\n")
	testing.expect_value(t, whole(current_doc(app)), "xa\nb\n")
}

@(test)
folds_hide_their_lines :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "a:\n    b\n    c\nd\n")
	testing.expect(t, fold_toggle(d, 0), "the block folds")
	session.frames(s, 2)
	testing.expect_value(t, d.view.visible, 3)   // a, d, and the empty last line
	testing.expect(t, line_hidden(d, 1) && line_hidden(d, 2), "its lines are hidden")
	doc_caret(d, {0, 2})
	session.key(s, .Down)
	testing.expect_value(t, doc_primary(d).head.line, 3)
	session.key(s, .Equal, {.Alt})   // (unfold at the caret: none at line 3)
	action_run(app, .Unfold_All)
	session.frames(s, 2)
	testing.expect_value(t, d.view.visible, 5)
}

// A tab closed by its cross in a floating panel: the press comes in the build, after the editor's panel is built, and
// the frame's draw still reads that document. plume 0.4.2 freed it there and crashed in the draw.
@(test)
a_floating_tab_closes_by_its_cross :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "one\ntwo\n")
	testing.expect(t, ui.dock_float(&app.dock, d.id, {{80, 80}, {480, 380}}), "the tab floats")
	session.frames(s, 2)
	session.click(s, "dock_close")
	session.frames(s, 2)
	testing.expect_value(t, len(app.docs), 0)
}

// The caret's glide is in the content's coordinates: a key moves its target by a cell, a scroll does not move it (a
// scroll in the window's coordinates would make every scroll a glide).
@(test)
the_caret_glides_with_the_text_not_the_scroll :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 200 { fmt.sbprintf(&b, "line %d\n", i) }
	s, _, d := open_text(t, strings.to_string(b))
	doc_caret(d, {12, 0})   // (in view before and after the scroll)
	session.frames(s, 3)
	v := &d.view
	testing.expect(t, v.glide.set, "the caret has a place")
	at := v.glide.to
	session.key(s, .Right)
	session.frames(s, 2)
	testing.expect(t, v.glide.to.min.x > at.min.x, "a key moves the target right")
	testing.expect_value(t, v.glide.to.min.y, at.min.y)
	at = v.glide.to
	sb := ui.box_from_key(ui.Key(v.box_key))
	testing.expect(t, sb != nil, "the text's scroll box")
	if sb == nil { return }
	before := sb.view_off.y
	session.wheel(s, (sb.rect.min + sb.rect.max) * 0.5, {0, 1})
	session.frames(s, 3)
	sb = ui.box_from_key(ui.Key(v.box_key))   // (each frame builds its boxes again)
	testing.expectf(t, sb != nil && sb.view_off.y != before, "the text scrolled (%v)", sb != nil ? sb.view_off.y : -1)
	testing.expect_value(t, v.glide.to, at)
}

// The usual keys of tabs, the text with the keyboard: the document shown becomes the current one and its text takes the
// keys; a tab closed comes back with Ctrl+Shift+T, its caret where it was.
@(test)
tabs_follow_the_usual_keys :: proc(t: ^testing.T) {
	a := write_file(t, "a.txt", transmute([]u8)string("alpha\nsecond line\n"))
	b := write_file(t, "b.txt", transmute([]u8)string("b\n"))
	c := write_file(t, "c.txt", transmute([]u8)string("c\n"))
	s, app := start(t, {{path = a}, {path = b}, {path = c}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.docs) == 3 && doc_ready(s, app) }, "the three files")
	session.frames(s, 3)
	title :: proc(app: ^App) -> string { d := current_doc(app); return d == nil ? "" : d.title }
	testing.expect_value(t, title(app), "c.txt")
	session.key(s, .Tab, {.Ctrl})
	session.frames(s, 2)
	testing.expect_value(t, title(app), "a.txt")
	testing.expect(t, ui.focus_key() == app.editor_key && app.editor_key != 0, "the text has the keyboard")
	session.key(s, .Page_Down, {.Ctrl})
	session.frames(s, 2)
	testing.expect_value(t, title(app), "b.txt")
	session.key(s, .N9, {.Alt})
	session.frames(s, 2)
	testing.expect_value(t, title(app), "c.txt")
	session.key(s, .N1, {.Alt})
	session.frames(s, 2)
	testing.expect_value(t, title(app), "a.txt")
	session.type_text(s, "x")   // (the keys reach the document shown)
	testing.expect_value(t, whole(current_doc(app)), "xalpha\nsecond line\n")
	// closed and reopened, the caret where it was
	session.key(s, .Z, {.Ctrl})
	doc_caret(current_doc(app), {1, 3})
	session.key(s, .W, {.Ctrl})
	session.frames(s, 2)
	testing.expect_value(t, len(app.docs), 2)
	session.key(s, .T, {.Ctrl, .Shift})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.docs) == 3 && doc_ready(s, app) }, "a.txt again")
	testing.expect_value(t, title(app), "a.txt")
	testing.expect_value(t, doc_primary(current_doc(app)).head, text.Pos{1, 3})
}

// The commands that read the whole text answer from a worker, as one undo step.
@(test)
whole_text_commands_run_on_a_worker :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "pear\napple\n\tfig\n")
	select_lines(d, 0, 1, {})
	action_run(app, .Sort_Lines)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return text.line(current_doc(app).version, 0) == "apple" }, "sorted")
	convert_indentation(app, d, true)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return text.line(current_doc(app).version, 2) == "    fig" }, "spaces")
	action_run(app, .Undo)
	testing.expect_value(t, text.line(d.version, 2), "\tfig")
	doc_caret(d, {0, 1})
	action_run(app, .Select_All_Matches)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(current_doc(app).sels) == 1 && !sel_empty(current_doc(app).sels[0]) }, "the word")
}

// A replace acts on matches of the text shown: after an edit, until the find answers again, the matches are places of
// the text before it.
@(test)
a_replace_waits_for_the_matches_of_the_text_shown :: proc(t: ^testing.T) {
	path := write_file(t, "r.txt", transmute([]u8)string("aaa bbb\naaa\n"))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file is read")
	d := current_doc(app)
	find_open(app, true)
	ui.line_edit_set(&app.find.needle, "aaa")
	ui.line_edit_set(&app.find.with, "Z")
	app.find.asked_rev = 0
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { r := &current_doc(app).find; return !r.busy && len(r.ranges) == 2 }, "two matches")
	// an edit, and the replace in the same turn: the matches are of the text before it
	doc_caret(d, {0, 0})
	insert_text(app, d, "xy", .Insert)
	find_replace_all(app)
	session.frames(s, 3)
	testing.expect_value(t, text.line(d.version, 0), "xyaaa bbb")
	// once found again, it replaces
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return d.find.revision == d.revision && !d.find.busy }, "found again")
	find_replace_all(app)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return text.line(current_doc(app).version, 1) == "Z" }, "replaced")
	testing.expect_value(t, text.line(d.version, 0), "xyZ bbb")
}

// Moving lines with Alt+Down / Alt+Up and editing must carry syntax spans immediately without a single uncoloured frame.
@(test)
moving_lines_keeps_syntax_highlighting_without_blinking :: proc(t: ^testing.T) {
	src := "package demo\n\nmain :: proc() {\n\tx := 42 // answer\n\ts := \"hello\"\n}\n"
	s, app, d := open_text(t, src, "blink.odin")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		doc := current_doc(app)
		return line_spans(doc, 0) != nil && line_spans(doc, 3) != nil && line_spans(doc, 4) != nil
	}, "initial highlight")

	// Hold background workers so we inspect frame 0 right after Alt+Down / Alt+Up before re-highlighting finishes.
	app.hold_optional = true
	doc_caret(d, {3, 1})
	session.key(s, .Down, {.Alt})
	testing.expect_value(t, text.line(d.version, 3), "\ts := \"hello\"")
	testing.expect_value(t, text.line(d.version, 4), "\tx := 42 // answer")
	// Every highlighted line keeps exact carried spans on frame 0 (zero white flash).
	testing.expect(t, len(line_spans(d, 0)) > 0, "untouched line 0 keeps spans on frame 0")
	testing.expect(t, len(line_spans(d, 2)) > 0, "untouched line 2 keeps spans on frame 0")
	testing.expect(t, len(line_spans(d, 3)) > 0, "swapped-up line 3 keeps exact spans on frame 0")
	testing.expect(t, len(line_spans(d, 4)) > 0, "moved-down line 4 keeps exact spans on frame 0")
	// Verify the moved comment span moved with line 4 and string span moved with line 3.
	has_str := false
	for sp in line_spans(d, 3) { if sp.class == .Str { has_str = true } }
	has_comment := false
	for sp in line_spans(d, 4) { if sp.class == .Comment { has_comment = true } }
	testing.expect(t, has_str, "line 3 carries string span immediately")
	testing.expect(t, has_comment, "line 4 carries comment span immediately")
	// Block is marked stale so the worker will still compute fresh spans when released.
	blk0 := d.version.blocks[0]
	info0 := d.view.cache[blk0]
	testing.expect(t, info0 != nil && info0.spans_stale, "new block is marked stale for background refresh")

	// Alt+Up back also keeps exact spans on frame 0.
	session.key(s, .Up, {.Alt})
	testing.expect_value(t, text.line(d.version, 3), "\tx := 42 // answer")
	testing.expect(t, len(line_spans(d, 3)) > 0 && len(line_spans(d, 4)) > 0, "Alt+Up keeps spans on frame 0")

	// Release background workers and verify stale flag clears once fresh highlight arrives.
	app.hold_optional = false
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		doc := current_doc(app)
		b := doc.version.blocks[0]
		info, ok := doc.view.cache[b]
		return ok && info.spans != nil && !info.spans_stale
	}, "background highlight refreshes stale carried spans")
}

// Markdown files support rendered preview (Ctrl+Shift+V) and live side-by-side preview (Ctrl+Alt+V),
// parsed on a background worker without reparsing on the interface thread.
@(test)
markdown_preview_and_side_by_side_update_live :: proc(t: ^testing.T) {
	// Plain text file: preview actions disabled.
	{
		_, app_txt, d_txt := open_text(t, "just plain text\n", "plain.txt")
		testing.expect(t, !doc_is_markdown(d_txt), "plain.txt is not markdown")
		testing.expect(t, !action_enabled(app_txt, .Markdown_Preview), "preview disabled for .txt")
		testing.expect(t, !action_enabled(app_txt, .Markdown_Side_By_Side), "side-by-side disabled for .txt")
	}

	body := "# Hello Markdown\n\nSome **bold** text and `code`.\n\n- First item\n- Second item\n"
	s, app, d := open_text(t, body, "notes.md")
	testing.expect(t, doc_is_markdown(d), "notes.md is markdown")
	testing.expect(t, action_enabled(app, .Markdown_Preview), "preview enabled for .md")
	testing.expect(t, action_enabled(app, .Markdown_Side_By_Side), "side-by-side enabled for .md")

	// Toggle full rendered preview via Ctrl+Shift+V.
	session.key(s, .V, {.Ctrl, .Shift})
	testing.expect_value(t, d.preview.mode, Preview_Mode.Preview)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		doc := current_doc(app)
		return doc.preview.doc != nil && doc.preview.parsed_rev == doc.revision
	}, "markdown parsed in background")
	parses_after_open := d.preview.doc.parses
	session.frames(s, 4)
	testing.expect_value(t, d.preview.doc.parses, parses_after_open)

	// Switch to side-by-side live preview via Ctrl+Alt+V.
	session.key(s, .V, {.Ctrl, .Alt})
	testing.expect_value(t, d.preview.mode, Preview_Mode.Side_By_Side)
	session.frames(s, 3)
	testing.expect(t, d.has_language && d.language.label == "Markdown", "notes.md language detected as Markdown")
	ed_box := ui.box_from_key(ui.Key(d.view.box_key))
	pv_box := ui.box_from_key(ui.Key(d.preview.scroll_key))
	testing.expect(t, ed_box != nil && pv_box != nil, "editor and preview scroll boxes present in side-by-side")
	testing.expect(t, pv_box.rect.min.x >= ed_box.rect.max.x - 2, "preview sits to the right of the editor, not stacked below")

	// Edit the Markdown document and verify the live preview reparses on the worker.
	doc_caret(d, text.end_pos(d.version))
	session.key(s, .Return)
	session.type_text(s, "## Live Heading")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		doc := current_doc(app)
		return doc.preview.doc != nil && doc.preview.parsed_rev == doc.revision && !doc.preview.busy
	}, "live preview updates after edit")
	found_heading := false
	for b, i in d.preview.doc.blocks {
		if b.kind == .Heading && b.level == 2 {
			lines := d.preview.doc.lines[b.first:][:b.count]
			if len(lines) > 0 && lines[0] == "Live Heading" { found_heading = true }
		}
		_ = i
	}
	testing.expect(t, found_heading, "live preview contains the newly typed heading")

	// Toggle back off.
	session.key(s, .V, {.Ctrl, .Alt})
	testing.expect_value(t, d.preview.mode, Preview_Mode.Off)
}

// Ctrl+G re-queries as the user types, shows line preview, live-peeks behind the palette,
// jumps on Enter, and restores scroll & caret on Escape.
@(test)
go_to_line_searches_peeks_jumps_and_restores :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 1 ..= 100 { fmt.sbprintf(&b, "line %d content here\n", i) }
	s, app, d := open_text(t, strings.to_string(b), "lines.txt")
	doc_caret(d, {0, 0})
	session.frames(s, 3)

	// Open Go to with Ctrl+G -> clear prompt shown.
	session.key(s, .G, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return ui.palette_is_open(&app.palette) }, "palette opens")
	session.wait_text(s, "Type a line number (1..101)")

	// Type 25 -> re-queries immediately, shows "Go to line 25" with detail preview and live-peeks line 25.
	session.type_text(s, "25")
	session.wait_text(s, "Go to line 25")
	session.wait_text(s, "line 25 content here")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return app.palette_state.sources.peek.active && app.palette_state.sources.peek.peek_line == 24
	}, "live-peeks line 25")

	// Append :4 -> shows "Go to line 25, column 4" and Enter jumps to {24, 3}.
	session.type_text(s, ":4")
	session.wait_text(s, "Go to line 25, column 4")
	session.key(s, .Return)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !ui.palette_is_open(&app.palette) }, "palette closes on Enter")
	testing.expect_value(t, doc_primary(d).head, text.Pos{24, 3})

	// Open Go to again, peek line 90 (scrolls down), then press Escape -> restores original scroll & caret.
	session.frames(s, 4)
	orig_scroll := d.scroll
	session.key(s, .G, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return ui.palette_is_open(&app.palette) }, "palette re-opens")
	session.type_text(s, "90")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return app.palette_state.sources.peek.active && app.palette_state.sources.peek.peek_line == 89 && current_doc(app).scroll.y > 0
	}, "live-peeks line 90 and scrolls")
	scrolled_peek := d.scroll.y
	testing.expect(t, scrolled_peek != orig_scroll.y, "viewport scrolled during live-peek")

	session.key(s, .Escape)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !ui.palette_is_open(&app.palette) }, "Escape closes palette")
	session.frames(s, 3)
	testing.expect_value(t, doc_primary(d).head, text.Pos{24, 3})
	testing.expect(t, abs(d.scroll.y - orig_scroll.y) < 1.0, "Escape restores original scroll position")
}

// Helper: collect all text labels inside the currently open menu panel.
@(private = "file")
open_menu_texts :: proc(app: ^App) -> string {
	s := &app.main.state
	if len(s.menus) == 0 { return "" }
	panel := s.boxes[s.menus[0].panel] or_else nil
	if panel == nil { return "" }
	sb := strings.builder_make(context.temp_allocator)
	walk :: proc(b: ^ui.Box, sb: ^strings.Builder) {
		if b.text != "" {
			strings.write_string(sb, b.text)
			strings.write_byte(sb, '\n')
		}
		for c := b.first; c != nil; c = c.next { walk(c, sb) }
	}
	walk(panel, &sb)
	return strings.to_string(sb)
}

// Language, Encoding, Line Ending, and Indentation each open a strictly scoped picker with no unrelated items.
@(test)
document_pickers_are_strictly_scoped :: proc(t: ^testing.T) {
	s, app, d := open_text(t, "package demo\n\tmain :: proc() {}\n", "demo.odin")

	// Encoding picker: ONLY encodings.
	action_run(app, .Encoding)
	session.frames(s, 3)
	enc_txt := open_menu_texts(app)
	testing.expect(t, strings.contains(enc_txt, "UTF-8"), "encoding menu lists UTF-8")
	testing.expect(t, strings.contains(enc_txt, "UTF-16 LE"), "encoding menu lists UTF-16 LE")
	testing.expect(t, strings.contains(enc_txt, "Latin-1"), "encoding menu lists Latin-1")
	testing.expect(t, !strings.contains(enc_txt, "Python"), "encoding menu does not list languages")
	testing.expect(t, !strings.contains(enc_txt, "Tab width"), "encoding menu does not list indentation")
	testing.expect(t, !strings.contains(enc_txt, "CRLF"), "encoding menu does not list line endings")
	session.click_text(s, "Latin-1")
	session.frames(s, 2)
	testing.expect_value(t, d.encoding, text.Encoding.Latin1)

	// Language picker: ONLY languages (including Markdown and Plain text).
	action_run(app, .Language)
	session.frames(s, 3)
	lang_txt := open_menu_texts(app)
	testing.expect(t, strings.contains(lang_txt, "Plain text"), "language menu lists Plain text")
	testing.expect(t, strings.contains(lang_txt, "Odin"), "language menu lists Odin")
	testing.expect(t, strings.contains(lang_txt, "Python"), "language menu lists Python")
	testing.expect(t, strings.contains(lang_txt, "Markdown"), "language menu lists Markdown")
	testing.expect(t, !strings.contains(lang_txt, "UTF-16 LE"), "language menu does not list encodings")
	testing.expect(t, !strings.contains(lang_txt, "Tab width"), "language menu does not list indentation")
	// Type-to-filter in menu selects Python.
	session.type_text(s, "Python")
	session.frames(s, 2)
	session.key(s, .Return)
	session.frames(s, 2)
	testing.expect(t, d.has_language && d.language.label == "Python", "typing Python + Enter switches language")

	// Line ending picker: ONLY LF and CRLF.
	action_run(app, .Line_Ending)
	session.frames(s, 3)
	eol_txt := open_menu_texts(app)
	testing.expect(t, strings.contains(eol_txt, "LF"), "line ending menu lists LF")
	testing.expect(t, strings.contains(eol_txt, "CRLF"), "line ending menu lists CRLF")
	testing.expect(t, !strings.contains(eol_txt, "UTF-8"), "line ending menu does not list encodings")
	testing.expect(t, !strings.contains(eol_txt, "Odin"), "line ending menu does not list languages")
	session.click_text(s, "CRLF")
	session.frames(s, 2)
	testing.expect_value(t, d.ending, text.Ending.Crlf)

	// Indentation picker: ONLY indentation options.
	action_run(app, .Indentation)
	session.frames(s, 3)
	ind_txt := open_menu_texts(app)
	testing.expect(t, strings.contains(ind_txt, "Indent with spaces"), "indentation menu lists spaces toggle")
	testing.expect(t, strings.contains(ind_txt, "Indent with tabs"), "indentation menu lists tabs toggle")
	testing.expect(t, strings.contains(ind_txt, "Tab width: 2"), "indentation menu lists tab width 2")
	testing.expect(t, strings.contains(ind_txt, "Tab width: 4"), "indentation menu lists tab width 4")
	testing.expect(t, strings.contains(ind_txt, "Tab width: 8"), "indentation menu lists tab width 8")
	testing.expect(t, strings.contains(ind_txt, "Convert indentation to spaces"), "indentation menu lists convert to spaces")
	testing.expect(t, strings.contains(ind_txt, "Convert indentation to tabs"), "indentation menu lists convert to tabs")
	testing.expect(t, !strings.contains(ind_txt, "UTF-8"), "indentation menu does not list encodings")
	testing.expect(t, !strings.contains(ind_txt, "Python"), "indentation menu does not list languages")
	session.click_text(s, "Tab width: 2")
	session.frames(s, 2)
	testing.expect_value(t, d_tab(app, d), 2)
}

// Syntax-highlighted runs across columns and fractional DPI scales land on the exact cell grid with zero per-span
// rounding jitter and strict 1-cell advances (Paper Mono duospace ss02 / narrow space ss03 stay off in the editor).
@(test)
syntax_spans_align_to_exact_cell_grid_at_fractional_dpi :: proc(t: ^testing.T) {
	body := strings.concatenate({
		"package spacing_test\n",
		"main :: proc() {\n",
		"    a.run()\n",
		"    foo.run()\n",
		"    foobar.run()\n",
		"    self.window.run()\n",
		"    very_long_identifier.run()\n",
		"}\n",
	}, context.temp_allocator)
	s, app, d := open_text(t, body, "spacing.odin")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		doc := current_doc(app)
		return doc != nil && len(line_spans(doc, 2)) > 0 && len(line_spans(doc, 6)) > 0
	}, "syntax spans ready")

	// (disable partial redraw so every captured frame draws all editor rows cleanly)
	app.main.partial_redraw = false
	scales := [?]f32{1.0, 1.25, 1.5, 2.0}
	for sc in scales {
		session.set_dpi(s, sc)
		host.host_settle(&app.main)
		session.frames(s, 3)

		v := &d.view
		sb := session.get(s, "text100")
		line_start_x := sb.rect.min.x - sb.view_off.x + v.pad

		// Verify editor_mono_face keeps strict 1-cell advances for spaces and wide letters (m, w).
		mono := editor_mono_face(&app.shared.fonts, &app.main.state, app.shared.font)
		size := math.round(app.settings.editor.font_size * sc) / sc
		for sample in ([]string{" ", "m", "w", "    foo.", "self.window."}) {
			got := font.text_width(&app.shared.fonts, mono, size, sample)
			want := f32(len(sample)) * v.cell
			testing.expectf(t, abs(got - want) < 1e-3, "scale=%.2f sample=%q width=%.4f want=%.4f (strict 1-cell grid)", sc, sample, got, want)
		}

		// Capture all draw.Text_Marks on a fresh frame at this DPI scale.
		marks: [dynamic]draw.Text_Mark
		defer delete(marks)
		app.shared.dc.text_marks = &marks
		host.host_settle(&app.main)
		session.frames(s, 1)
		app.shared.dc.text_marks = nil

		// Group marks inside the editor text box by baseline y (lines 2..6 are the five .run() lines).
		row_marks := make([dynamic]draw.Text_Mark, context.temp_allocator)
		for line_idx in 2 ..= 6 {
			clear(&row_marks)
			y_lo := sb.rect.min.y - sb.view_off.y + v.pad + f32(line_idx) * v.line_h
			y_hi := y_lo + v.line_h
			for m in marks {
				if m.pos.x >= sb.rect.min.x && m.pos.x < sb.rect.max.x && m.pos.y >= y_lo && m.pos.y < y_hi {
					append(&row_marks, m)
				}
			}
			slice.sort_by(row_marks[:], proc(a, b: draw.Text_Mark) -> bool { return a.pos.x < b.pos.x })
			testing.expectf(t, len(row_marks) >= 2, "scale=%.2f line=%d expected multiple syntax spans, got %d", sc, line_idx, len(row_marks))
			col := 0
			for m, idx in row_marks {
				want_x := line_start_x + f32(col) * v.cell
				testing.expectf(t, abs(m.pos.x - want_x) < 1e-3,
					"scale=%.2f line=%d span=%d col=%d pos.x=%.4f want=%.4f (diff=%.4f px)",
					sc, line_idx, idx, col, m.pos.x, want_x, m.pos.x - want_x)
				col += m.glyphs
			}
			testing.expectf(t, col == len(text.line(d.version, line_idx)),
				"scale=%.2f line=%d drawn glyphs=%d want=%d", sc, line_idx, col, len(text.line(d.version, line_idx)))
		}
	}

	// Even when user-configured mono_features enables ss02/ss03, the editor keeps strict 1-cell advances.
	ui.use_text_features(&app.main.state, .Mono, "cv01,zero,ss01,ss02,ss03")
	session.frames(s, 2)
	mono_custom := editor_mono_face(&app.shared.fonts, &app.main.state, app.shared.font)
	cell := d.view.cell
	size_2x := math.round(app.settings.editor.font_size * 2.0) / 2.0
	for sample in ([]string{" ", "m", "w", "    foo.", "self.window."}) {
		got := font.text_width(&app.shared.fonts, mono_custom, size_2x, sample)
		want := f32(len(sample)) * cell
		testing.expectf(t, abs(got - want) < 1e-3, "custom mono_features sample=%q width=%.4f want=%.4f", sample, got, want)
	}
}
