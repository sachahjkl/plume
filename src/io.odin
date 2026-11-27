package plume

// What waits on the disk: reading a file, writing it, colouring blocks of text. Each is a task of a pool (gt:tasks),
// never the interface's thread; its answer comes back with ui.post and finds the document by its id (a document closed
// since: the answer is let go). A large file shows its start first: the worker reads its first part, posts it, then
// reads the rest (src/md/features/opening.md).

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sync"
import fsx "gt:fsx"
import host "gt:host"
import syntax "gt:syntax"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

// A file past this size shows its first PARTIAL_BYTES before the rest is read.
PARTIAL_FROM  :: 4 * 1024 * 1024
PARTIAL_BYTES :: 256 * 1024
// The bytes the language is guessed from, when the name does not say it.
GUESS_BYTES :: 16 * 1024

Load :: struct {
	app:       ^App,
	id:        u32,
	path:      string,    // (heap)
	restore:   string,    // the session's copy of the text, read instead of the file ("": none; heap)
	// (with "restore": the encoding and the ending the text is written in, and the file's time when the session kept it)
	encoding:  text.Encoding,
	ending:    text.Ending,
	kept_stamp: i64,
	// the answer
	version:   ^text.Version,
	partial:   bool,
	mixed:     bool,      // its lines end in both ways (written with the ending most have)
	read_only: bool,
	stamp:     i64,
	size:      i64,
	new_file:  bool,      // no file has the name: an empty text, the save makes it
	failure:   Failure,
	language:  syntax.Language,
	has_language: bool,
}

// The document's file asked of a worker.
load_ask :: proc(app: ^App, d: ^Doc) {
	context.allocator = runtime.heap_allocator()
	d.state = .Loading
	d.opened_ms = ui.now_ms()
	l := new(Load)
	l^ = {app = app, id = d.id, path = strings.clone(d.path), restore = strings.clone(d.restore), encoding = d.encoding, ending = d.ending, kept_stamp = d.stamp}
	if !tasks.add(&app.io, load_run, l, {urgent = true}) { load_free(l) }
}

@(private = "file")
load_free :: proc(l: ^Load) {
	context.allocator = runtime.heap_allocator()
	text.release(l.version)
	delete(l.path)
	delete(l.restore)
	free(l)
}

@(private = "file")
load_run :: proc(data: rawptr) {
	l := (^Load)(data)
	context.allocator = runtime.heap_allocator()
	l.language, l.has_language = syntax.language_of_file(filepath.base(l.path))
	size, stamp, ok := fsx.stat(l.path)
	l.stamp, l.size = stamp, size
	// (a name that is there but is no regular file, a pipe or a device: never read, never written over)
	there := ok || (l.path != "" && os.exists(l.path))
	if there && !ok {
		l.failure = .Not_File
		post_load(l)
		return
	}
	if l.restore != "" {
		// (unsaved text the session kept, as the model's lines: the document as it was left, in the encoding and the ending
		// the session kept; the file's time is compared with the one the session kept by load_done)
		bytes, read_ok := fsx.read_all(l.restore, context.temp_allocator)
		if read_ok {
			l.version = text.from_text(string(bytes))
			guess(l, string(bytes[:min(len(bytes), GUESS_BYTES)]))
			l.read_only = ok && !can_write(l)
			post_load(l)
			return
		}
		delete(l.restore)
		l.restore = ""
	}
	if !ok {
		// (a name with no file: an empty text the save makes, as a terminal's "plume new.txt" asks)
		l.new_file = true
		l.version = text.from_text("")
		l.encoding, l.ending = .Utf8, .Lf
		post_load(l)
		return
	}
	l.read_only = !can_write(l)
	if size > PARTIAL_FROM {
		// the first screen at once: the start of the file, cut at its last whole line
		head := make([]u8, PARTIAL_BYTES, context.temp_allocator)
		n, read_ok := fsx.read_at(l.path, 0, head)
		if read_ok && n > 0 {
			cut := n
			for cut > 0 && head[cut - 1] != '\n' { cut -= 1 }
			if cut == 0 { cut = n }
			// (UTF-16 little endian: a line break is 0A 00, its second byte taken too)
			if cut % 2 == 1 && cut < n && head[0] == 0xff && head[1] == 0xfe { cut += 1 }
			// (a cut inside a character is harmless: this text is shown, never written)
			decoded, enc, ending, err := text.decode(head[:cut], context.temp_allocator)
			if err == .Binary { l.failure = .Binary; post_load(l); return }
			// (UTF-16 cut inside a pair: no start shown, the whole file says whether it is whole)
			if err == .None {
				first := new(Load)
				first^ = l^
				first.path, first.restore = strings.clone(l.path), ""
				first.version = text.from_text(decoded)
				first.encoding, first.ending, first.partial = enc, ending, true
				guess(first, decoded)
				post_load(first)
			}
		}
	}
	bytes, read_ok := fsx.read_all(l.path, context.allocator)
	if !read_ok {
		l.failure = .Unreadable
		post_load(l)
		return
	}
	defer delete(bytes)
	decoded, enc, ending, err := text.decode(bytes, context.allocator, &l.mixed)
	defer delete(decoded)
	switch err {
	case .None:
	case .Binary:  l.failure = .Binary; post_load(l); return
	case .Invalid: l.failure = .Not_Exact; post_load(l); return
	}
	l.version = text.from_text(decoded)
	l.encoding, l.ending = enc, ending
	guess(l, decoded)
	post_load(l)
}

