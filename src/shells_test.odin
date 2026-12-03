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