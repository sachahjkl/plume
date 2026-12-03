package plume

// The Terminal panel and the project's recipes (src/md/features/recipes.md): shells and recipes run in the toolkit's
// local terminals (gt:terminal), each a view along the body's bottom edge. A place a compiler names in a row opens with
// Ctrl and a click; the places of a recipe's run are a list that F8 and Shift+F8 walk.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:unicode/utf8"
import "gt:platform"
import process "gt:process"
import "gt:tasks"
import "gt:term"
import terminal "gt:terminal"
import "gt:render"
import vt "gt:vt"
import i18n "gt:i18n"
import lucide "gt:lucide"
import "gt:ui"

VIEW_TERMINAL :: "terminal"
// The indented rows under a place that go with it (its code and caret, as Odin and gcc write them).
PLACE_DETAIL_ROWS :: 6
// The panel's height, in ems.
TERMINAL_EM :: 14

// A terminal of the panel: a shell, or a recipe's run.
Shell :: struct {
	app:    ^App,
	t:      ^terminal.Terminal,
	name:   string,   // its view's instance (owned): "shell 2", or "recipe build"
	title:  string,   // its tab's words (owned)
	dir:    string,   // where the relative paths of its output are taken from (owned)
	recipe: bool,
	focus:  bool,     // its grid takes the keyboard at its next build
	colours: vt.Colours,   // what its emulation was given last (a new scheme or theme gives it others)
}

// A place of the last recipe's run, its path absolute.
Found_Place :: struct {
	path:      string,
	line, col: int,
	kind:      Place_Kind,
	message:   string,
	detail:    string,   // the indented rows the compiler wrote under it (its code, its caret)
	recipe:    string,   // the recipe whose run said it ("": a find)
}

Shells :: struct {
	list:     [dynamic]^Shell,
	group:    terminal.Group,
	serial:   int,
	// the project's recipes, read by a worker when the folder is set (recipes_follow)
	recipes:  [dynamic]Recipe,
	problems: [dynamic]Recipe_Problem,
	arena:    runtime.Arena,        // the recipes' memory
	read_for: string,               // the folder they were read for (owned)
	due:      bool,                 // the folder changed: read again once the first frame is drawn
	reading:  int,                  // the ask in flight (answers of an older one are dropped)
	source:   ui.Palette_Source,
	last:     string,               // the last recipe run (owned; "": none)
	places:   [dynamic]Found_Place, // what F8 walks: the last run's places, or the last find's matches
	places_arena: runtime.Arena,
	diagnostics: [dynamic]Found_Place, // the last recipe's places: the editor's hints (hints.odin)
	diag_arena:  runtime.Arena,
	finders:  [dynamic]Finder,      // .plume/finders (in `arena`)
	place_at: int,                  // where F8 went last (-1: none)
}

shells_register :: proc(app: ^App) {
	ui.view_register(&app.views, VIEW_TERMINAL, shell_view, ui.View_Options{title = "Terminal", icon = lucide.TERMINAL, home = .Panel,
		home_place = {space = BODY_SPACE, edge = .Bottom}, extent_em = TERMINAL_EM,
		new_tab = proc(data: rawptr) { shell_new((^Shell)(data).app) }, new_tab_label = "New terminal"})
	s := &app.shells
	s.place_at = -1
	s.source = {name = "recipe", title = i18n.later("Recipes"), prefix = .Commands, plain = true, listed = true, remember = true,
		enter = i18n.later("Run"), read = recipes_read, act = recipes_act, user = app}
	ui.palette_add(&app.palette, &s.source)
}

// At the end: every terminal destroyed (its child ends with it), out of a build and before the window's State.
shells_destroy :: proc(app: ^App) {
	s := &app.shells
	for sh in s.list { shell_free(sh) }
	delete(s.list)
	terminal.group_destroy(&s.group)
	runtime.arena_destroy(&s.arena)
	runtime.arena_destroy(&s.places_arena)
	delete(s.recipes); delete(s.problems); delete(s.places)
	runtime.arena_destroy(&s.diag_arena)
	delete(s.diagnostics); delete(s.finders)
	delete(s.read_for); delete(s.last)
}

