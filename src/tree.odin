package plume

// The folder's files, a panel of the dock (src/md/features/folder.md): a tree read a folder at a time by a worker when it
// is opened, its rows a list of the toolkit (ui.vlist: only the rows in view are built). A click opens a file in a tab.
// The rows are made again only when a folder is opened, closed or read.

import "base:runtime"
import "core:fmt"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import fsx "gt:fsx"
import host "gt:host"
import lucide "gt:lucide"
import tasks "gt:tasks"
import "gt:ui"

// The share of the room the folder's files take beside the documents when the panel is shown.
FILES_SHARE :: 0.22

Tree_Entry :: struct {
	name: string,   // (heap)
	dir:  bool,
}

Tree_Row :: struct {
	path:  string,   // (heap)
	name:  string,   // a slice of path
	depth: int,
	dir:   bool,
	open:  bool,
}

Tree :: struct {
	read:     map[string][]Tree_Entry,   // a folder's entries, by its path (heap keys)
	asked:    map[string]bool,           // folders a worker reads now
	open:     map[string]bool,           // the folders shown open (heap keys)
	rows:     [dynamic]Tree_Row,
	ids:      [dynamic]u64,
	labels:   [dynamic]string,
	version:  u64,
	stale:    bool,
	vl:       ui.Virtual_List,
}

tree_destroy :: proc(t: ^Tree) {
	context.allocator = runtime.heap_allocator()
	for k, entries in t.read {
		delete(k)
		for e in entries { delete(e.name) }
		delete(entries)
	}
	delete(t.read)
	for k in t.asked { delete(k) }
	delete(t.asked)
	for k in t.open { delete(k) }
	delete(t.open)
	rows_clear(t)
	delete(t.rows)
	delete(t.ids)
	delete(t.labels)
	ui.vlist_destroy(&t.vl)
}

@(private = "file")
rows_clear :: proc(t: ^Tree) {
	for r in t.rows { delete(r.path, runtime.heap_allocator()) }
	clear(&t.rows)
	clear(&t.ids)
	clear(&t.labels)
}

// The folder of the tree and of find in files; its panel shown.
folder_set :: proc(app: ^App, path: string) {
	context.allocator = runtime.heap_allocator()
	tree_destroy(&app.tree)
	app.tree = {}
	clean := path_clean(path)
	delete(app.folder)
	app.folder = strings.clone(clean)
	app.tree.open[strings.clone(clean)] = true
	app.tree.stale = true
	if !ui.dock_has(&app.dock, u32(Panel.Files)) { files_show(app) }
	session_dirty(app)
	host.host_settle(&app.main)
}

// The panel at the left of the documents.
files_show :: proc(app: ^App) {
	target := app.current != 0 ? ui.dock_beside(&app.dock, app.current, .Left) : ui.dock_with(&app.dock, 0)
	ui.dock_add(&app.dock, u32(Panel.Files), target)
	ui.dock_activate(&app.dock, u32(Panel.Files))
	// (a fifth of the room: the split the panel made, its side a)
	if leaf := ui.dock_leaf_of(&app.dock, u32(Panel.Files)); leaf != ui.DOCK_NONE {
		split := app.dock.nodes[leaf].parent
		if split != ui.DOCK_NONE && app.dock.nodes[split].a == leaf { ui.dock_set_split(&app.dock, split, FILES_SHARE, false) }
	}
}

files_toggle :: proc(app: ^App) {
	if ui.dock_has(&app.dock, u32(Panel.Files)) { ui.dock_close(&app.dock, u32(Panel.Files)); return }
	if app.folder == "" {
		if d := current_doc(app); d != nil && d.path != "" { folder_set(app, filepath.dir(d.path)); return }
		folder_dialog(app)
		return
	}
	files_show(app)
}

// The rows made again from what is read and open: a pass over the rows shown (on a change, never per frame).
@(private = "file")
tree_rows_make :: proc(app: ^App) {
	t := &app.tree
	context.allocator = runtime.heap_allocator()
	rows_clear(t)
	add :: proc(app: ^App, dir: string, depth: int) {
		t := &app.tree
		entries, ok := t.read[dir]
		if !ok {
			tree_read_ask(app, dir)
			return
		}
		for e in entries {
			path := path_join({dir, e.name}, runtime.heap_allocator())
			open := e.dir && t.open[path]
			append(&t.rows, Tree_Row{path = path, name = path[len(path) - len(e.name):], depth = depth, dir = e.dir, open = open})
			if open { add(app, path, depth + 1) }
		}
	}
	if app.folder != "" { add(app, app.folder, 0) }
	for r in t.rows {
		append(&t.ids, hash_string(r.path))
		append(&t.labels, r.name)
	}
	t.version += 1
	t.stale = false
}

@(private = "file")
hash_string :: proc(s: string) -> u64 {
	h: u64 = 14695981039346656037
	for i in 0 ..< len(s) { h = (h ~ u64(s[i])) * 1099511628211 }
	return h
}

Tree_Read :: struct {
	app:     ^App,
	dir:     string,   // (heap)
	entries: []Tree_Entry,
}

