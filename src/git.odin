package plume

// The lines changed since the last commit, in the margin (src/md/features/git-gutter.md). A worker finds the file's
// repository (a ".git" in its folder or above), reads the file as the last commit has it (git show HEAD:path), and
// compares its lines with the document's (core:diff). The text of the commit is read once per open and after each save;
// the comparison runs again a moment after the edits rest. A press on a mark shows the lines that were there, and puts
// them back on request.

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:os"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import cdiff "core:diff"
import "gt:draw"
import host "gt:host"
import lucide "gt:lucide"
import process "gt:process"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

Mark_Kind :: enum u8 { None, Added, Changed, Removed }

// A run of lines of the document: added, changed, or (Removed, count 0) lines taken away just above "line". The lines
// of the commit it stands for are [old_lo, old_hi).
Mark_Run :: struct {
	line, count:    int,
	kind:           Mark_Kind,
	old_lo, old_hi: int,
}

Git_Marks :: struct {
	runs:     [dynamic]Mark_Run,
	base:     string,      // the file as the last commit has it (heap)
	has_base: bool,        // it is known: in a repository, and the commit has the file (else every line is new)
	tracked:  bool,        // the file is in a repository
	made_for: u64,         // the revision the runs are of
	dirty:    bool,        // an edit since: the runs are made again at due_ms
	due_ms:   f64,
	busy:     bool,        // a worker compares
	line:     int,         // (unused)
}

// The time the edits rest before the comparison runs again.
GIT_REST_MS :: 250
// Files past this many lines are not compared: the margin shows nothing rather than a slow worker.
GIT_MAX_LINES :: 400_000

git_marks_clear :: proc(m: ^Git_Marks) {
	delete(m.runs)
	delete(m.base, runtime.heap_allocator())
	m^ = {}
}

Git_Job :: struct {
	app:       ^App,
	id:        u32,
	path:      string,          // (heap)
	version:   ^text.Version,   // (held)
	revision:  u64,
	read_base: bool,
	base:      string,          // the commit's text: given, or read (heap)
	has_base:  bool,
	tracked:   bool,
	runs:      [dynamic]Mark_Run,
}

// The commit's text read again and the lines compared (a file opened or saved).
git_ask :: proc(app: ^App, d: ^Doc, base := false) {
	if !app.settings.editor.git_gutter || d.path == "" || d.version == nil { return }
	if !base && d.marks.has_base { git_diff_ask(app, d); return }
	git_job(app, d, true)
}

// The lines compared again once the edits rest.
git_diff_ask :: proc(app: ^App, d: ^Doc) {
	if !app.settings.editor.git_gutter || !d.marks.tracked { return }
	d.marks.dirty = true
	d.marks.due_ms = ui.now_ms() + GIT_REST_MS
	ui.wake_within(&app.main.state, GIT_REST_MS + 1)
}

// At each build: the comparisons that are due.
git_follow :: proc(app: ^App) {
	now := ui.now_ms()
	for d in app.docs {
		m := &d.marks
		if !m.dirty || m.busy { continue }
		if now < m.due_ms { ui.wake_within(&app.main.state, int(m.due_ms - now + 1)); continue }
		git_job(app, d, false)
	}
}

@(private = "file")
git_job :: proc(app: ^App, d: ^Doc, read_base: bool) {
	if app.hold_optional || text.line_count(d.version) > GIT_MAX_LINES { return }
	context.allocator = runtime.heap_allocator()
	j := new(Git_Job)
	j^ = {app = app, id = d.id, path = strings.clone(d.path), version = text.retain(d.version), revision = d.revision, read_base = read_base}
	if !read_base { j.base, j.has_base, j.tracked = strings.clone(d.marks.base), d.marks.has_base, d.marks.tracked }
	d.marks.dirty, d.marks.busy = false, true
	if !tasks.add(&app.bg, git_run, j) { git_job_free(j); d.marks.busy = false }
}

@(private = "file")
git_job_free :: proc(j: ^Git_Job) {
	context.allocator = runtime.heap_allocator()
	text.release(j.version)
	delete(j.path)
	delete(j.base)
	delete(j.runs)
	free(j)
}

@(private = "file")
git_run :: proc(data: rawptr) {
	j := (^Git_Job)(data)
	context.allocator = runtime.heap_allocator()
	if j.read_base { git_read_base(j) }
	if j.tracked { git_compare(j) }
	if !ui.post(&j.app.main.state, git_done, j) { git_job_free(j) }
}