@(private = "file")
shell_free :: proc(sh: ^Shell) {
	terminal.destroy(sh.t)
	delete(sh.name); delete(sh.title); delete(sh.dir)
	free(sh)
}

// At each step, out of a build: a shell whose view was closed goes, its child with it.
shells_follow :: proc(app: ^App) {
	s := &app.shells
	for i := len(s.list) - 1; i >= 0; i -= 1 {
		sh := s.list[i]
		if ui.view_is_open(&app.views, VIEW_TERMINAL, sh.name) { continue }
		ordered_remove(&s.list, i)
		shell_free(sh)
	}
	recipes_follow(app)
}

// A new shell in the folder (else the home), shown.
shell_new :: proc(app: ^App) {
	s := &app.shells
	s.serial += 1
	shell_open(app, fmt.aprintf("shell %d", s.serial), "Terminal", nil, app.folder, nil, false)
}

// The panel: shown with its last terminal, or a new shell; shown, it hides.
terminal_toggle :: proc(app: ^App) {
	s := &app.shells
	if len(s.list) == 0 { shell_new(app); return }
	any_open := false
	for sh in s.list { if ui.view_is_open(&app.views, VIEW_TERMINAL, sh.name) { any_open = true } }
	if any_open {
		for sh in s.list { ui.view_close(&app.views, VIEW_TERMINAL, sh.name) }
		return
	}
	shell_new(app)
}

@(private = "file")
shell_open :: proc(app: ^App, name, title: string, command: []string, dir: string, env: []string, recipe: bool) -> ^Shell {
	context.allocator = runtime.heap_allocator()
	sh := new(Shell)
	sh^ = {app = app, name = name, title = strings.clone(title), dir = strings.clone(dir), recipe = recipe, focus = true}
	es := &app.settings.editor
	sh.colours = shell_colours(palette_of(es.scheme, app.theme_shown.light))
	sh.t = terminal.start(&app.main.state, {command = command, dir = dir, env = env, user = sh, colours = sh.colours,
		on_exit = proc(user: rawptr, code: int) { shell_exited((^Shell)(user), code) },
		on_fail = proc(user: rawptr, why: string) { say((^Shell)(user).app, "%s", why) }})
	terminal.group_add(&app.shells.group, sh.t)
	append(&app.shells.list, sh)
	ui.view_open(&app.views, VIEW_TERMINAL, sh, instance = sh.name)
	return sh
}

@(private = "file")
shell_view :: proc(v: ^ui.View, sh: ^Shell) {
	app := sh.app
	ui.view_title(v, sh.title)
	es := &app.settings.editor
	pal := palette_of(es.scheme, app.theme_shown.light)
	mono := editor_mono_face(&app.shared.fonts, &app.main.state, app.shared.font)
	size := es.font_size
	style := term.Style{fonts = &app.shared.fonts, font = mono, font_bold = mono, font_size = size, pad = 6,
		background = pal.background, selection = pal.selection, faint = 0.55, cursor_alpha = 0.85}
	if c := shell_colours(pal); c != sh.colours { sh.colours = c; terminal.recolour(sh.t, c) }
	terminal.build(sh.t, style, sh.focus)
	sh.focus = false
}

// The emulation's colours from the editor's scheme: its text and its ground, and the 16 a program asks for by number
// made from its colours, so that a compiler's red is the scheme's.
@(private = "file")
shell_colours :: proc(pal: Palette) -> (c: vt.Colours) {
	hex :: proc(x: ui.Color) -> u32 {
		b :: proc(v: f32) -> u32 { return u32(clamp(render.linear_to_srgb(v), 0, 1) * 255 + 0.5) }
		return b(x.r) << 24 | b(x.g) << 16 | b(x.b) << 8 | 0xff
	}
	c.foreground, c.background = hex(pal.text), hex(pal.background)
	k := pal.classes
	// black, red, green, yellow, blue, magenta, cyan, white; then their bright forms, the same
	named := [8]u32{hex(pal.gutter_text), hex(pal.removed), hex(pal.added), hex(pal.changed), hex(k[5]), hex(k[1]), hex(k[2]), hex(pal.text)}
	for x, i in named { c.named[i], c.named[i + 8] = x, x }
	return
}

