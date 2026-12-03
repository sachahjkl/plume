package plume

// A document: a file's text as plume edits it (src/md/data/document.md). Its text is a version of the text model
// (src/text); an edit replaces the version, the one before goes on the undo stack whole (the blocks it shares cost
// nothing). Its selections are places of the version shown. Everything here is the interface's thread's; a worker gets a
// version it holds (text.retain) and never this struct.

import "base:runtime"
import "core:slice"
import syntax "gt:syntax"
import "gt:ui"
import text "text"

// Where a document stands (src/md/README.md, "State machines").
Doc_State :: enum u8 {
	Lazy,      // a tab of the session, not read yet: it is read when it is shown, or after the first frame
	Loading,   // a worker reads the file
	Partial,   // the file's start is shown, the rest is still read: no edit until it is whole
	Ready,
	Failed,    // the file cannot be read (Doc.failure says why)
}

Failure :: enum u8 {
	None,
	Unreadable,
	Binary,      // a NUL byte: not a text
	Not_Exact,   // UTF-16 that does not decode: written back, its bytes would change
	Not_File,    // a pipe, a device, a folder: never read, never written over
}

// A selection: from its anchor to its head (the caret). Empty when they are the same place.
Sel :: struct {
	anchor, head: text.Pos,
	cells:        int,   // the column, in cells, that Up and Down keep (-1: the head's own)
}

sel_lo :: proc(s: Sel) -> text.Pos { return text.pos_min(s.anchor, s.head) }
sel_hi :: proc(s: Sel) -> text.Pos { return text.pos_max(s.anchor, s.head) }
sel_empty :: proc(s: Sel) -> bool { return s.anchor == s.head }

// What an undo step brings back: a version and its selections.
Step :: struct {
	version: ^text.Version,
	sels:    []Sel,   // (heap)
}

// Consecutive edits of one kind within EDIT_GROUP_MS form one undo step.
Edit_Kind :: enum u8 { Other, Insert, Delete }
EDIT_GROUP_MS :: 1000
// Undo steps kept per document: the oldest go past it.
UNDO_KEPT :: 2000

Doc :: struct {
	id:            u32,          // its panel in the dock, and its name in the session
	path:          string,       // "": a new text with no file yet (owned)
	title:         string,       // its tab's name (owned)
	state:         Doc_State,
	failure:       Failure,
	version:       ^text.Version,   // what is shown and edited (held)
	saved:         ^text.Version,   // the version the file holds, as read or last written (held): equal, it is not edited
	encoding:      text.Encoding,
	ending:        text.Ending,
	read_only:     bool,         // the file cannot be written: no edit
	hints:         [dynamic]Hint,   // the last recipe's run's places in this file, by line (hints.odin)
	results:       bool,         // the find's results (search_panel.odin): read only, no session, Enter opens a line's place
	stamp:         i64,          // the file's time as last read or written (0: none)
	size:          i64,          // its bytes as read
	disk_changed:  bool,         // the file changed on the disk while the document holds edits: the person chooses
	disk_stamp:    i64,          // the file's time the change found (kept as the document's when the edits are kept)
	language:      syntax.Language,
	has_language:  bool,
	tab_width:     int,          // 0: use app.settings.editor.tab_width
	indent_spaces: Maybe(bool),  // nil: detect or use app.settings.editor.insert_spaces
	revision:      u64,          // moves with each new version (the jobs and the caches key on it)
	sels:          [dynamic]Sel,
	primary:       int,          // the selection the view follows
	undo, redo:    [dynamic]Step,
	group:         Edit_Kind,
	group_ms:      f64,
	scroll:        [2]f32,       // the view's offset as last built, kept in the session
	go_to:         Maybe(text.Pos),   // a place to bring into view at the next build (an open at line:col, a find)
	center:        bool,         // go_to comes to the view's middle
	folds:         [dynamic]Fold,
	marks:         Git_Marks,    // the lines changed since the last commit (git.odin)
	find:          Find_Result,  // the matches of the find bar (find.odin)
	restore:       string,       // the session's copy of unsaved text, read instead of the file (owned; "": none)
	opened_ms:     f64,          // when the open was asked, and when its text came: the debug panel's opening time
	loaded_ms:     f64,
	format_changed: bool,        // its encoding or its line ending was changed since the last save
	view:          Doc_View,     // where its lines stand in its editor (editor_layout.odin)
	preview:       Markdown_Preview, // Markdown rendered preview and side-by-side live preview (markdown_preview.odin)
}

