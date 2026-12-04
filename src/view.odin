package plume

// The window, built each frame from the App: the title bar (the window's own), the last crash's bar, the dock (the
// documents' tabs, side by side when the person splits them; the folder's files; find in files) or the settings, then
// the status bar. A frame reads the documents and their caches; it computes nothing in proportion to a file's length.

import "core:fmt"
import "core:math"
import "core:path/filepath"
import "core:time"
import crash_bar "gt:crash_bar"
import host "gt:host"
import lucide "gt:lucide"
import prefs_page "gt:prefs_page"
import "gt:ui"
import text "text"

TOOL_EM   :: 2.1
STATUS_EM :: 1.9
HALO_ROOM_PX :: 2

view_build :: proc(h: ^host.Host, size: host.Vec2) {
	app := (^App)(h.user)
	app.frames += 1
	build_start := time.tick_now()
	defer {
		app.last_build = time.tick_since(build_start)
		if app.frames == 1 { app.first_build = app.last_build }
		ui.value_history_push(&app.build_ms, f32(time.duration_milliseconds(app.last_build)))
	}
	em := ui.font_size()
	if prefs_page.themes_file_poll(&app.themes_file, &h.state) { host.host_settle(h) }
	git_follow(app)
	markdown_preview_follow(app)
	session_follow(app)
	autosave_follow(app)
	app.settings_open = ui.view_is_open(&app.views, VIEW_SETTINGS)
	shells_build_begin(app)
	defer shells_build_end(app)
	if ui.views_frame(&app.views) {
		window_keys(app)
		if !app.settings_open && !app.about_open && ui.focus_key() == app.editor_key && app.editor_key != 0 {
			actions_keys(app)
		}
		actions_build(app)
		ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
		page := ui.build_box({.Draw_Background}, "###page")
		if ui.parent(page) { build_page(app, em) }
		menus_build(app, em)
		install_follow(app)
		about_build(app)
	}
	first_frames(app)
}

// The opening's numbers and what waits for the first frame (src/md/features/opening.md).
@(private = "file")
first_frames :: proc(app: ^App) {
	if app.first_text_frame == 0 && !app.text_built {
		for d in app.docs {
			if (d.state == .Ready || d.state == .Partial) && d.version != nil && d.id == app.current { app.text_built = true }
		}
		if app.frames == 2 && len(app.docs) == 0 { app_after_first_frame(app) }
	}
	session_lazy_follow(app)
}

@(private = "file")
autosave_follow :: proc(app: ^App) {
	if app.autosave_at == 0 { return }
	now := ui.now_ms()
	if now < app.autosave_at { ui.wake_within(&app.main.state, int(app.autosave_at - now + 1)); return }
	app.autosave_at = 0
	if app.settings.autosave == .Delay { autosave_all(app) }
}

@(private = "file")
build_page :: proc(app: ^App, em: f32) {
	build_title(app, em)
	ui.hline(ui.fill())
	crash_bar.bar(&app.crash_bar, {name = APP_TITLE, version = APP_VERSION, repository = "sachahjkl/plume"})
	// (the side panels' space: its centre the documents; settings opens in a modal over it so changes show live behind)
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.views_dock(&app.views, BODY_SPACE, {content = true}) {
		ui.next({width = ui.fill(), height = ui.fill()})
		if ui.row(id = "###body") { dock_build(app, em) }
	}
	search_bar_build(app, em)
	ui.hline(ui.fill())
	build_status(app, em)
}

@(private = "file")
glyph :: proc(g: string, width: f32, fg: Maybe(ui.Color) = nil, size: f32 = 0) {
	ui.next({width = ui.px(width), height = ui.pct(1), font = ui.lucide_icons(), font_size = size > 0 ? size : ui.font_size(), text_align = .Center, fg = fg})
	ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###g%d", g, ui.parent_box().child_count))
}

@(private = "file")
title_tool :: proc(app: ^App, a: Action, em: f32) {
	c := ACTIONS[a]
	h := ui.dense(em * 1.8)
	ui.next({width = ui.px(h), height = ui.px(h), radius = em * 0.35})
	sig := ui.button(c.id, icon = c.icon, o = {face = .Ghost, tip = ui.command_tip(c), icon_font = ui.lucide_icons(), disabled = !action_enabled(app, a), lit = action_on(app, a)})
	ui.act_command(sig.box, c.id)
	if sig.clicked { action_run(app, a) }
}