// Before the main window's build and after it: a grid not built there has neither the keys nor the pointer.
shells_build_begin :: proc(app: ^App) { terminal.group_begin(&app.shells.group, &app.main.state) }
shells_build_end :: proc(app: ^App) { terminal.group_end(&app.shells.group, &app.main.state) }

// A window's events: Ctrl and a press on a place opens it; plume's own keys skip the shell; the rest goes to the
// terminals first.
shells_input :: proc(app: ^App, st: ^ui.State, events: []platform.Event) -> []platform.Event {
	s := &app.shells
	if len(s.list) == 0 { return events }
	for_shells := make([dynamic]platform.Event, 0, len(events), context.temp_allocator)
	for_plume := make([dynamic]platform.Event, 0, len(events), context.temp_allocator)
	for e in events {
		if e.kind == .Mouse_Press && e.button == .Left && e.mods == {.Ctrl} {
			if t := terminal.group_at(&s.group, st, e.pos); t != nil && place_click(app, t, e.pos) { continue }
		}
		if (e.kind == .Key_Press || e.kind == .Key_Release) && plume_key(e) { append(&for_plume, e); continue }
		append(&for_shells, e)
	}
	kept := terminal.group_events(&s.group, st, for_shells[:])
	append(&for_plume, ..kept)
	return for_plume[:]
}

// A key that is plume's even while a shell has the keyboard: a window's command bound with Ctrl and Shift (not the
// shell's copy and paste), or with a function key. Ctrl alone stays the shell's: its history (Ctrl+P, Ctrl+N, Ctrl+R),
// its word and line deletes (Ctrl+W, Ctrl+U) are what a person types there.
@(private = "file")
plume_key :: proc(e: platform.Event) -> bool {
	if e.mods >= {.Ctrl, .Shift} && (e.key == .C || e.key == .V) { return false }
	function := e.key >= .F1 && e.key <= .F12
	if !function && !(e.mods >= {.Ctrl, .Shift}) { return false }
	for a in Action {
		if ACTIONS[a].scope != .Window { continue }
		for k in ACTIONS[a].keys { if k.key == e.key && k.mods == e.mods { return true } }
	}
	return false
}

// The place under the pointer in a grid's row, opened: false when there is none.
@(private = "file")
place_click :: proc(app: ^App, t: ^terminal.Terminal, at: [2]f32) -> bool {
	v := terminal.view(t)
	cell := term.cell_at(v, at)
	row := terminal.row_text(t, cell.y)
	// (the row's cells to its bytes: a character outside ASCII is one cell and several bytes)
	byte_at := len(row)
	n := 0
	for _, i in row {
		if n == cell.x { byte_at = i; break }
		n += 1
	}
	for p in places_in_row(row) {
		if byte_at < p.from || byte_at >= p.to { continue }
		sh := shell_of(app, t)
		open_request(app, {path = place_path(sh != nil ? sh.dir : app.folder, p.path), line = p.line, col = max(p.col, 1)})
		return true
	}
	_ = utf8.RUNE_ERROR
	return false
}

@(private = "file")
shell_of :: proc(app: ^App, t: ^terminal.Terminal) -> ^Shell {
	for sh in app.shells.list { if sh.t == t { return sh } }
	return nil
}

// A path of a row made absolute from the folder its command ran in (temporary memory).
@(private = "file")
place_path :: proc(dir, p: string) -> string {
	if filepath.is_abs(p) || dir == "" { return path_clean(p) }
	joined, _ := filepath.join({dir, p}, context.temp_allocator)
	return path_clean(joined)
}

////////////////////////////////
// The recipes