// Given to every git plume runs: a repository's own settings can name a program git starts to watch the files (an
// fsmonitor); a file opened from a repository someone else made must not start it.
GIT_SAFE :: [2]string{"-c", "core.fsmonitor=false"}

// Runs git in `dir` with `GIT_SAFE` through gt:process (PATH-only resolution, isolated handles, and CREATE_NO_WINDOW
// on Windows so no console window flashes). Never call on the interface thread.
git_run_cmd :: proc(dir: string, args: ..string, allocator := context.temp_allocator) -> (stdout: string, ok: bool) {
	cmd := make([dynamic]string, 0, 3 + len(args), context.temp_allocator)
	append(&cmd, "git", GIT_SAFE[0], GIT_SAFE[1])
	append(&cmd, ..args)
	ran := process.run(cmd[:], {dir = dir}, allocator)
	return ran.stdout, ran.ok
}

// The repository's root (a folder that holds ".git", from the file's up) and the file's path in it.
repo_of :: proc(path: string, allocator := context.temp_allocator) -> (root, rel: string, ok: bool) {
	dir := filepath.dir(path)
	for i := 0; i < 64; i += 1 {
		if os.exists(path_join({dir, ".git"}, context.temp_allocator)) {
			r, _ := filepath.rel(dir, path, context.temp_allocator)
			r, _ = strings.replace_all(r, "\\", "/", context.temp_allocator)
			return strings.clone(dir, allocator), strings.clone(r, allocator), true
		}
		up := filepath.dir(dir)
		if up == dir { break }
		dir = up
	}
	return "", "", false
}

@(private = "file")
git_read_base :: proc(j: ^Git_Job) {
	root, rel, ok := repo_of(j.path)
	if !ok { return }
	j.tracked = true
	out, git_ok := git_run_cmd(root, "show", fmt.tprintf("HEAD:%s", rel))
	if !git_ok { return }
	decoded, _, _, derr := text.decode(transmute([]u8)out, runtime.heap_allocator())
	if derr != .None { delete(decoded, runtime.heap_allocator()); return }
	j.base, j.has_base = decoded, true
}

@(private = "file")
git_compare :: proc(j: ^Git_Job) {
	n := text.line_count(j.version)
	b := make([]string, n, context.temp_allocator)
	for i in 0 ..< n { b[i] = text.line(j.version, i) }
	a: []string
	if j.has_base {
		base := j.base
		if strings.has_suffix(base, "\n") && n > 0 && b[n - 1] != "" { base = base[:len(base) - 1] }
		a = strings.split(base, "\n", context.temp_allocator)
	}
	c, err := cdiff.diff(a, b, context.temp_allocator, context.temp_allocator)
	if err != nil { return }
	it := cdiff.edit_iterator_make(c)
	for {
		e, ok := cdiff.edit_iterate(&it)
		if !ok { break }
		switch e.op {
		case .Equal:
		case .Delete:
			// (a deletion right before an insertion is a change: the insertion's run takes it)
			append(&j.runs, Mark_Run{line = e.b_lo, count = 0, kind = .Removed, old_lo = e.a_lo, old_hi = e.a_hi})
		case .Insert:
			if k := len(j.runs) - 1; k >= 0 && j.runs[k].kind == .Removed && j.runs[k].line == e.b_lo {
				j.runs[k] = {line = e.b_lo, count = e.b_hi - e.b_lo, kind = .Changed, old_lo = j.runs[k].old_lo, old_hi = j.runs[k].old_hi}
			} else {
				append(&j.runs, Mark_Run{line = e.b_lo, count = e.b_hi - e.b_lo, kind = .Added, old_lo = e.a_lo, old_hi = e.a_lo})
			}
		}
	}
}

@(private = "file")
git_done :: proc(data: rawptr, _: u64) {
	j := (^Git_Job)(data)
	defer git_job_free(j)
	app := j.app
	d := doc_by_id(app, j.id)
	if d == nil { return }
	m := &d.marks
	m.busy = false
	if j.read_base {
		delete(m.base, runtime.heap_allocator())
		m.base, j.base = j.base, ""
		m.has_base, m.tracked = j.has_base, j.tracked
	}
	clear(&m.runs)
	append(&m.runs, ..j.runs[:])
	m.made_for = j.revision
	if j.revision != d.revision { m.dirty = true }   // (edited meanwhile: once more)
	host.host_settle(&app.main)
}