// The language of a text the name does not say: its start read (gt:syntax's guess).
@(private = "file")
guess :: proc(l: ^Load, decoded: string) {
	if l.has_language { return }
	head := decoded[:min(len(decoded), GUESS_BYTES)]
	if lang, ok := syntax.guess(head); ok && lang.highlight { l.language, l.has_language = lang, true }
}

// Whether the person can write the file: opened for writing (nothing written), what the system says for this user. Root
// can write a file of mode 444: it is not read-only for root. A test sets App.writable to give the fact.
writable :: proc(path: string) -> bool {
	f, err := os.open(path, {.Write})
	if err != nil { return false }
	os.close(f)
	return true
}

@(private = "file")
can_write :: proc(l: ^Load) -> bool { return l.app.writable != nil ? l.app.writable(l.path) : writable(l.path) }

// The answer posted once the window is there (a file asked on the command line is read while the window opens).
@(private = "file")
post_load :: proc(l: ^Load) {
	sync.one_shot_event_wait(&l.app.ready)
	if !ui.post(&l.app.main.state, load_done, l) { load_free(l) }
}

// On the interface's thread: the text given to its document (a document closed since lets it go).
@(private = "file")
load_done :: proc(data: rawptr, _: u64) {
	l := (^Load)(data)
	defer load_free(l)
	app := l.app
	d := doc_by_id(app, l.id)
	if d == nil { return }
	if l.failure != .None {
		d.state, d.failure = .Failed, l.failure
		host.host_settle(&app.main)
		return
	}
	// (the whole file after its start: the selections and the view stay)
	d.encoding, d.ending, d.read_only = l.encoding, l.ending, l.read_only
	d.stamp, d.size = l.stamp, l.size
	d.language, d.has_language = l.language, l.has_language
	restored := l.restore != ""
	doc_set_version(d, l.version, !restored)
	doc_clear_history(d)
	d.state = l.partial ? .Partial : .Ready
	d.disk_changed = false
	if restored {
		// (the text the session kept is unsaved: the file's version is what is saved, read when it is asked)
		text.release(d.saved)
		d.saved = nil
		// (the file changed since the session kept the text: the edits are on another text, the person chooses, and a
		// save asks before it writes over it)
		if l.kept_stamp != 0 && l.stamp != 0 && l.stamp != l.kept_stamp {
			d.stamp, d.disk_stamp, d.disk_changed = l.kept_stamp, l.stamp, true
		}
	}
	if l.new_file && !l.partial { say(app, tr("%s is new: saving makes it"), d.title) }
	if l.mixed { say(app, tr("%s ends its lines in two ways: saved, they all end in %s"), d.title, text.ENDING_NAMES[d.ending]) }
	if !l.partial {
		d.loaded_ms = ui.now_ms()
		delete(d.restore, runtime.heap_allocator())
		d.restore = ""
		doc_watch_follow(app)
		git_ask(app, d)
		recent_add(app, d.path)
	}
	if app.shown_first == 0 { app.shown_first = ui.now_ms() }
	host.host_settle(&app.main)
}

////////////////////////////////
// Saving

// What a save did.
Save_Result :: enum u8 {
	Written,
	Failed,      // the system refused (no room, no right, no folder): the file is as it was
	Not_Held,    // a character the encoding cannot hold: nothing written
	Changed,     // another program wrote the file since it was read: nothing written, the person chooses
}

Save :: struct {
	app:      ^App,
	id:       u32,
	path:     string,   // (heap)
	version:  ^text.Version,   // what is written (held)
	encoding: text.Encoding,
	ending:   text.Ending,
	trim:     bool,     // the lines' trailing spaces and tabs taken away
	final:    bool,     // the text ends with a line break
	expect:   i64,      // the file's time it must still have (0: none checked: a new name, or the person said write over it)
	absent:   bool,     // the document's file was not there when it was opened: another program's file is not written over
	quiet:    bool,     // an autosave: nothing said when it works
	// the answer
	written:  ^text.Version,   // the version written, after trim and final (held)
	result:   Save_Result,
	stamp:    i64,
}

