package plume

// The files plume remembers: the recent ones, the most recent first, in a small file of the state folder (gt:store),
// read once at the start and written by its store's worker: a frame reads and changes it in memory only.

import "base:runtime"
import "core:path/filepath"
import "core:strings"
import store "gt:store"
import "gt:ui"

RECENT_KEPT :: 50

Memory :: struct {
	files:   store.Store,      // path -> "" (the order is the list's)
	recent:  [dynamic]string,  // (owned)
	version: u64,
}

memory_open :: proc(app: ^App) {
	store.open(&app.memory.files, app.headless ? "" : state_path("recent.txt"))
	recent_mirror(app)
}

memory_close :: proc(app: ^App) {
	m := &app.memory
	store.close(&m.files)
	for p in m.recent { delete(p) }
	delete(m.recent)
}

// A file first of the list (and of the desktop's recent files).
recent_add :: proc(app: ^App, path: string) {
	if path == "" { return }
	m := &app.memory
	entries := make([dynamic]store.Entry, 0, RECENT_KEPT, context.temp_allocator)
	append(&entries, store.Entry{path, "1"})
	for e in store.list(&m.files) {
		if e.key == path { continue }
		if len(entries) < RECENT_KEPT { append(&entries, e) }
	}
	store.replace(&m.files, entries[:])
	recent_mirror(app)
	launch(app, .Recent, path)
}

recent_forget :: proc(app: ^App, path: string) {
	store.remove(&app.memory.files, path)
	recent_mirror(app)
}

@(private = "file")
recent_mirror :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()
	m := &app.memory
	for p in m.recent { delete(p) }
	clear(&m.recent)
	for k in store.keys(&m.files) { append(&m.recent, strings.clone(k)) }
	m.version += 1
}

recent_label :: proc(path: string) -> (name, folder: string) { return filepath.base(path), filepath.dir(path) }

_ :: ui