// The mark of a line (Removed: lines were taken away just above it).
git_mark_at :: proc(d: ^Doc, line: int) -> Mark_Kind {
	if r, ok := run_at(d, line); ok { return r.kind }
	return .None
}

@(private = "file")
run_at :: proc(d: ^Doc, line: int) -> (Mark_Run, bool) {
	runs := d.marks.runs[:]
	i, _ := slice.binary_search_by(runs, line, proc(r: Mark_Run, line: int) -> slice.Ordering {
		if r.kind == .Removed { return r.line < line ? .Less : (r.line > line ? .Greater : .Equal) }
		if r.line + r.count <= line { return .Less }
		if r.line > line { return .Greater }
		return .Equal
	})
	if i < len(runs) {
		r := runs[i]
		if (r.kind == .Removed && r.line == line) || (r.kind != .Removed && line >= r.line && line < r.line + r.count) { return r, true }
	}
	return {}, false
}

// The mark of a line in the margin's own column (between the numbers and the chevrons, clear of the text): a thin bar
// for added and changed lines, a small wedge pointing at the gap where lines were removed.
git_mark_draw :: proc(dc: ^draw.Context, e: ^Editor_Draw, d: ^Doc, line, sub: int, at: [2]f32) {
	r, ok := run_at(d, line)
	if !ok { return }
	w := e.g.mark_w
	switch r.kind {
	case .None:
	case .Added:   draw.rect(dc, {{at.x, at.y}, {at.x + w, at.y + e.lh}}, e.pal.added)
	case .Changed: draw.rect(dc, {{at.x, at.y}, {at.x + w, at.y + e.lh}}, e.pal.changed)
	case .Removed:
		if sub == 0 {
			s := math.round(e.size * 0.3)
			draw.rect(dc, {{at.x - 1, at.y - s * 0.5}, {at.x + w + s * 0.6, at.y + s * 0.5}}, e.pal.removed, radius = s * 0.25)
		}
	}
}

// The next change after the caret (dir 1) or before it (-1), around the ends.
change_step :: proc(app: ^App, d: ^Doc, dir: int) {
	runs := d.marks.runs[:]
	if len(runs) == 0 { return }
	line := doc_primary(d).head.line
	target := -1
	if dir > 0 {
		for r in runs { if r.line > line { target = r.line; break } }
		if target < 0 { target = runs[0].line }
	} else {
		#reverse for r in runs { if r.line + max(r.count, 1) <= line { target = r.line; break } }
		if target < 0 { target = runs[len(runs) - 1].line }
	}
	doc_caret(d, {min(target, text.line_count(d.version) - 1), 0})
	d.go_to = doc_primary(d).head
	d.center = true
}

////////////////////////////////
// The preview of a change

Git_Preview :: struct {
	open: bool,
	doc:  u32,
	run:  Mark_Run,
	old:  string,   // the lines that were there (heap)
}

// The change at a line shown in a peek between the lines, under it (its rows pushed down: nothing of the text is
// covered), the view brought to it.
git_preview_open :: proc(app: ^App, d: ^Doc, line: int) {
	r, ok := run_at(d, line)
	if !ok { return }
	git_preview_close(app)
	lines := strings.split(d.marks.base, "\n", context.temp_allocator)
	old := strings.join(lines[min(r.old_lo, len(lines)):min(r.old_hi, len(lines))], "\n", runtime.heap_allocator())
	app.git_preview = {open = true, doc = d.id, run = r, old = old}
	v := &d.view
	v.peek_at = r.kind == .Removed ? r.line : r.line + r.count
	shown := len(peek_lines(old))
	v.peek_rows = 1 + shown + (len(lines[min(r.old_lo, len(lines)):min(r.old_hi, len(lines))]) > shown ? 1 : 0)
	v.dirty = true
	d.revision += 1
	d.go_to = text.Pos{min(v.peek_at, text.line_count(d.version) - 1), 0}
	host.host_settle(&app.main)
}

git_preview_close :: proc(app: ^App) {
	if d := doc_by_id(app, app.git_preview.doc); d != nil && d.view.peek_rows > 0 {
		d.view.peek_rows, d.view.peek_at = 0, -1
		d.view.dirty = true
		d.revision += 1
	}
	delete(app.git_preview.old, runtime.heap_allocator())
	app.git_preview = {}
}