// The document written to "path" by a worker. Its own file is checked first: a change another program made since it was
// read is not written over unless "over" (the person said so).
save_ask :: proc(app: ^App, d: ^Doc, path: string, quiet := false, over := false) {
	context.allocator = runtime.heap_allocator()
	s := new(Save)
	mine := !over && paths_same(path_clean(path), d.path)
	s^ = {app = app, id = d.id, path = path_clean(path, context.allocator), version = text.retain(d.version), encoding = d.encoding, ending = d.ending,
		trim = app.settings.trim_whitespace, final = app.settings.final_newline, expect = mine ? d.stamp : 0, absent = mine && d.stamp == 0, quiet = quiet}
	doc_break_group(d)
	app.saving += 1
	if !tasks.add(&app.io, save_run, s, {urgent = true}) { save_free(s) }
}

@(private = "file")
save_free :: proc(s: ^Save) {
	context.allocator = runtime.heap_allocator()
	text.release(s.version)
	text.release(s.written)
	delete(s.path)
	free(s)
}

@(private = "file")
save_run :: proc(data: rawptr) {
	s := (^Save)(data)
	context.allocator = runtime.heap_allocator()
	v := text.retain(s.version)
	if s.trim {
		edits := make([dynamic]text.Edit, context.temp_allocator)
		n := text.line_count(v)
		for i in 0 ..< n {
			l := text.line(v, i)
			end := len(l)
			for end > 0 && (l[end - 1] == ' ' || l[end - 1] == '\t') { end -= 1 }
			if end < len(l) { append(&edits, text.Edit{{i, end}, {i, len(l)}, ""}) }
		}
		if len(edits) > 0 {
			w := text.replace_many(v, edits[:])
			text.release(v)
			v = w
		}
	}
	if s.final {
		last := text.line_count(v) - 1
		if last == 0 && text.line(v, 0) == "" {
		} else if text.line(v, last) != "" {
			w, _ := text.replace(v, text.end_pos(v), text.end_pos(v), "\n")
			text.release(v)
			v = w
		}
	}
	s.written = v
	joined := text.whole_text(v, text.ending_text(s.ending), context.allocator)
	defer delete(joined)
	bytes, exact := text.encode(joined, s.encoding, context.allocator)
	defer delete(bytes)
	_, now, there := fsx.stat(s.path)
	switch {
	case !exact:                              s.result = .Not_Held
	case s.expect != 0 && there && now != s.expect: s.result = .Changed
	case s.absent && there:                   s.result = .Changed
	case write_keeping(s.path, bytes):        s.result = .Written
	case:                                     s.result = .Failed
	}
	_, s.stamp, _ = fsx.stat(s.path)
	if !ui.post(&s.app.main.state, save_done, s) { save_free(s) }
}

// The file written whole, never half: a temporary file beside it, readable by its user alone while it is written, on
// the disk (a full disk fails here, the file untouched), given the file's permissions and, where the system lets, its
// owner and group, then renamed over it. A link is written through, to the file it names at the end of its chain.
write_keeping :: proc(path: string, bytes: []u8) -> bool {
	target := path
	for _ in 0 ..< 40 {
		if fsx.path_kind(target) != .Link { break }
		resolved, err := os.read_link(target, context.temp_allocator)
		if err != nil { break }
		target = filepath.is_abs(resolved) ? resolved : path_join({filepath.dir(target), resolved}, context.temp_allocator)
	}
	fi, serr := os.stat(target, context.temp_allocator)
	had := serr == nil
	tmp := fmt.tprintf("%s.%d.%d.plume.tmp", target, os.get_pid(), os.get_current_thread_id())
	parts := [1][]u8{bytes}
	// (a new file takes the system's mode for a new file; one written over keeps its own, never wider meanwhile)
	ok := fsx.write_parts(tmp, parts[:], flush = true, private = had)
	if ok && had {
		// (a mode the system refuses leaves the file its user's alone: narrower, never the text lost)
		_ = os.chmod(tmp, fi.mode)
		keep_owner(target, tmp)
	}
	if ok { ok = fsx.replace(tmp, target, true) }
	if !ok { fsx.delete_file(tmp) }
	return ok
}