doc_edited :: proc(d: ^Doc) -> bool { return d.version != nil && (d.version != d.saved || d.format_changed) }

doc_destroy :: proc(d: ^Doc) {
	context.allocator = runtime.heap_allocator()
	text.release(d.version)
	text.release(d.saved)
	for s in d.undo { step_free(s) }
	for s in d.redo { step_free(s) }
	delete(d.undo)
	delete(d.redo)
	delete(d.sels)
	delete(d.folds)
	hints_clear(d)
	delete(d.hints)
	delete(d.path)
	delete(d.title)
	delete(d.restore)
	git_marks_clear(&d.marks)
	find_result_clear(&d.find)
	markdown_preview_destroy(&d.preview)
	// (in the tests, a read after the free crashes at once instead of reading what the allocator left there)
	when ODIN_TEST { runtime.memset(d, 0xa5, size_of(Doc)) }
	free(d)
}

@(private = "file")
step_free :: proc(s: Step) {
	text.release(s.version)
	delete(s.sels, runtime.heap_allocator())
}

// The text given to the document: a new version, the selections kept where they fit. "saved": it is what the file holds.
doc_set_version :: proc(d: ^Doc, v: ^text.Version, saved: bool) {
	context.allocator = runtime.heap_allocator()
	old := d.version
	d.version = text.retain(v)
	text.release(old)
	if saved {
		text.release(d.saved)
		d.saved = text.retain(v)
	}
	if len(d.sels) == 0 { append(&d.sels, Sel{cells = -1}) }
	for &s in d.sels {
		s.anchor = text.clamp_pos(v, s.anchor)
		s.head = text.clamp_pos(v, s.head)
	}
	d.revision += 1
}

doc_clear_history :: proc(d: ^Doc) {
	for s in d.undo { step_free(s) }
	for s in d.redo { step_free(s) }
	clear(&d.undo)
	clear(&d.redo)
	d.group = .Other
}

// The step before an edit goes on the undo stack: a new one, unless the edit goes on with the group under way.
@(private = "file")
history_push :: proc(d: ^Doc, kind: Edit_Kind, now: f64) {
	context.allocator = runtime.heap_allocator()
	for s in d.redo { step_free(s) }
	clear(&d.redo)
	if kind != .Other && kind == d.group && now - d.group_ms < EDIT_GROUP_MS && len(d.undo) > 0 {
		d.group_ms = now
		return
	}
	append(&d.undo, Step{text.retain(d.version), slice.clone(d.sels[:])})
	if len(d.undo) > UNDO_KEPT {
		step_free(d.undo[0])
		ordered_remove(&d.undo, 0)
	}
	d.group, d.group_ms = kind, now
}

// Ends the group under way: the next edit is a step of its own (a move of the caret, a save).
doc_break_group :: proc(d: ^Doc) { d.group = .Other }

// Edits made on the document at once (one per selection, every match of a find): the new version, a caret after each
// text put in, one undo step. False when the document takes no edit (read-only, not whole).
doc_apply :: proc(d: ^Doc, edits: []text.Edit, kind: Edit_Kind) -> bool {
	if !doc_writable(d) || len(edits) == 0 { return false }
	context.allocator = runtime.heap_allocator()
	history_push(d, kind, ui.now_ms())
	afters := make([]text.Pos, len(edits), context.temp_allocator)
	v := text.replace_many(d.version, edits, afters)
	view_carry_spans(d, d.version, v, edits)
	folds_follow(d, edits)
	hints_follow(d, edits)
	text.release(d.version)
	d.version = v
	d.revision += 1
	clear(&d.sels)
	for p in afters { append(&d.sels, Sel{anchor = p, head = p, cells = -1}) }
	d.primary = len(d.sels) - 1
	sels_normalize(d)
	return true
}

doc_writable :: proc(d: ^Doc) -> bool { return d.state == .Ready && !d.read_only && d.version != nil }

