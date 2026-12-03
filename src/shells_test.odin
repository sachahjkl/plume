package plume

// The Terminal panel and the recipes, end to end: a recipe of .plume/recipes found and run in a terminal, the place its
// output names opened by F8 and by Ctrl and a click.

import "core:fmt"
import "core:os"
import "core:strings"
import "core:testing"
import "gt:platform"
import "gt:term"
import terminal "gt:terminal"
import "gt:testkit"
import session "gt:testkit/session"
import "gt:ui"
import text "text"

@(test)
a_recipe_runs_and_its_error_opens :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-recipes")
	_ = os.make_directory(fmt.tprintf("%s/.plume", dir))
	_ = os.make_directory(fmt.tprintf("%s/src", dir))
	_ = os.write_entire_file(fmt.tprintf("%s/src/main.odin", dir), transmute([]u8)string("package main\n\nmain :: proc() {\n\tx := y\n}\n"))
	_ = os.write_entire_file(fmt.tprintf("%s/.plume/recipes", dir), transmute([]u8)string("check   An error, as Odin says it\n\techo 'src/main.odin(4:7) Error: Undeclared name: y'\n\texit 1\n"))
	s, app := start(t)
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return recipe_index(app.shells.recipes[:], "check") >= 0 }, "the recipe read")
	recipe_run(app, "check")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.shells.places) == 1 }, "the run's place")
	p := app.shells.places[0]
	testing.expect(t, strings.has_suffix(p.path, "main.odin") && p.line == 4 && p.col == 7 && p.kind == .Error, "the place read")

	// F8: the file at the place
	session.key(s, .F8)
	session.wait_until(s, app, doc_ready, "the file opens")
	d := current_doc(app)
	testing.expect(t, strings.has_suffix(d.path, "main.odin"), "main.odin is shown")
	testing.expect_value(t, doc_primary(d).head.line, 3)

	// Ctrl and a click on the row: the same place
	close_tab(app, d)
	session.frames(s, 2)
	sh := app.shells.list[len(app.shells.list) - 1]
	v := terminal.view(sh.t)
	row := -1
	for y in 0 ..< v.rows { if strings.contains(terminal.row_text(sh.t, y), "main.odin(4:7)") { row = y } }
	testing.expect(t, row >= 0, "the row of the error is shown")
	if row < 0 { return }
	col := strings.index(terminal.row_text(sh.t, row), "main.odin")
	at := v.origin + {(f32(col) + 2.5) * v.metrics.cell_w, (f32(row) + 0.5) * v.metrics.cell_h}
	session.event(s, {kind = .Mouse_Press, button = .Left, pos = at, mods = {.Ctrl}, buttons = {.Left}})
	session.event(s, {kind = .Mouse_Release, button = .Left, pos = at, mods = {.Ctrl}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return d != nil && strings.has_suffix(d.path, "main.odin") && doc_ready(s, app) }, "Ctrl and a click open the file")
	testing.expect_value(t, doc_primary(current_doc(app)).head.line, 3)
	_ = term.REST_MS
	_ = platform.Key.F8
}

// A run's error in the editor: its hint in the open file, its detail from the rows under it, moved by an edit above it,
// gone with an edit on its line; the pointer on its word shows the tooltip once it rests.
@(test)
a_run_s_error_is_a_hint_in_its_file :: proc(t: ^testing.T) {
	dir := testkit.temp_folder(t, "plume-hints")
	_ = os.make_directory(fmt.tprintf("%s/.plume", dir))
	_ = os.make_directory(fmt.tprintf("%s/src", dir))
	main := fmt.tprintf("%s/src/main.odin", dir)
	_ = os.write_entire_file(main, transmute([]u8)string("package main\n\nmain :: proc() {\n\tx := nmae\n}\n"))
	// (the compiler's output from a file: cmd.exe's echo keeps quotes and reads ^ as an escape, so the recipe prints it
	// with the system's own command)
	_ = os.write_entire_file(fmt.tprintf("%s/out.txt", dir), transmute([]u8)string("src/main.odin(4:7) Error: Undeclared name: nmae\n\tx := nmae\n\t     ^~~~\n"))
	show := ODIN_OS == .Windows ? "type out.txt" : "cat out.txt"
	_ = os.write_entire_file(fmt.tprintf("%s/.plume/recipes", dir), transmute([]u8)fmt.tprintf("check\n\t%s\n\texit 1\n", show))
	s, app := start(t, {{path = main}})
	session.wait_until(s, app, doc_ready, "the file")
	folder_set(app, strings.clone(dir, context.temp_allocator))
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return recipe_index(app.shells.recipes[:], "check") >= 0 }, "the recipe")
	d := doc_by_path(app, main)
	recipe_run(app, "check")
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.shells.diagnostics) == 1 }, "the run's place")
	testing.expect_value(t, len(d.hints), 1)
	if len(d.hints) != 1 { return }
	h := d.hints[0]
	testing.expectf(t, h.line == 3 && h.col == 6 && h.kind == .Error && h.message == "Undeclared name: nmae" && strings.contains(h.detail, "^~~~") && h.recipe == "check", "%v", h)
	// the file shown again (the run's terminal took the keyboard), the pointer on the wavy word: the tooltip, once it rests
	open_request(app, {path = main})
	session.frames(s, 3)
	ui.use(&app.main.state)
	c := ui.box_from_key(app.editor_key)
	if !testing.expect(t, c != nil, "the text's box") { return }
	v := &d.view
	l := text.line(d.version, 3)
	at := c.rect.min + {v.pad + (f32(text.cells_at(l, 7, v.tab)) + 0.5) * v.cell, v.pad + (f32(vrow_of_line(d, 3)) + 0.5) * v.line_h}
	session.move(s, at)
	session.advance(s, HINT_TIP_MS + 100)
	testing.expect(t, session.find(s, "hint_tip") != nil, "the hint's tooltip")
	// an edit above moves it; an edit on its line takes it away
	// (through doc_apply, every edit's way: the run's terminal may hold the keyboard)
	above := [1]text.Edit{{from = {1, 0}, to = {1, 0}, text = "\n"}}
	testing.expect(t, doc_apply(d, above[:], .Insert), "an edit above")
	testing.expect_value(t, d.hints[0].line, 4)
	on_line := [1]text.Edit{{from = {4, 1}, to = {4, 1}, text = "y"}}
	testing.expect(t, doc_apply(d, on_line[:], .Insert), "an edit on its line")
	testing.expect_value(t, len(d.hints), 0)
}