// The title bar: the mark, the menus (every command with its words and its keys, as other editors have them: nothing
// is a glyph without words), the file's name and folder at the middle, the window's buttons. Its free part moves the
// window.
@(private = "file")
build_title :: proc(app: ^App, em: f32) {
	ui.next({width = ui.fill(), height = ui.px(ui.dense(em * TOOL_EM) + 2 * (ui.MACHINED_OVERFLOW_PX + HALO_ROOM_PX) * ui.scale())})
	if ui.title_bar("###titlebar") {
		ui.space(ui.SPACE_2)
		ui.logo("###logo", math.round(em * 1.3))
		ui.space(ui.SPACE_1)
		menus_bar(app, em)
		// the title, at the middle of the bar: the file's name, then its folder, weak
		d := current_doc(app)
		bar := ui.parent_box().rect
		// (no document: the empty page says the program's name; the bar says nothing)
		name, folder := "", ""
		if d != nil {
			name = d.title
			if doc_edited(d) { name = fmt.tprintf("%s ●", d.title) }
			if d.path != "" { folder = filepath.base(filepath.dir(d.path)) }
		}
		ui.next({width = ui.fill(), height = ui.pct(1)})
		if ui.row(.Center, id = "###title_row") {
			// (centred on the window, not on the room the menus leave: the side with less beside it gets the
			// difference, measured on the last frame's layout)
			r := ui.parent_box().rect
			lean := (r.min.x - bar.min.x) - (bar.max.x - r.max.x)
			if lean < 0 { ui.spacer(ui.px(-lean), exact = true) }
			ui.spacer(ui.fill())
			ui.label(fmt.tprintf("%s###title", name))
			if folder != "" {
				ui.space(ui.SPACE_1)
				if ui.tags("weak") { ui.label(fmt.tprintf("— %s###title_folder", folder)) }
			}
			ui.spacer(ui.fill())
			if lean > 0 { ui.spacer(ui.px(lean), exact = true) }
		}
		if d != nil && d.version != nil && doc_is_markdown(d) {
			title_tool(app, .Markdown_Preview, em)
			ui.space(ui.SPACE_1)
			title_tool(app, .Markdown_Side_By_Side, em)
			ui.space(ui.SPACE_1)
		}
		if app.settings.system_title {
			ui.space(ui.SPACE_2)
		} else {
			ui.space(ui.TOOL_GAP)
			ui.window_buttons()
		}
	}
}

// The dock: the documents and the panels, each in its stack of tabs.
@(private = "file")
dock_build :: proc(app: ^App, em: f32) {
	if len(app.docs) == 0 {
		ui.next({width = ui.fill(), height = ui.fill()})
		if ui.column() { empty_view(app) }
		return
	}
	ui.next({width = ui.fill(), height = ui.fill()})
	ui.dock_begin(&app.dock, "###dock", {title = dock_title, user = app, close_buttons = true, on_save = proc(user: rawptr, d: ^ui.Dock) { session_dirty((^App)(user)) }})
	for d in app.docs {
		if ui.dock_panel(&app.dock, d.id) { doc_build(app, d, em) }
	}
	res := ui.dock_end(&app.dock)
	// (a key showed another panel of the current document's stack, Ctrl+Tab or Alt+2: that document becomes the current
	// one, and its text takes the keyboard)
	if d := doc_by_id(app, app.current); d != nil && !ui.dock_shown(&app.dock, d.id) {
		if leaf := ui.dock_leaf_of(&app.dock, d.id); leaf != ui.DOCK_NONE {
			if shown := app.dock.nodes[leaf].active; shown != d.id && doc_by_id(app, shown) != nil {
				app.current = shown
				app.focus_editor = true
			}
		}
	}
	if res.closed != 0 {
		// (the dock let the tab go: a document with edits comes back and asks first)
		if d := doc_by_id(app, res.closed); d != nil {
			if doc_edited(d) {
				ui.dock_add(&app.dock, d.id, ui.dock_with(&app.dock, app.current != d.id ? app.current : 0))
				ui.dock_activate(&app.dock, d.id)
				close_tab(app, d)
			} else {
				doc_remove(app, d)
			}
		}
	}
	if len(app.docs) == 0 { app.current = 0 }
}