// Runs the recipe `name`: in its own terminal ("recipe <name>"), the one of its last run taken over.
recipe_run :: proc(app: ^App, name: string) {
	s := &app.shells
	i := recipe_index(s.recipes[:], name)
	if i < 0 { return }
	r := s.recipes[i]
	context.allocator = runtime.heap_allocator()
	delete(s.last)
	s.last = strings.clone(name)
	view_name := fmt.aprintf("recipe %s", name)
	for sh, k in s.list {
		if sh.name != view_name { continue }
		ui.view_close(&app.views, VIEW_TERMINAL, sh.name)
		ordered_remove(&s.list, k)
		shell_free(sh)
		break
	}
	dir := app.folder
	if r.dir != "" { joined, _ := filepath.join({app.folder, r.dir}, context.temp_allocator); dir = joined }
	command: []string
	when ODIN_OS == .Windows {
		command = {"cmd.exe", "/d", "/c", strings.join(r.commands, " && ", context.temp_allocator)}
	} else {
		command = {"/bin/sh", "-ec", strings.join(r.commands, "\n", context.temp_allocator)}
	}
	runtime.arena_free_all(&s.places_arena)
	clear(&s.places)
	s.place_at = -1
	shell_open(app, view_name, name, command, dir, r.env, true)
}

recipe_rerun :: proc(app: ^App) {
	if app.shells.last != "" { recipe_run(app, app.shells.last) } else { palette_open_on(app, .Commands) }
}

@(private = "file")
recipes_read :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, q: ui.Palette_Question) {
	app := (^App)(src.user)
	a: ui.Palette_Answer
	al := ui.palette_answer_allocator(&a)
	items := make([dynamic]ui.Palette_Item, al)
	ORIGIN := [Recipe_Origin]string{.Plume = ".plume/recipes", .Just = "just", .Make = "make", .Package = "package.json", .Odin_Tool = "Odin tool"}
	for r in app.shells.recipes {
		detail := r.words != "" ? fmt.tprintf("%s · %s", r.words, ORIGIN[r.origin]) : ORIGIN[r.origin]
		append(&items, ui.palette_item_clone({id = r.name, title = r.name, detail = detail, icon = lucide.PLAY}, al))
	}
	for pr in app.shells.problems {
		append(&items, ui.palette_item_clone({id = "", title = fmt.tprintf("%s:%d", pr.file != "" ? pr.file : ".plume/recipes", pr.line), detail = pr.what, icon = lucide.ALERT_TRIANGLE}, al))
	}
	a.items = items[:]
	ui.palette_answer(q, &a)
}

@(private = "file")
recipes_act :: proc(p: ^ui.Command_Palette, src: ^ui.Palette_Source, c: ui.Palette_Choice) {
	if c.id != "" { recipe_run((^App)(src.user), c.id) }
}

// The folder changed: its recipes are read again, never before the first frame (src/md/features/opening.md).
recipes_follow :: proc(app: ^App) {
	s := &app.shells
	if app.phases[.First_Frame] == 0 || app.folder == s.read_for { return }
	context.allocator = runtime.heap_allocator()
	delete(s.read_for)
	s.read_for = strings.clone(app.folder)
	s.reading += 1
	j := new(Recipes_Job)
	j^ = {app = app, folder = strings.clone(app.folder), serial = s.reading, run_tools = !app.headless}
	if !tasks.add(&app.pool, recipes_job_run, j) { recipes_job_free(j) }
}

Recipes_Job :: struct {
	app:       ^App,
	folder:    string,
	serial:    int,
	run_tools: bool,              // an Odin tool's help is asked (it builds the tool: not in a test)
	arena:     runtime.Arena,
	recipes:   [dynamic]Recipe,
	problems:  [dynamic]Recipe_Problem,
	finders:   [dynamic]Finder,
}

@(private = "file")
recipes_job_free :: proc(j: ^Recipes_Job) {
	context.allocator = runtime.heap_allocator()
	runtime.arena_destroy(&j.arena)
	delete(j.folder)
	free(j)
}

