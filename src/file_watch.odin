package plume

// The open files followed on the disk (src/md/features/file-watch.md): a thread of its own waits on their folders
// (fsx.Watch) and compares each file's time with the one taken when it was read or written. A file that changed comes to
// the interface's thread: a tab with no edit reads it again (its caret kept); a tab with edits says so and the person
// chooses (read it again, or keep the edits and write over it at the next save).

import "base:runtime"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import "core:thread"
import fsx "gt:fsx"
import host "gt:host"
import "gt:ui"

Doc_Watch :: struct {
	watch:  fsx.Watch,
	thread: ^thread.Thread,
	app:    ^App,
	mutex:  sync.Mutex,
	files:  map[string]i64,   // each open file and its time as last read or written (heap)
}

doc_watch_start :: proc(app: ^App) {
	if app.headless && !app.watch_in_tests { return }
	d := &app.doc_watch
	d.app = app
	d.files = make(map[string]i64, runtime.heap_allocator())
	d.thread = thread.create_and_start_with_poly_data(d, doc_watch_run)
}

doc_watch_stop :: proc(app: ^App) {
	d := &app.doc_watch
	if d.thread == nil { return }
	fsx.watch_stop(&d.watch)
	thread.join(d.thread)
	thread.destroy(d.thread)
	fsx.watch_close(&d.watch)
	files_clear(d)
	delete(d.files)
	d^ = {}
}

@(private = "file")
files_clear :: proc(d: ^Doc_Watch) {
	for k in d.files { delete(k, runtime.heap_allocator()) }
	clear(&d.files)
}

// The open files and their times handed to the thread; their folders watched. No system call here.
doc_watch_follow :: proc(app: ^App) {
	d := &app.doc_watch
	if d.thread == nil { return }
	heap := runtime.heap_allocator()
	folders := make([dynamic]string, context.temp_allocator)
	sync.lock(&d.mutex)
	files_clear(d)
	for doc in app.docs {
		if doc.path == "" || doc.stamp == 0 { continue }
		d.files[strings.clone(doc.path, heap)] = doc.stamp
		dir := filepath.dir(doc.path)
		seen := false
		for f in folders { if f == dir { seen = true } }
		if !seen { append(&folders, dir) }
	}
	sync.unlock(&d.mutex)
	fsx.watch_set(&d.watch, folders[:])
}

@(private = "file")
doc_watch_run :: proc(d: ^Doc_Watch) {
	if !fsx.watch_open(&d.watch) { return }
	for {
		changed, closed := fsx.watch_wait(&d.watch)
		if closed { break }
		if len(changed) > 0 { doc_watch_check(d) }
		free_all(context.temp_allocator)
	}
}

@(private = "file")
doc_watch_check :: proc(d: ^Doc_Watch) {
	sync.lock(&d.mutex)
	paths := make([dynamic]string, context.temp_allocator)
	stamps := make([dynamic]i64, context.temp_allocator)
	for k, v in d.files { append(&paths, strings.clone(k, context.temp_allocator)); append(&stamps, v) }
	sync.unlock(&d.mutex)
	for p, i in paths {
		_, now, ok := fsx.stat(p)
		if !ok || now == stamps[i] { continue }
		sync.lock(&d.mutex)
		if _, still := d.files[p]; still { d.files[p] = now }   // (told once)
		sync.unlock(&d.mutex)
		heap := runtime.heap_allocator()
		c := new(Doc_Changed, heap)
		c^ = {app = d.app, path = strings.clone(p, heap), stamp = now}
		if !ui.post(&d.app.main.state, doc_changed_on_disk, c) { doc_changed_free(c) }
	}
}

@(private = "file")
Doc_Changed :: struct {
	app:   ^App,
	path:  string,
	stamp: i64,
}

@(private = "file")
doc_changed_free :: proc(c: ^Doc_Changed) {
	heap := runtime.heap_allocator()
	delete(c.path, heap)
	free(c, heap)
}

@(private = "file")
doc_changed_on_disk :: proc(data: rawptr, _: u64) {
	c := (^Doc_Changed)(data)
	defer doc_changed_free(c)
	disk_changed(c.app, c.path, c.stamp)
}

// A file changed on the disk (the watch's thread found it, or a test says so).
disk_changed :: proc(app: ^App, path: string, stamp: i64) {
	d := doc_by_path(app, path)
	if d == nil || d.state != .Ready || stamp == d.stamp || app.saving > 0 { return }
	name := filepath.base(path)
	if doc_edited(d) {
		d.disk_changed = true
		d.disk_stamp = stamp
	} else {
		load_ask(app, d)
		say(app, tr("%s changed on the disk and is read again"), name)
	}
	host.host_settle(&app.main)
}

// The bar over a document whose file changed while it holds edits: read it again, or keep the edits.
disk_bar_build :: proc(app: ^App, d: ^Doc) {
	if !d.disk_changed { return }
	ui.next({width = ui.fill(), height = ui.children_sum(), bg = ui.color("warn_button background")})
	if ui.row(.Center, id = "###disk_bar") {
		ui.space(ui.SPACE_2)
		ui.next({width = ui.fill()})
		if ui.tags("warn") { ui.label(tr("The file changed on the disk while this tab holds edits.")) }
		if ui.button("disk_read", tr("Read it again")).clicked { d.disk_changed = false; load_ask(app, d) }
		// (the file as it is now becomes the one the edits write over: the next save writes, the next change asks again)
		if ui.button("disk_keep", tr("Keep my edits")).clicked { d.disk_changed = false; d.stamp = d.disk_stamp; doc_watch_follow(app) }
		ui.space(ui.SPACE_2)
	}
}
