package plume

// Markdown preview for .md / .markdown files (src/md/features/markdown-preview.md): rendered preview mode
// (Ctrl+Shift+V) and live side-by-side split preview (Ctrl+Alt+V) using gt:markdown. Parsing and flattening
// the document's text run on app.bg workers, never on the interface thread.

import "base:runtime"
import "core:fmt"
import "core:math"
import "core:path/filepath"
import "core:strings"
import ascii "gt:ascii"
import host "gt:host"
import markdown "gt:markdown"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

Preview_Mode :: enum u8 {
	Off,
	Preview,
	Side_By_Side,
}

// Delay after an edit before reparsing Markdown in the background (0 when first opening preview).
PREVIEW_DEBOUNCE_MS :: 60
PREVIEW_MAX_BYTES   :: 8 * 1024 * 1024

Markdown_Preview :: struct {
	mode:         Preview_Mode,
	split:        f32,            // editor width share in Side_By_Side (default 0.5)
	doc:          ^markdown.Doc,  // heap-allocated so it never moves while shown
	src:          string,         // heap-allocated text referenced by doc's slices
	parsed_rev:   u64,
	asked_rev:    u64,
	busy:         bool,
	dirty:        bool,
	due_ms:       f64,
	scroll_key:   u64,            // preview scroll box key for proportional scroll sync
	last_ed_frac: f32,
	last_pv_frac: f32,
	synced:       bool,
}

is_markdown_path :: proc(path: string) -> bool {
	if path == "" { return false }
	ext := ascii.lower(filepath.ext(path), context.temp_allocator)
	return ext == ".md" || ext == ".markdown" || ext == ".mdown" || ext == ".mkd"
}

doc_is_markdown :: proc(d: ^Doc) -> bool {
	if d == nil { return false }
	if d.has_language && d.language.label == "Markdown" { return true }
	return is_markdown_path(d.path)
}

markdown_preview_destroy :: proc(p: ^Markdown_Preview) {
	context.allocator = runtime.heap_allocator()
	if p.doc != nil {
		markdown.doc_destroy(p.doc)
		free(p.doc)
	}
	delete(p.src)
	p^ = {}
}

markdown_preview_set_mode :: proc(app: ^App, d: ^Doc, mode: Preview_Mode) {
	if d == nil { return }
	d.preview.mode = mode
	if mode != .Off {
		if d.preview.split <= 0 { d.preview.split = 0.5 }
		d.preview.synced = false
		if d.version != nil && (d.preview.doc == nil || d.preview.parsed_rev != d.revision) {
			d.preview.dirty = true
			d.preview.due_ms = 0
			markdown_preview_dispatch(app, d)
		}
	}
	if mode == .Off || mode == .Side_By_Side { focus_editor(app) }
	host.host_settle(&app.main)
}

markdown_preview_toggle :: proc(app: ^App, d: ^Doc) {
	if d == nil { return }
	markdown_preview_set_mode(app, d, d.preview.mode == .Preview ? .Off : .Preview)
}

markdown_preview_toggle_split :: proc(app: ^App, d: ^Doc) {
	if d == nil { return }
	markdown_preview_set_mode(app, d, d.preview.mode == .Side_By_Side ? .Off : .Side_By_Side)
}

// Marks the preview dirty after an edit or reload; reparsed on a worker after PREVIEW_DEBOUNCE_MS.
markdown_preview_dirty :: proc(app: ^App, d: ^Doc) {
	if d == nil || d.preview.mode == .Off || d.version == nil { return }
	d.preview.dirty = true
	d.preview.due_ms = ui.now_ms() + PREVIEW_DEBOUNCE_MS
	ui.wake_within(&app.main.state, PREVIEW_DEBOUNCE_MS + 1)
}

// Called each frame from view_build: dispatches due background Markdown parses.
markdown_preview_follow :: proc(app: ^App) {
	now := ui.now_ms()
	for d in app.docs {
		p := &d.preview
		if p.mode == .Off || !p.dirty || p.busy || d.version == nil { continue }
		if now < p.due_ms {
			ui.wake_within(&app.main.state, int(p.due_ms - now + 1))
			continue
		}
		markdown_preview_dispatch(app, d)
	}
}

