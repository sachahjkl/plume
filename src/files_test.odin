package plume

// The folder: its tree, find in its files, the lines changed since the last commit in the margin.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "gt:testkit"
import session "gt:testkit/session"
import "gt:ui"
import text "text"

// Ctrl+P finds a file of the folder by its name, a typo forgiven, and Enter opens it.
@(test)
ctrl_p_opens_a_file_of_the_folder :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-goto")
	_ = os.make_directory(fmt.tprintf("%s/models", dir))
	_ = os.write_entire_file(fmt.tprintf("%s/models/schema.odin", dir), transmute([]u8)string("package models\n"))
	_ = os.write_entire_file(fmt.tprintf("%s/readme.md", dir), transmute([]u8)string("# readme\n"))
	s, app := start(t)
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		f := &app.palette_state.sources.files
		return !f.opening && f.index != 0
	}, "the folder's index")
	session.key(s, .P, {.Ctrl})
	testing.expect(t, ui.palette_is_open(&app.palette), "Ctrl+P opens the palette")
	session.type_text(s, "shcema")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return ui.palette_ranked_for(&app.palette, "/shcema") && ui.palette_row_count(&app.palette) > 0 }, "the palette's answer")
	src, id, _ := ui.palette_row(&app.palette, 0)
	testing.expect(t, src == &app.palette_state.sources.files.source && strings.has_suffix(id, "schema.odin"), "the folder's file first")
	session.key(s, .Return)
	session.wait_until(s, app, doc_ready, "the file opens")
	testing.expect(t, strings.has_suffix(current_doc(app).path, "schema.odin"), "schema.odin is the tab shown")
}

// The side panels open at the right of the documents, inside the window's body: under the title bar (its window
// buttons stay alone at its end) and over the status bar.
@(test)
the_side_panel_opens_at_the_right_of_the_body :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-side")
	path := fmt.tprintf("%s/a.txt", dir)
	_ = os.write_entire_file(path, transmute([]u8)string("a\n"))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, doc_ready, "the file")
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return session.find(s, "files") != nil && session.find(s, "dock") != nil }, "the tree beside the document")
	side, docs, bar := session.find(s, "files"), session.find(s, "dock"), session.find(s, "titlebar")
	testing.expectf(t, side.rect.min.x >= docs.rect.max.x - 1, "the tree (%v) at the right of the documents (%v)", side.rect, docs.rect)
	testing.expectf(t, side.rect.min.y >= bar.rect.max.y - 1, "the tree (%v) under the title bar (%v)", side.rect, bar.rect)
}

@(test)
find_in_files_lists_each_match :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-folder")
	_ = os.make_directory(fmt.tprintf("%s/sub", dir))
	_ = os.make_directory(fmt.tprintf("%s/.hidden", dir))
	_ = os.write_entire_file(fmt.tprintf("%s/a.txt", dir), transmute([]u8)string("a needle\nnothing\nneedle again\n"))
	_ = os.write_entire_file(fmt.tprintf("%s/sub/b.md", dir), transmute([]u8)string("# Needle\n"))
	_ = os.write_entire_file(fmt.tprintf("%s/.hidden/c.txt", dir), transmute([]u8)string("needle\n"))
	s, app := start(t)
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.files.file_rows) >= 2 }, "the tree")
	search_open(app)
	session.frames(s, 2)
	testing.expect(t, session.find(s, "search_needle") != nil, "the bar above the status bar")
	ui_line_set(&app.search.needle, "needle")
	search_start(app)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.search.busy }, "the find ends")
	testing.expect_value(t, app.search.files, 2)
	testing.expect_value(t, app.search.matches, 3)
	// the answer: a document, each file a header, each match its line with the lines around it
	r := doc_by_id(app, app.search.doc)
	testing.expect(t, r != nil && r.results && r.read_only, "the results' document")
	if r == nil { return }
	body := whole(r)
	testing.expect(t, strings.contains(body, "a.txt:\n     1: a needle\n     2  nothing\n     3: needle again\n"), "a.txt's matches and the line between them")
	testing.expect(t, strings.contains(body, "b.md:\n     1: # Needle\n"), "b.md's match")
	testing.expect(t, strings.contains(body, "3 matches in 2 files"), "the count")
	testing.expect_value(t, len(r.find.ranges), 3)
	testing.expect_value(t, len(app.shells.places), 3)
	// a line of the results opens its file at its line
	at := -1
	for l, i in strings.split_lines(body, context.temp_allocator) { if strings.has_suffix(l, "needle again") { at = i } }
	testing.expect(t, results_go(app, r, at), "the line names a place")
	session.wait_until(s, app, doc_ready, "the file opens")
	testing.expect_value(t, doc_primary(current_doc(app)).head.line, 2)
	// Escape in the bar closes it; the keyboard goes back to the text
	search_open(app)
	session.frames(s, 2)
	session.key(s, .Escape)
	session.frames(s, 2)
	testing.expect(t, !app.search.open && session.find(s, "search_needle") == nil, "the bar closed")
	testing.expect(t, ui.focus_key() == app.editor_key, "the text has the keyboard")
}

@(test)
the_margin_marks_what_changed_since_the_commit :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-git")
	path := fmt.aprintf("%s/f.txt", dir, allocator = context.allocator)
	defer delete(path)
	_ = os.write_entire_file(path, transmute([]u8)string("one\ntwo\nthree\nfour\n"))
	git :: proc(dir: string, args: ..string) -> bool {
		cmd := make([dynamic]string, context.temp_allocator)
		append(&cmd, "git", "-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.invalid")
		append(&cmd, ..args)
		st, _, _, err := os.process_exec({command = cmd[:]}, context.temp_allocator)
		return err == nil && st.success
	}
	if !git(dir, "init", "-q") { testing.fail_now(t, "git is needed for this test") }
	git(dir, "add", ".")
	git(dir, "commit", "-qm", "c")
	_ = os.write_entire_file(path, transmute([]u8)string("one\nTWO\nthree\nadded\n"))
	s, app := start(t, {{path = path}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return d != nil && len(d.marks.runs) > 0 }, "the marks")
	d := current_doc(app)
	testing.expect_value(t, git_mark_at(d, 1), Mark_Kind.Changed)
	testing.expect_value(t, git_mark_at(d, 0), Mark_Kind.None)
	testing.expect_value(t, git_mark_at(d, 3), Mark_Kind.Changed)
	// an edit: the marks follow once the edits rest
	doc_caret(d, {0, 0})
	session.frames(s, 1)
	insert_text(app, d, "x", .Insert)
	doc_changed(app, d)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return git_mark_at(current_doc(app), 0) == .Changed }, "the first line is marked")
	// the change put back from the preview
	git_preview_open(app, d, 1)
	// (lines 1 and 2 changed side by side: one change, both lines before it)
	testing.expect(t, app.git_preview.open && app.git_preview.old == "one\ntwo", "the preview holds what was there")
	session.wait_text(s, "Put it back")
	session.click_text(s, "Put it back")
	testing.expect_value(t, text.line(d.version, 0), "one")
	testing.expect_value(t, text.line(d.version, 1), "two")
	// find in files inside a git repository exercises git_run_cmd (gt:process) for ls-files and git status
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.git_status.top != "" }, "git status runs")
	search_open(app)
	session.frames(s, 2)
	ui_line_set(&app.search.needle, "three")
	search_start(app)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.search.busy }, "git-backed find ends")
	testing.expect_value(t, app.search.matches, 1)
}