@(private = "file")
recipes_job_run :: proc(data: rawptr) {
	j := (^Recipes_Job)(data)
	al := runtime.arena_allocator(&j.arena)
	context.allocator = al
	j.recipes = make([dynamic]Recipe, al)
	j.problems = make([dynamic]Recipe_Problem, al)
	j.finders = make([dynamic]Finder, al)
	read :: proc(folder: string, names: ..string) -> (text: string, ok: bool) {
		for n in names {
			path, _ := filepath.join({folder, n}, context.temp_allocator)
			data, err := os.read_entire_file(path, context.allocator)
			if err == nil { return string(data), true }
		}
		return
	}
	if text, ok := read(j.folder, ".plume/recipes"); ok {
		list, problems := recipes_parse(text, al)
		append(&j.recipes, ..list[:])
		append(&j.problems, ..problems[:])
	}
	if text, ok := read(j.folder, ".plume/finders"); ok {
		list, problems := finders_parse(text, al)
		append(&j.finders, ..list[:])
		append(&j.problems, ..problems[:])
	}
	if text, ok := read(j.folder, "justfile", "Justfile", ".justfile"); ok { recipes_of_just(text, &j.recipes, al) }
	if text, ok := read(j.folder, "Makefile", "makefile", "GNUmakefile"); ok { recipes_of_make(text, &j.recipes, al) }
	if text, ok := read(j.folder, "package.json"); ok {
		manager := "npm"
		switch {
		case file_there(j.folder, "bun.lock"), file_there(j.folder, "bun.lockb"): manager = "bun"
		case file_there(j.folder, "pnpm-lock.yaml"):                              manager = "pnpm"
		case file_there(j.folder, "yarn.lock"):                                   manager = "yarn"
		}
		recipes_of_package(text, manager, &j.recipes, al)
	}
	if j.run_tools { recipes_of_tools(j.folder, &j.recipes, al) }
	if !ui.post(&j.app.main.state, recipes_job_done, j) { recipes_job_free(j) }
}

@(private = "file")
file_there :: proc(folder, name: string) -> bool {
	path, _ := filepath.join({folder, name}, context.temp_allocator)
	return os.exists(path)
}

// Each tools/<name> with an Odin main: its commands, from its help (the toolbox's tools print them so).
@(private = "file")
recipes_of_tools :: proc(folder: string, out: ^[dynamic]Recipe, allocator: runtime.Allocator) {
	tools_dir, _ := filepath.join({folder, "tools"}, context.temp_allocator)
	entries, err := os.read_all_directory_by_path(tools_dir, context.temp_allocator)
	if err != nil { return }
	for e in entries {
		if e.type != .Directory { continue }
		main_path, _ := filepath.join({e.fullpath, "main.odin"}, context.temp_allocator)
		if !os.exists(main_path) { continue }
		ran := process.run({"odin", "run", fmt.tprintf("tools/%s", e.name), "--", "help"}, {dir = folder}, context.temp_allocator)
		// (a tool prints its help on its standard output or its error, by its exit code: both are read)
		help := len(ran.stdout) > 0 ? string(ran.stdout) : string(ran.stderr)
		if ran.started && help != "" { recipes_of_odin_tool(e.name, help, out, allocator) }
	}
}

@(private = "file")
recipes_job_done :: proc(data: rawptr, _: u64) {
	j := (^Recipes_Job)(data)
	app := j.app
	s := &app.shells
	if j.serial != s.reading { recipes_job_free(j); return }
	runtime.arena_destroy(&s.arena)
	s.arena = j.arena
	j.arena = {}
	clear(&s.recipes); clear(&s.problems); clear(&s.finders)
	append(&s.recipes, ..j.recipes[:])
	append(&s.problems, ..j.problems[:])
	append(&s.finders, ..j.finders[:])
	s.source.version += 1
	recipes_job_free(j)
}

////////////////////////////////
// The places of a recipe's run

// A recipe's run ended: its places are read from its whole output, on a worker (a text of any length).
@(private = "file")
shell_exited :: proc(sh: ^Shell, code: int) {
	app := sh.app
	if !sh.recipe { return }
	context.allocator = runtime.heap_allocator()
	j := new(Places_Job)
	j^ = {app = app, text = strings.clone(terminal.text(sh.t)), dir = strings.clone(sh.dir), code = code, name = strings.clone(sh.title)}
	// (the finders' patterns, for the worker to compile: a regular expression is not shared between threads)
	j.finders = make([]Finder, len(app.shells.finders))
	for f, i in app.shells.finders { j.finders[i] = {name = strings.clone(f.name), pattern = strings.clone(f.pattern), source = strings.clone(f.source), roles = slice.clone(f.roles)} }
	if !tasks.add(&app.pool, places_job_run, j) { places_job_free(j) }
}