@(private = "file")
dock_title :: proc(user: rawptr, panel: u32) -> string {
	app := (^App)(user)
	// (a dot after the name while it holds edits; a lock when it cannot be written)
	if d := doc_by_id(app, panel); d != nil {
		switch {
		case doc_edited(d): return fmt.tprintf("%s ●", d.title)
		case d.read_only && !d.results: return fmt.tprintf("%s 🔒", d.title)
		}
		return d.title
	}
	return ""
}

// A document's panel: the bars over it, then its editor (or why it shows none).
@(private = "file")
doc_build :: proc(app: ^App, d: ^Doc, em: f32) {
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
	if ui.column(id = fmt.tprintf("###doc%d", d.id)) {
		if ui.hot_within(ui.parent_box().key) && ui.mouse_pressed() { app.current = d.id }
		if app.current == 0 || doc_by_id(app, app.current) == nil { app.current = d.id }
		if d.state == .Lazy { load_ask(app, d) }
		disk_bar_build(app, d)
		if app.find.open && app.current == d.id { find_bar_build(app, d) }
		switch {
		case d.version != nil:
			markdown_doc_build(app, d)
			if app.focus_editor && app.current == d.id {
				ui.set_focus(app.editor_key)
				app.focus_editor = false
			}
			if ui.focus_key() == app.editor_key && app.editor_key != 0 { app.current = d.id }
		case d.state == .Failed:
			ui.next({width = ui.fill(), height = ui.fill()})
			if ui.empty_state(fmt.tprintf("###failed%d", d.id), {icon = lucide.FILE_X, title = fmt.tprintf(tr("%s cannot be opened"), d.title), note = failure_text(d.failure)}) == 0 {}
		case:
			ui.spacer(ui.fill())
		}
	}
}

failure_text :: proc(f: Failure) -> string {
	switch f {
	case .None:       return ""
	case .Unreadable: return tr("The file cannot be read.")
	case .Binary:     return tr("It is not text: it holds bytes no text has.")
	case .Not_Exact:  return tr("Its bytes are not whole UTF-16: written back, they would change.")
	case .Not_File:   return tr("It is not a file: a folder, a pipe or a device.")
	}
	return ""
}

@(private = "file")
empty_view :: proc(app: ^App) {
	em := ui.font_size()
	actions := [?]ui.Empty_Action{
		{text = tr("New text"), icon = lucide.FILE_PLUS, intent = .Primary},
		{text = tr("Open a file…"), icon = lucide.FOLDER_OPEN},
		{text = tr("Open a folder…"), icon = lucide.FOLDER_TREE},
	}
	ui.next({width = ui.fill(), height = ui.fill(), axis = .Y, cross = .Center})
	if ui.parent(ui.build_box({}, "###empty")) {
		ui.spacer(ui.fill())
		// Draw Plume's real embedded logo instead of a Lucide glyph.
		ui.logo("###empty_logo", math.round(em * 4.5))
		ui.spacer(ui.px(em * 0.6))
		ui.next({width = ui.fill(), height = ui.px(em * 1.8), font_size = em * 1.1, text_align = .Center, flags = {.Selectable}})
		ui.label(fmt.tprintf("%s###empty_title", ui.text_shown(tr("Plume"))))
		if ui.tags("weak") {
			ui.next({width = ui.px(em * ui.EMPTY_STATE_NOTE_EM, 0), text_align = .Center})
			ui.paragraph(fmt.tprintf("%s###empty_note", ui.text_shown(tr("Drop files here, or open one."))))
		}
		ui.spacer(ui.px(em * 1.0))
		ui.next({width = ui.children_sum(), height = ui.px(ui.dense(em * 2.2))})
		if ui.row(.Center, {}, "###empty_actions") {
			clicked := -1
			for a, i in actions {
				if i > 0 { ui.spacer(ui.px(em * 0.6)) }
				if ui.button(fmt.tprintf("empty_action%d", i), a.text, a.icon, {icon_font = ui.lucide_icons(), intent = a.intent}).clicked { clicked = i }
			}
			switch clicked {
			case 0: action_run(app, .New)
			case 1: action_run(app, .Open)
			case 2: action_run(app, .Open_Folder)
			}
		}
		// (a little above the middle: the eye reads the top half first)
		ui.spacer(ui.fill())
		ui.spacer(ui.fill())
	}
}