@(private = "file")
Markdown_Job :: struct {
	app:     ^App,
	id:      u32,
	rev:     u64,
	version: ^text.Version,  // held until worker finishes
	src:     string,         // heap-allocated result text
	md_doc:  ^markdown.Doc,  // heap-allocated parsed Markdown doc
}

@(private = "file")
markdown_job_free :: proc(j: ^Markdown_Job) {
	context.allocator = runtime.heap_allocator()
	text.release(j.version)
	if j.md_doc != nil {
		markdown.doc_destroy(j.md_doc)
		free(j.md_doc)
	}
	delete(j.src)
	free(j)
}

@(private = "file")
markdown_preview_dispatch :: proc(app: ^App, d: ^Doc) {
	if d.version == nil || d.preview.busy { return }
	context.allocator = runtime.heap_allocator()
	j := new(Markdown_Job)
	j^ = {app = app, id = d.id, rev = d.revision, version = text.retain(d.version)}
	d.preview.dirty = false
	d.preview.busy = true
	d.preview.asked_rev = d.revision
	if !tasks.add(&app.bg, markdown_preview_run, j, {urgent = true}) {
		d.preview.busy = false
		markdown_job_free(j)
	}
}

@(private = "file")
markdown_preview_run :: proc(data: rawptr) {
	j := (^Markdown_Job)(data)
	context.allocator = runtime.heap_allocator()
	if j.version.bytes <= PREVIEW_MAX_BYTES {
		bytes := text.whole_text(j.version, "\n", context.allocator)
		j.src = string(bytes)
	}
	j.md_doc = new(markdown.Doc, context.allocator)
	j.md_doc.alloc = context.allocator
	markdown.read(j.md_doc, j.src)
	if !ui.post(&j.app.main.state, markdown_preview_done, j) { markdown_job_free(j) }
}

@(private = "file")
markdown_preview_done :: proc(data: rawptr, _: u64) {
	j := (^Markdown_Job)(data)
	defer markdown_job_free(j)
	d := doc_by_id(j.app, j.id)
	if d == nil { return }
	p := &d.preview
	p.busy = false
	if j.rev >= p.parsed_rev {
		context.allocator = runtime.heap_allocator()
		if p.doc != nil {
			markdown.doc_destroy(p.doc)
			free(p.doc)
		}
		delete(p.src)
		p.doc, j.md_doc = j.md_doc, nil
		p.src, j.src = j.src, ""
		p.parsed_rev = j.rev
	}
	// If the document changed while the worker ran, schedule one more parse immediately.
	if p.mode != .Off && d.version != nil && d.revision != p.parsed_rev {
		p.dirty = true
		p.due_ms = 0
	}
	host.host_settle(&j.app.main)
}

// Builds a document's content according to its Markdown preview mode.
markdown_doc_build :: proc(app: ^App, d: ^Doc) {
	if !doc_is_markdown(d) && d.preview.mode != .Off { d.preview.mode = .Off }
	switch d.preview.mode {
	case .Off:
		editor_build(app, d)
	case .Preview:
		markdown_preview_pane(app, d)
	case .Side_By_Side:
		if d.preview.split <= 0 { d.preview.split = 0.5 }
		ui.next({width = ui.fill(), height = ui.fill(), axis = .X})
		row := ui.build_box({}, fmt.tprintf("###md_split_row%d", d.id))
		if ui.parent(row) {
			row_w := max(row.size.x, 400)
			share := clamp(d.preview.split, 0.2, 0.8)
			left_w := row.size.x > 0 ? ui.px(math.round(row.size.x * share)) : ui.pct(share)
			ui.next({width = left_w, height = ui.fill()})
			if ui.column(id = fmt.tprintf("###md_left%d", d.id)) { editor_build(app, d) }
			_ = ui.splitter(fmt.tprintf("###md_split%d", d.id), .X, &d.preview.split, 0.2, 0.8, {default_size = 0.5, unit = row_w, flush = true})
			ui.next({width = ui.fill(), height = ui.fill()})
			if ui.column(id = fmt.tprintf("###md_right%d", d.id)) { markdown_preview_pane(app, d) }
		}
		markdown_sync_scroll(d)
	}
}

@(private = "file")
markdown_open_link :: proc(user: rawptr, url: string) {
	app := (^App)(user)
	if strings.has_prefix(url, "https://") || strings.has_prefix(url, "http://") {
		launch(app, .Url, url)
	}
}