Places_Job :: struct {
	app:    ^App,
	finders: []Finder,   // (heap)
	text:   string,
	dir:    string,
	name:   string,
	code:   int,
	places: [dynamic]Found_Place,
	arena:  runtime.Arena,
}

@(private = "file")
places_job_free :: proc(j: ^Places_Job) {
	context.allocator = runtime.heap_allocator()
	delete(j.text); delete(j.dir); delete(j.name)
	for f in j.finders { delete(f.name); delete(f.pattern); delete(f.source); delete(f.roles) }
	delete(j.finders)
	runtime.arena_destroy(&j.arena)
	free(j)
}

@(private = "file")
places_job_run :: proc(data: rawptr) {
	j := (^Places_Job)(data)
	al := runtime.arena_allocator(&j.arena)
	j.places = make([dynamic]Found_Place, al)
	ready := finders_ready(j.finders, runtime.heap_allocator())
	defer finders_ready_destroy(ready, runtime.heap_allocator())
	rows := strings.split_lines(j.text, context.allocator)
	defer delete(rows)
	for row, k in rows {
		for p in places_in_row_with(row, ready) {
			path := place_path(j.dir, p.path)
			if !os.exists(path) { continue }   // (a name that is no file of this machine is no place)
			// (the indented rows under it: the compiler's code and caret, a few at most)
			detail := strings.builder_make(context.temp_allocator)
			for n in k + 1 ..< min(k + 1 + PLACE_DETAIL_ROWS, len(rows)) {
				r := rows[n]
				if r == "" || (r[0] != ' ' && r[0] != '\t') { break }
				if strings.builder_len(detail) > 0 { strings.write_byte(&detail, '\n') }
				strings.write_string(&detail, strings.trim_right_space(r))
			}
			append(&j.places, Found_Place{path = strings.clone(path, al), line = p.line, col = p.col, kind = p.kind, message = strings.clone(p.message, al),
				detail = strings.clone(strings.to_string(detail), al), recipe = strings.clone(j.name, al)})
		}
		free_all(context.temp_allocator)
	}
	if !ui.post(&j.app.main.state, places_job_done, j) { places_job_free(j) }
}

@(private = "file")
places_job_done :: proc(data: rawptr, _: u64) {
	j := (^Places_Job)(data)
	app := j.app
	s := &app.shells
	runtime.arena_destroy(&s.places_arena)
	s.places_arena = j.arena
	j.arena = {}
	clear(&s.places)
	append(&s.places, ..j.places[:])
	s.place_at = -1
	// (the same places are the editor's hints: kept apart, a find replaces F8's list, never the hints)
	runtime.arena_destroy(&s.diag_arena)
	clear(&s.diagnostics)
	dal := runtime.arena_allocator(&s.diag_arena)
	for p in s.places {
		q := p
		q.path, q.message, q.detail, q.recipe = strings.clone(p.path, dal), strings.clone(p.message, dal), strings.clone(p.detail, dal), strings.clone(p.recipe, dal)
		append(&s.diagnostics, q)
	}
	hints_apply_all(app)
	warnings := 0
	for p in s.places { if p.kind == .Warning { warnings += 1 } }
	switch {
	case j.code == 0 && len(s.places) == 0: say(app, i18n.tr("%s: done"), j.name)
	case j.code == 0:                       say(app, i18n.tr("%s: done, %d warnings (F8)"), j.name, warnings)
	case len(s.places) == 0:                say(app, i18n.tr("%s: failed"), j.name)
	// (a place whose kind the compiler did not say counts with the errors of a run that failed)
	case:                                   say(app, i18n.tr("%s: failed, %d errors (F8)"), j.name, len(s.places) - warnings)
	}
	places_job_free(j)
}

// The next place of the last run (back: the one before), opened.
place_step :: proc(app: ^App, back: bool) {
	s := &app.shells
	n := len(s.places)
	if n == 0 { return }
	s.place_at = back ? (s.place_at <= 0 ? n - 1 : s.place_at - 1) : (s.place_at + 1) % n
	p := s.places[s.place_at]
	open_request(app, {path = p.path, line = p.line, col = max(p.col, 1)})
}