// The peek's first row, over its band (editor_view.odin draws the rest): what the change is, then its acts, each with
// its words or its tooltip. Kept in the view's width whatever the horizontal scroll.
peek_header :: proc(app: ^App, d: ^Doc, sb: ^ui.Box, view: [2]f32, e: ^Editor_Draw) {
	p := &app.git_preview
	v := &d.view
	em := ui.font_size()
	ui.next({fixed_x = sb.view_off.x + e.pad, fixed_y = e.pad + f32(v.peek_v) * e.lh, width = ui.px(max(view.x - 2 * e.pad - ui.scrollbar_room(sb, .Y), em * 10)), height = ui.px(e.lh)})
	if ui.row(.Center, id = "###peek") {
		title: string
		switch p.run.kind {
		case .Added:   title = tr("Added since the last commit")
		case .Changed: title = tr("Before the change")
		case .Removed: title = tr("Removed since the last commit")
		case .None:
		}
		ui.next({width = ui.fill(), font_size = em * 0.9})
		if ui.tags("weak") { ui.label(fmt.tprintf("%s###peek_title", title)) }
		bh := ui.px(max(e.lh - 2, em * 1.4))
		ui.next({height = bh, radius = em * 0.3, font_size = em * 0.9})
		if ui.button("peek_revert", tr("Put it back"), icon = lucide.UNDO_2, o = {face = .Ghost, icon_font = ui.lucide_icons(), tip = tr("The lines of the last commit in place of these")}).clicked { git_revert(app, d); return }
		ui.next({width = bh, height = bh, radius = em * 0.3})
		if ui.button("peek_prev", icon = lucide.ARROW_UP, o = {face = .Ghost, icon_font = ui.lucide_icons(), tip = ui.command_tip(ACTIONS[.Previous_Change])}).clicked { peek_step(app, d, -1); return }
		ui.next({width = bh, height = bh, radius = em * 0.3})
		if ui.button("peek_next", icon = lucide.ARROW_DOWN, o = {face = .Ghost, icon_font = ui.lucide_icons(), tip = ui.command_tip(ACTIONS[.Next_Change])}).clicked { peek_step(app, d, 1); return }
		ui.next({width = bh, height = bh, radius = em * 0.3})
		if ui.button("peek_close", icon = lucide.X, o = {face = .Ghost, icon_font = ui.lucide_icons(), tip = ui.key_tip(tr("Close"), {.Escape, {}})}).clicked { git_preview_close(app); return }
	}
	if ui.key_press(.Escape) { git_preview_close(app) }
}

// The next or the previous change, in the peek.
@(private = "file")
peek_step :: proc(app: ^App, d: ^Doc, dir: int) {
	line := app.git_preview.run.line
	git_preview_close(app)
	doc_caret(d, {line, 0})
	change_step(app, d, dir)
	git_preview_open(app, d, doc_primary(d).head.line)
}

// The change undone: the commit's lines in place of the run's (one undo step).
@(private = "file")
git_revert :: proc(app: ^App, d: ^Doc) {
	p := app.git_preview
	r := p.run
	n := text.line_count(d.version)
	edit: text.Edit
	switch r.kind {
	case .None:
	case .Added:
		from := text.Pos{r.line, 0}
		to := r.line + r.count < n ? text.Pos{r.line + r.count, 0} : text.end_pos(d.version)
		if r.line + r.count >= n && r.line > 0 { from = {r.line - 1, len(text.line(d.version, r.line - 1))} }
		edit = {from, to, ""}
	case .Changed:
		last := r.line + r.count - 1
		edit = {{r.line, 0}, {last, len(text.line(d.version, last))}, p.old}
	case .Removed:
		if r.line < n { edit = {{r.line, 0}, {r.line, 0}, strings.concatenate({p.old, "\n"}, context.temp_allocator)} } else {
			edit = {text.end_pos(d.version), text.end_pos(d.version), strings.concatenate({"\n", p.old}, context.temp_allocator)}
		}
	}
	// (apply before closing the preview: git_preview_close frees p.old, which edit.text aliases for .Changed)
	applied := doc_apply(d, {edit}, .Other)
	git_preview_close(app)
	if applied { after_command(app, d) }
}