@(private = "file")
markdown_preview_pane :: proc(app: ^App, d: ^Doc) {
	p := &d.preview
	es := &app.settings.editor
	pal := palette_of(es.scheme, app.theme_shown.light)
	em := ui.font_size()
	zoom := ui.zoom_zone(&app.zone, "")
	prose_size := math.round(em * zoom * ui.scale()) / ui.scale()
	mono := ui.text_face(.Mono)
	if mono == 0 { mono = app.shared.font }

	ui.next({width = ui.fill(), height = ui.fill(), bg = pal.background})
	flags := ui.Box_Flags{.Clip, .View_Scroll_Y, .View_Clamp_Y, .Allow_Overflow_Y, .Scrollbar_Reserve, .Draw_Background}
	sb := ui.build_box(flags, fmt.tprintf("###md_preview%d", d.id))
	p.scroll_key = u64(sb.key)
	_ = ui.signal(sb)
	if ui.parent(sb) {
		pad_x := math.round(em * 2.0)
		pad_y := math.round(em * 1.4)
		avail := max(sb.size.x - ui.scrollbar_room(sb, .Y), em * 20)
		col_w := min(avail - 2 * pad_x, em * 52)
		side := max(math.round((avail - col_w) * 0.5), pad_x)
		ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
		if ui.column(id = fmt.tprintf("###md_pv_outer%d", d.id)) {
			ui.spacer(ui.px(pad_y))
			ui.next({width = ui.fill(), height = ui.children_sum(), axis = .X})
			if ui.row(id = fmt.tprintf("###md_pv_row%d", d.id)) {
				ui.spacer(ui.px(side), exact = true)
				ui.next({width = ui.fill(), height = ui.children_sum(), axis = .Y})
				if ui.column(id = fmt.tprintf("###md_pv_body%d", d.id)) {
					if d.version != nil && d.version.bytes > PREVIEW_MAX_BYTES {
						if ui.tags("weak") { ui.label(tr("The file is too large to preview.")) }
					} else if p.doc != nil {
						opts := markdown.View_Options{
							mono       = mono,
							line_ratio = 1.5,
							user       = app,
							link       = markdown_open_link,
						}
						markdown.view(p.doc, fmt.tprintf("mdp%d", d.id), p.src, opts, size = prose_size)
					} else {
						if ui.tags("weak") { ui.label(tr("Rendering preview…")) }
					}
				}
				ui.spacer(ui.px(side), exact = true)
			}
			ui.spacer(ui.px(pad_y * 2))
		}
	}
}

// Proportional scroll sync between the editor and the preview pane in Side_By_Side mode.
@(private = "file")
markdown_sync_scroll :: proc(d: ^Doc) {
	p := &d.preview
	sb_ed := ui.box_from_key(ui.Key(d.view.box_key))
	sb_pv := ui.box_from_key(ui.Key(p.scroll_key))
	if sb_ed == nil || sb_pv == nil { return }
	ed_lim := ui.view_limit(sb_ed, .Y)
	pv_lim := ui.view_limit(sb_pv, .Y)
	ed_frac := ed_lim > 1 ? clamp(sb_ed.view_off.y / ed_lim, 0, 1) : 0
	pv_frac := pv_lim > 1 ? clamp(sb_pv.view_off.y / pv_lim, 0, 1) : 0
	if !p.synced {
		if pv_lim > 1 {
			sb_pv.view_target.y = ed_frac * pv_lim
			sb_pv.view_off.y = sb_pv.view_target.y
			pv_frac = ed_frac
		}
		p.last_ed_frac, p.last_pv_frac, p.synced = ed_frac, pv_frac, true
		return
	}
	EPS :: 0.002
	ed_moved := abs(ed_frac - p.last_ed_frac) > EPS
	pv_moved := abs(pv_frac - p.last_pv_frac) > EPS
	if ed_moved && !pv_moved && pv_lim > 1 {
		sb_pv.view_target.y = ed_frac * pv_lim
		p.last_ed_frac, p.last_pv_frac = ed_frac, ed_frac
	} else if pv_moved && !ed_moved && ed_lim > 1 {
		sb_ed.view_target.y = pv_frac * ed_lim
		p.last_ed_frac, p.last_pv_frac = pv_frac, pv_frac
	} else {
		p.last_ed_frac, p.last_pv_frac = ed_frac, pv_frac
	}
}
