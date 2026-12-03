package plume

// The side panels (src/md/features/folder.md): the folder's files and find in its files, two views of the toolkit docked
// at the window's left edge (one alone has no tab strip; both, the toolkit's tabs). The files are the toolkit's
// ui.file_tree: folders read on its chores, its filter, its file acts and drags; plume gives it the open file and git's
// letters. Each panel's top is a dense title row whose acts show while the pointer is on it.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import host "gt:host"
import lucide "gt:lucide"
import tasks "gt:tasks"
import "gt:ui"

VIEW_FILES  :: "files"
// The dock space between the title bar and the status bar: the side panels' (the bars go across the whole window).
BODY_SPACE :: "body"
VIEW_SEARCH :: "search"
// The side panels' width, in ems.
SIDE_EM :: 17

// Git's state of the folder's files: a letter per changed file, by its path relative to the repository's top.
Git_Status :: struct {
	letters: map[string]u8,   // (heap keys)
	top:     string,          // the repository's top (heap; "": none)
	branch:  string,          // its branch (heap; "": none, or not a repository)
	asked:   bool,
	serial:  u64,
}

side_views_register :: proc(app: ^App) {
	vs := &app.views
	ui.view_register(vs, VIEW_FILES, files_view, ui.View_Options{title = "Files", icon = lucide.FOLDER_TREE, home = .Panel, home_place = {space = BODY_SPACE, edge = .Right}, extent_em = SIDE_EM, min_width_em = 10})
	ui.view_register(vs, VIEW_SEARCH, search_view, ui.View_Options{title = "Find in files", icon = lucide.FILE_SEARCH, home = .Panel, home_place = {space = BODY_SPACE, edge = .Right}, extent_em = SIDE_EM, min_width_em = 12})
	settings_view_register(app)
}

side_destroy :: proc(app: ^App) {
	ui.file_tree_destroy(&app.files)
	git_status_clear(&app.git_status)
	delete(app.git_status.letters)
}

@(private = "file")
git_status_clear :: proc(g: ^Git_Status) {
	for k in g.letters { delete(k, runtime.heap_allocator()) }
	clear(&g.letters)
	delete(g.top, runtime.heap_allocator())
	delete(g.branch, runtime.heap_allocator())
	g.top, g.branch = "", ""
}

// The folder of the tree and of find in files; its panel shown.
folder_set :: proc(app: ^App, path: string) {
	context.allocator = runtime.heap_allocator()
	if app.folder != path {
		delete(app.folder)
		app.folder = strings.clone(path)
	}
	ui.file_tree_set_root(&app.files, app.folder)
	app.palette_state.sources.files_due = true
	app.files.type_filters = false
	app.files.no_system_drops = true   // (files dropped on the window open in tabs: app_input)
	files_show(app)
	git_status_ask(app)
	session_dirty(app)
	host.host_settle(&app.main)
}

files_show :: proc(app: ^App) {
	if !ui.view_is_open(&app.views, VIEW_FILES) { ui.view_open(&app.views, VIEW_FILES, app) }
}

files_shown :: proc(app: ^App) -> bool { return ui.view_is_open(&app.views, VIEW_FILES) }

files_toggle :: proc(app: ^App) {
	if files_shown(app) { ui.view_close(&app.views, VIEW_FILES); return }
	if app.folder == "" {
		if d := current_doc(app); d != nil && d.path != "" { folder_set(app, filepath.dir(d.path)); return }
		folder_dialog(app)
		return
	}
	files_show(app)
}

// A panel's top: its title in small capitals, weak, and its acts at the right while the pointer is on the row (or the
// keyboard is in it). Returns the row's box: a caller builds its acts in it.
side_header :: proc(id, title: string) -> (shown: bool) {
	em := ui.font_size()
	ui.next({width = ui.fill(), height = ui.px(ui.dense(em * 2.1))})
	row := ui.build_box({.Hot_Within}, id)
	ui.push_parent(row)
	ui.space(ui.SPACE_3)
	ui.next({width = ui.fill(), height = ui.pct(1), font_size = em * 0.8})
	if ui.tags("weak") { ui.label(fmt.tprintf("%s###title", strings.to_upper(title, context.temp_allocator))) }
	return ui.hot_within(row.key)
}

side_header_end :: proc() {
	ui.space(ui.SPACE_2)
	ui.pop_parent()
}

// A small act of a panel's title row: its icon, its words as a tooltip.
side_act :: proc(id, icon, tip: string) -> bool {
	em := ui.font_size()
	ui.next({width = ui.px(em * 1.7), height = ui.px(em * 1.7), radius = em * 0.3})
	return ui.button(id, icon = icon, o = {face = .Ghost, tip = tip, icon_font = ui.lucide_icons()}).clicked
}