doc_undo :: proc(d: ^Doc) -> bool { return history_move(d, &d.undo, &d.redo) }
doc_redo :: proc(d: ^Doc) -> bool { return history_move(d, &d.redo, &d.undo) }

@(private = "file")
history_move :: proc(d: ^Doc, from, to: ^[dynamic]Step) -> bool {
	if len(from) == 0 || !doc_writable(d) { return false }
	context.allocator = runtime.heap_allocator()
	s := pop(from)
	append(to, Step{d.version, slice.clone(d.sels[:])})
	d.version = s.version   // (its hold moves from the step to the document)
	clear(&d.sels)
	append(&d.sels, ..s.sels)
	delete(s.sels)
	d.primary = len(d.sels) - 1
	d.revision += 1
	d.group = .Other
	for &x in d.sels {
		x.anchor = text.clamp_pos(d.version, x.anchor)
		x.head = text.clamp_pos(d.version, x.head)
	}
	return true
}

// The selections in the text's order, those that meet made one. The primary stays the one it was (or the one it joined).
sels_normalize :: proc(d: ^Doc) {
	if len(d.sels) <= 1 { d.primary = 0; return }
	p := d.sels[clamp(d.primary, 0, len(d.sels) - 1)]
	slice.sort_by(d.sels[:], proc(a, b: Sel) -> bool { return text.pos_less(sel_lo(a), sel_lo(b)) })
	out := 0
	for i in 1 ..< len(d.sels) {
		a := &d.sels[out]
		b := d.sels[i]
		if text.pos_less(sel_lo(b), sel_hi(a^)) || sel_lo(b) == sel_hi(a^) && (sel_empty(b) || sel_empty(a^)) {
			lo, hi := text.pos_min(sel_lo(a^), sel_lo(b)), text.pos_max(sel_hi(a^), sel_hi(b))
			forward := !text.pos_less(a.head, a.anchor)
			a.anchor, a.head = forward ? lo : hi, forward ? hi : lo
			continue
		}
		out += 1
		d.sels[out] = b
	}
	resize(&d.sels, out + 1)
	d.primary = len(d.sels) - 1
	for s, i in d.sels {
		if !text.pos_less(sel_lo(p), sel_lo(s)) && !text.pos_less(sel_hi(s), sel_hi(p)) { d.primary = i }
	}
}

// One selection: the caret alone at a place.
doc_caret :: proc(d: ^Doc, p: text.Pos) {
	clear(&d.sels)
	q := text.clamp_pos(d.version, p)
	append(&d.sels, Sel{anchor = q, head = q, cells = -1})
	d.primary = 0
}

doc_primary :: proc(d: ^Doc) -> Sel {
	if len(d.sels) == 0 { return {cells = -1} }
	return d.sels[clamp(d.primary, 0, len(d.sels) - 1)]
}

// A version made elsewhere (a replace of every match) taken as one edit: one undo step, the selections kept where they
// fit.
doc_take_version :: proc(d: ^Doc, v: ^text.Version) {
	context.allocator = runtime.heap_allocator()
	for s in d.redo { step_free(s) }
	clear(&d.redo)
	append(&d.undo, Step{d.version, slice.clone(d.sels[:])})
	d.version = text.retain(v)
	d.revision += 1
	d.group = .Other
	for &x in d.sels {
		x.anchor = text.clamp_pos(v, x.anchor)
		x.head = text.clamp_pos(v, x.head)
	}
}

// The encoding the file is written in from now on (the text stays the same).
doc_set_encoding :: proc(app: ^App, d: ^Doc, e: text.Encoding) {
	if d.encoding == e { return }
	d.encoding = e
	d.format_changed = true
	session_dirty(app)
}

doc_set_ending :: proc(app: ^App, d: ^Doc, e: text.Ending) {
	if d.ending == e { return }
	d.ending = e
	d.format_changed = true
	session_dirty(app)
}

// The indentation of every line made spaces (or tabs), at the tab's width, by a worker (transform.odin).
convert_indentation :: proc(app: ^App, d: ^Doc, to_spaces: bool) {
	if !doc_writable(d) { return }
	d.indent_spaces = to_spaces
	transform_ask(app, d, to_spaces ? .Indent_Spaces : .Indent_Tabs)
}