@(private = "file")
save_done :: proc(data: rawptr, _: u64) {
	s := (^Save)(data)
	defer save_free(s)
	app := s.app
	app.saving -= 1
	d := doc_by_id(app, s.id)
	if d == nil { return }
	switch s.result {
	case .Written:
	case .Failed:
		say(app, tr("%s cannot be written: the file is as it was"), filepath.base(s.path))
		app.after_save = .None
		host.host_settle(&app.main)
		return
	case .Not_Held:
		say(app, tr("%s holds characters %s cannot write: choose another encoding in the status bar"), filepath.base(s.path), text.ENCODING_NAMES[s.encoding])
		app.after_save = .None
		host.host_settle(&app.main)
		return
	case .Changed:
		// (the person chooses: the bar over the text, and with Ctrl+S the question)
		d.disk_changed, d.disk_stamp = true, s.stamp
		if !s.quiet { save_doc(app, d, false) }
		app.after_save = .None
		host.host_settle(&app.main)
		return
	}
	first_name := !paths_same(d.path, s.path)
	if first_name {
		delete(d.path, runtime.heap_allocator())
		d.path = strings.clone(s.path, runtime.heap_allocator())
		doc_titles(app)
		if lang, ok := syntax.language_of_file(filepath.base(d.path)); ok { d.language, d.has_language = lang, true }
		recent_add(app, d.path)
	}
	// the version written is what the file holds; the document goes on from it when nothing was typed since
	if s.written != s.version && d.version == s.version {
		text.release(d.version)
		d.version = text.retain(s.written)
		d.revision += 1
		for &x in d.sels { x.anchor = text.clamp_pos(d.version, x.anchor); x.head = text.clamp_pos(d.version, x.head) }
	}
	text.release(d.saved)
	d.saved = text.retain(s.written)
	d.stamp = s.stamp
	d.read_only = false
	d.disk_changed = false
	d.format_changed = false
	doc_watch_follow(app)
	git_ask(app, d, base = true)
	session_dirty(app)
	if !s.quiet { say(app, tr("Saved %s"), filepath.base(s.path)) }
	if app.after_save != .None { after_save_continue(app) }
	host.host_settle(&app.main)
}

////////////////////////////////
// Colours

Highlight :: struct {
	app:      ^App,
	id:       u32,
	version:  ^text.Version,   // (held: its blocks live while they are read)
	first, last: int,          // the blocks
	language: syntax.Language,
	spans:    [dynamic][][]syntax.Span,   // per block, per line (heap)
}

// The blocks of lines [first, last] that have no colours yet, coloured by a worker. Held back in a test that checks
// the text shows without them (App.hold_optional).
highlight_ask :: proc(app: ^App, d: ^Doc, first, last: int) {
	if !d.has_language || !d.language.highlight || app.hold_optional || d.version == nil { return }
	v := &d.view
	ver := d.version
	bf, _ := text.block_of(ver, first)
	bl, _ := text.block_of(ver, last)
	lo, hi := -1, -1
	for b in bf ..= bl {
		info := info_of(v, ver.blocks[b])
		if info.spans != nil || info.asked { continue }
		info.asked = true
		if lo < 0 { lo = b }
		hi = b
	}
	if lo < 0 { return }
	context.allocator = runtime.heap_allocator()
	h := new(Highlight)
	h^ = {app = app, id = d.id, version = text.retain(ver), first = lo, last = hi, language = d.language}
	if !tasks.add(&app.bg, highlight_run, h, {urgent = true}) { highlight_free(h) }
}

@(private = "file")
highlight_free :: proc(h: ^Highlight) {
	context.allocator = runtime.heap_allocator()
	for s in h.spans { spans_free(s) }
	delete(h.spans)
	text.release(h.version)
	free(h)
}

@(private = "file")
highlight_run :: proc(data: rawptr) {
	h := (^Highlight)(data)
	context.allocator = runtime.heap_allocator()
	out := make([dynamic]syntax.Span, context.temp_allocator)
	for b in h.first ..= h.last {
		blk := h.version.blocks[b]
		lines := make([][]syntax.Span, len(blk.starts))
		for k in 0 ..< len(blk.starts) {
			clear(&out)
			syntax.spans(text.block_line(blk, k), h.language, &out)
			lines[k] = make([]syntax.Span, len(out))
			copy(lines[k], out[:])
		}
		append(&h.spans, lines)
		free_all(context.temp_allocator)
		out = make([dynamic]syntax.Span, context.temp_allocator)
	}
	if !ui.post(&h.app.main.state, highlight_done, h) { highlight_free(h) }
}

@(private = "file")
highlight_done :: proc(data: rawptr, _: u64) {
	h := (^Highlight)(data)
	defer highlight_free(h)
	d := doc_by_id(h.app, h.id)
	if d == nil { return }
	label := d.has_language ? d.language.label : ""
	if label != h.language.label { return }
	for b in h.first ..= h.last {
		blk := h.version.blocks[b]
		info, ok := d.view.cache[blk]
		if !ok || info.serial != blk.serial { continue }
		spans_free(info.spans)
		info.spans = h.spans[b - h.first]
		h.spans[b - h.first] = nil
		info.asked = false
	}
	d.view.colours += 1
	host.host_settle(&h.app.main)
}