// The folder's files.
files_view :: proc(v: ^ui.View, app: ^App) {
	ui.view_title(v, app.folder != "" ? filepath.base(app.folder) : tr("Files"))
	t := &app.files
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
	if ui.column(id = "###files") {
		if side_header("###files_head", app.folder != "" ? filepath.base(app.folder) : tr("Files")) && app.folder != "" {
			if side_act("files_new", lucide.FILE_PLUS, tr("New file")) { ui.file_tree_command_run(t, "file_tree.new_file") }
			if side_act("files_new_folder", lucide.FOLDER_PLUS, tr("New folder")) { ui.file_tree_command_run(t, "file_tree.new_folder") }
			if side_act("files_refresh", lucide.REFRESH_CW, tr("Read the folder again")) { ui.file_tree_refresh(t); git_status_ask(app) }
			if side_act("files_collapse", lucide.LIST_CHEVRONS_DOWN_UP, tr("Close every folder")) { ui.file_tree_command_run(t, "file_tree.collapse_all") }
			if side_act("files_open", lucide.FOLDER_OPEN, ui.command_tip(ACTIONS[.Open_Folder])) { folder_dialog(app) }
		}
		side_header_end()
		if app.folder == "" {
			ui.next({width = ui.fill(), height = ui.fill()})
			if ui.empty_state("###files_empty", {icon = lucide.FOLDER_TREE, title = tr("No folder"), actions = {{text = tr("Open a folder…"), icon = lucide.FOLDER_OPEN}}}) == 0 { folder_dialog(app) }
			return
		}
		if d := current_doc(app); d != nil && d.path != t.open_file { ui.file_tree_set_open_file(t, d.path) }
		ui.next({width = ui.fill(), height = ui.fill()})
		if shown, ok := ui.file_tree("###tree", t); ok {
			for i in shown.first ..< shown.last {
				letter, tag := git_letter(app, i)
				ui.file_tree_row(t, i, {trailing = letter, trailing_tag = tag})
			}
		}
		if t.chosen >= 0 {
			if p := ui.file_tree_path(t, t.chosen); p != "" { open_request(app, {path = strings.clone(p, context.temp_allocator)}) }
		}
	}
}

// A row's git letter and its colour: M changed (warn), A added (good), U not tracked (good), D removed (bad).
@(private = "file")
git_letter :: proc(app: ^App, i: int) -> (letter, tag: string) {
	g := &app.git_status
	if len(g.letters) == 0 || g.top == "" { return "", "" }
	e := ui.file_tree_entry(&app.files, i)
	if e.folder { return "", "" }
	path := ui.file_tree_path(&app.files, i)
	rel, err := filepath.rel(g.top, path, context.temp_allocator)
	if err != nil { return "", "" }
	rel, _ = strings.replace_all(rel, "\\", "/", context.temp_allocator)
	c, ok := g.letters[rel]
	if !ok { return "", "" }
	switch c {
	case 'M':      return "M", "warn"
	case 'A':      return "A", "good"
	case '?':      return "U", "good"
	case 'D':      return "D", "bad"
	case 'R':      return "R", "warn"
	}
	return "", ""
}

////////////////////////////////
// git status, on a worker

Git_Status_Job :: struct {
	app:     ^App,
	serial:  u64,
	folder:  string,
	top:     string,
	branch:  string,
	letters: map[string]u8,
}

// The folder's git letters asked again (a folder set, a save, the tree read again). Held back with the optional work.
git_status_ask :: proc(app: ^App) {
	if app.folder == "" || app.hold_optional { return }
	context.allocator = runtime.heap_allocator()
	app.git_status.serial += 1
	j := new(Git_Status_Job)
	j^ = {app = app, serial = app.git_status.serial, folder = strings.clone(app.folder)}
	j.letters = make(map[string]u8)
	if !tasks.add(&app.bg, git_status_run, j) { git_status_job_free(j) }
}

@(private = "file")
git_status_job_free :: proc(j: ^Git_Status_Job) {
	context.allocator = runtime.heap_allocator()
	for k in j.letters { delete(k) }
	delete(j.letters)
	delete(j.folder)
	delete(j.top)
	delete(j.branch)
	free(j)
}

@(private = "file")
git_status_run :: proc(data: rawptr) {
	j := (^Git_Status_Job)(data)
	context.allocator = runtime.heap_allocator()
	st, out, _, err := os.process_exec({working_dir = j.folder, command = {"git", "rev-parse", "--show-toplevel"}}, context.temp_allocator)
	if err == nil && st.success {
		j.top = strings.clone(strings.trim_space(string(out)))
		if st3, out3, _, err3 := os.process_exec({working_dir = j.top, command = {"git", "branch", "--show-current"}}, context.temp_allocator); err3 == nil && st3.success {
			j.branch = strings.clone(strings.trim_space(string(out3)))
		}
		st2, out2, _, err2 := os.process_exec({working_dir = j.top, command = {"git", "status", "--porcelain=v1", "-uall"}}, context.temp_allocator)
		if err2 == nil && st2.success {
			for line in strings.split_lines(string(out2), context.temp_allocator) {
				if len(line) < 4 { continue }
				x, y := line[0], line[1]
				path := line[3:]
				if i := strings.index(path, " -> "); i >= 0 { path = path[i + 4:] }
				path = strings.trim(path, "\"")
				c := y != ' ' ? y : x
				if x == '?' { c = '?' } else if x == 'A' { c = 'A' } else if x == 'R' { c = 'R' }
				j.letters[strings.clone(path)] = c
			}
		}
	}
	if !ui.post(&j.app.main.state, git_status_done, j) { git_status_job_free(j) }
}

@(private = "file")
git_status_done :: proc(data: rawptr, _: u64) {
	j := (^Git_Status_Job)(data)
	defer git_status_job_free(j)
	g := &j.app.git_status
	if j.serial != g.serial { return }
	git_status_clear(g)
	g.top, j.top = j.top, ""
	g.branch, j.branch = j.branch, ""
	for k, v in j.letters { g.letters[k] = v }
	clear(&j.letters)
	host.host_settle(&j.app.main)
}