@(private = "file")
tree_read_ask :: proc(app: ^App, dir: string) {
	t := &app.tree
	if t.asked[dir] || app.hold_optional { return }
	context.allocator = runtime.heap_allocator()
	t.asked[strings.clone(dir)] = true
	r := new(Tree_Read)
	r^ = {app = app, dir = strings.clone(dir)}
	if !tasks.add(&app.io, tree_read_run, r) { delete(r.dir); free(r) }
}

@(private = "file")
tree_read_run :: proc(data: rawptr) {
	r := (^Tree_Read)(data)
	context.allocator = runtime.heap_allocator()
	found, err := fsx.read_folder(r.dir, context.temp_allocator)
	out := make([dynamic]Tree_Entry)
	if err == nil {
		for e in found {
			if e.name == ".git" { continue }
			append(&out, Tree_Entry{name = strings.clone(e.name), dir = e.kind == .Directory})
		}
	}
	slice.sort_by(out[:], proc(a, b: Tree_Entry) -> bool {
		if a.dir != b.dir { return a.dir }
		return strings.to_lower(a.name, context.temp_allocator) < strings.to_lower(b.name, context.temp_allocator)
	})
	r.entries = out[:]
	if !ui.post(&r.app.main.state, tree_read_done, r) { tree_read_free(r) }
}

@(private = "file")
tree_read_free :: proc(r: ^Tree_Read) {
	context.allocator = runtime.heap_allocator()
	for e in r.entries { delete(e.name) }
	delete(r.entries)
	delete(r.dir)
	free(r)
}

@(private = "file")
tree_read_done :: proc(data: rawptr, _: u64) {
	r := (^Tree_Read)(data)
	app := r.app
	t := &app.tree
	context.allocator = runtime.heap_allocator()
	if key, ok := t.read[r.dir]; ok { _ = key; tree_read_free(r); return }
	t.read[strings.clone(r.dir)] = r.entries
	r.entries = nil
	tree_read_free(r)
	t.stale = true
	host.host_settle(&app.main)
}

// The panel: the folder's name, then its rows.
files_build :: proc(app: ^App) {
	t := &app.tree
	if t.stale { tree_rows_make(app) }
	em := ui.font_size()
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
	if ui.column(id = "###files") {
		ui.next({width = ui.fill(), height = ui.px(em * 2)})
		if ui.row(.Center) {
			ui.space(ui.SPACE_2)
			ui.next({width = ui.fill()})
			if ui.tags("weak") { ui.label(fmt.tprintf("%s###files_name", strings.to_upper(filepath.base(app.folder), context.temp_allocator))) }
			if ui.button("files_folder", icon = lucide.FOLDER_OPEN, o = {tip = ui.command_tip(ACTIONS[.Open_Folder]), icon_font = ui.lucide_icons()}).clicked { folder_dialog(app) }
		}
		if app.folder == "" {
			ui.next({width = ui.fill(), height = ui.fill()})
			if ui.empty_state("###files_empty", {icon = lucide.FOLDER_TREE, title = tr("No folder"), actions = {{text = tr("Open a folder…"), icon = lucide.FOLDER_OPEN}}}) == 0 { folder_dialog(app) }
			return
		}
		ui.next({width = ui.fill(), height = ui.fill()})
		current := ""
		if d := current_doc(app); d != nil { current = d.path }
		if rows, ok := ui.vlist("###files_list", &t.vl, t.ids[:], t.labels[:], nil, t.version); ok {
			for i in rows.first ..< rows.last {
				r := t.rows[i]
				ui.next({width = ui.fill(), height = ui.px(ui.dense(em * 1.7))})
				row := ui.list_row(&t.vl, i, "", true)
				if ui.parent(row.box) {
					ui.next({width = ui.fill(), height = ui.pct(1)})
					if ui.row(.Center) {
						ui.space(em * 0.8 * f32(r.depth) + em * 0.4)
						icon := r.dir ? (r.open ? lucide.CHEVRON_DOWN : lucide.CHEVRON_RIGHT) : lucide.FILE
						ui.next({width = ui.px(em * 1.4), height = ui.pct(1), font = ui.lucide_icons(), font_size = em * 0.85, text_align = .Center})
						if ui.tags("weak") { ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###ti%d", icon, i)) }
						ui.next({width = ui.fill()})
						if r.path == current { if ui.tags("bright") { ui.label(fmt.tprintf("%s###tn%d", r.name, i)) } } else { ui.label(fmt.tprintf("%s###tn%d", r.name, i)) }
					}
				}
				if row.clicked { tree_click(app, i) }
			}
		}
	}
}

@(private = "file")
tree_click :: proc(app: ^App, i: int) {
	t := &app.tree
	if i < 0 || i >= len(t.rows) { return }
	r := t.rows[i]
	context.allocator = runtime.heap_allocator()
	if r.dir {
		if r.open {
			for k in t.open { if k == r.path { delete_key(&t.open, k); delete(k); break } }
		} else {
			t.open[strings.clone(r.path)] = true
		}
		t.stale = true
		return
	}
	open_request(app, {path = r.path})
}