// The status bar: a message for a few seconds, else the caret's place and the document's format, each a button that
// changes it.
@(private = "file")
build_status :: proc(app: ^App, em: f32) {
	h := ui.dense(em * STATUS_EM)
	ui.next({width = ui.fill(), height = ui.px(h)})
	ui.a11y({role = .Status, live = .Polite})
	if ui.row(.Center) {
		ui.space(ui.SPACE_1)
		ui.next({height = ui.px(h - 4)})
		if b := prefs_page.update_badge(app.updates.updater, proc(user: rawptr) { app_restart((^App)(user)) }, app); b != nil {
			ui.space(ui.CONTROL_GAP)
		}
		if ui.style({font_size = em * 0.85}) {
			d := current_doc(app)
			if app.git_status.branch != "" {
				status_item(app, "st_branch", lucide.GIT_BRANCH, app.git_status.branch, .Files, h)
			}
			msg := ui.status_text(&app.status)
			if msg == "" && d != nil {
				switch d.state {
				case .Loading, .Lazy: msg = fmt.tprintf(tr("Reading %s…"), d.title)
				case .Partial:        msg = fmt.tprintf(tr("Reading the rest of %s…"), d.title)
				case .Failed, .Ready:
				}
			}
			ui.space(ui.SPACE_2)
			ui.next({width = ui.fill(), flags = {.Selectable}})
			if ui.tags("weak") { ui.label(fmt.tprintf("%s###status", msg)) }
			if d != nil && d.version != nil {
				p := doc_primary(d)
				place := fmt.tprintf(tr("Ln %d, Col %d"), p.head.line + 1, text.cells_at(text.line(d.version, p.head.line), p.head.col, d_tab(app, d)) + 1)
				if len(d.sels) > 1 { place = fmt.tprintf(tr("%s · %d selections"), place, len(d.sels)) }
				if d.read_only {
					status_item(app, "st_ro", lucide.LOCK, tr("Read-only"), .Reload, h)
					status_rule(h)
				}
				status_item(app, "st_place", "", place, .Go_To_Line, h)
				status_rule(h)
				app.status_indent_key = status_item(app, "st_indent", "", doc_uses_spaces(app, d) ? fmt.tprintf(tr("Spaces: %d"), d_tab(app, d)) : fmt.tprintf(tr("Tabs: %d"), d_tab(app, d)), .Indentation, h)
				status_rule(h)
				app.status_enc_key = status_item(app, "st_enc", "", text.ENCODING_NAMES[d.encoding], .Encoding, h)
				status_rule(h)
				app.status_eol_key = status_item(app, "st_eol", "", text.ENDING_NAMES[d.ending], .Line_Ending, h)
				status_rule(h)
				app.status_lang_key = status_item(app, "st_lang", "", d.has_language ? d.language.label : tr("Plain text"), .Language, h)
			}
		}
		ui.space(ui.SPACE_1)
	}
}

// An item of the status bar: its words (an icon before them), a press runs its action; the action's words and keys are
// its tooltip.
@(private = "file")
status_item :: proc(app: ^App, id, icon, words: string, a: Action, h: f32) -> ui.Key {
	em := ui.font_size()
	ui.next({height = ui.px(h - 2), radius = em * 0.25, text_pad = em * 0.55})
	sig := ui.button(id, words, icon = icon, o = {face = .Ghost, tip = ui.command_tip(ACTIONS[a]), icon_font = icon != "" ? ui.lucide_icons() : {}})
	if sig.clicked { action_run(app, a) }
	return sig.box.key
}

// A thin rule between two items.
@(private = "file")
status_rule :: proc(h: f32) {
	line := max(1, ui.scale()) / ui.scale()
	c := ui.color("weak text")
	c.a *= 0.45
	ui.next({width = ui.px(line), height = ui.px(h * 0.55), bg = c})
	ui.build_box({.Draw_Background}, "")
}
