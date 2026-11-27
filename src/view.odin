package plume

// The window, built each frame from the App: the title bar (the window's own), the last crash's bar, the dock (the
// documents' tabs, side by side when the person splits them; the folder's files; find in files) or the settings, then
// the status bar. A frame reads the documents and their caches; it computes nothing in proportion to a file's length.

import "core:fmt"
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
	session_follow(app)
	autosave_follow(app)
	if ui.views_frame(&app.views) {
		window_keys(app)
		if app.settings_open {
			settings_keys(app)
		} else if ui.focus_key() == app.editor_key && app.editor_key != 0 {
			actions_keys(app)
		}
		actions_build(app)
		ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
		page := ui.build_box({.Draw_Background}, "###page")
		if ui.parent(page) { build_page(app, em) }
		menus_build(app, em)
		install_follow(app)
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
	ui.next({width = ui.fill(), height = ui.fill()})
	if ui.row() {
		if app.settings_open {
			ui.next({width = ui.fill(), height = ui.fill(), axis = .Y})
			if ui.column() { settings_build(app) }
		} else {
			dock_build(app, em)
		}
	}
	ui.hline(ui.fill())
	build_status(app, em)
}

@(private = "file")
glyph :: proc(g: string, width: f32, fg: Maybe(ui.Color) = nil, size: f32 = 0) {
	ui.next({width = ui.px(width), height = ui.pct(1), font = ui.lucide_icons(), font_size = size > 0 ? size : ui.font_size(), text_align = .Center, fg = fg})
	ui.build_box({.Draw_Text, .No_Text_Trunc}, fmt.tprintf("%s###g%d", g, ui.parent_box().child_count))
}

@(private = "file")
tool :: proc(app: ^App, a: Action, em: f32) {
	c := ACTIONS[a]
	ui.next({width = ui.px(em * TOOL_EM), height = ui.px(em * TOOL_EM), radius = em * 0.4})
	sig := ui.button(c.id, icon = c.icon, o = {tip = ui.command_tip(c), icon_font = ui.lucide_icons(), disabled = !action_enabled(app, a), lit = action_on(app, a)})
	ui.act_command(sig.box, c.id)
	if sig.clicked { action_run(app, a) }
}

@(private = "file")
build_title :: proc(app: ^App, em: f32) {
	ui.next({width = ui.fill(), height = ui.px(ui.dense(em * TOOL_EM) + 2 * (ui.MACHINED_OVERFLOW_PX + HALO_ROOM_PX) * ui.scale())})
	if ui.title_bar("###titlebar") {
		ui.space(ui.SPACE_2)
		glyph(lucide.FEATHER, em * 1.8, ui.color("accent"), em * 1.3)
		ui.space(ui.ICON_GAP)
		title := APP_TITLE
		d := current_doc(app)
		switch {
		case app.settings_open: title = tr("Settings")
		case d != nil:
			title = d.title
			if d.path != "" { title = fmt.tprintf("%s — %s", filepath.base(d.path), filepath.base(filepath.dir(d.path))) }
		}
		ui.next({width = ui.fill(), height = ui.pct(1)})
		ui.label(fmt.tprintf("%s###title", title))
		if app.settings_open {
			ui.next({width = ui.px(em * TOOL_EM), height = ui.px(em * TOOL_EM), radius = em * 0.4})
			if ui.button("back", icon = lucide.ARROW_LEFT, o = {tip = ui.key_tip(tr("Back to the text"), {.Escape, {}}), icon_font = ui.lucide_icons()}).clicked { app.settings_open = false }
		} else {
			tool(app, .Files, em)
			tool(app, .New, em)
			tool(app, .Open, em)
			tool(app, .Save, em)
			tool(app, .Find_In_Files, em)
			tool(app, .Settings, em)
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
	if len(app.docs) == 0 && !ui.dock_has(&app.dock, u32(Panel.Files)) && !ui.dock_has(&app.dock, u32(Panel.Search)) {
		ui.next({width = ui.fill(), height = ui.fill()})
		if ui.column() { empty_view(app) }
		return
	}
	ui.next({width = ui.fill(), height = ui.fill()})
	ui.dock_begin(&app.dock, "###dock", {title = dock_title, user = app, close_buttons = true, on_save = proc(user: rawptr, d: ^ui.Dock) { session_dirty((^App)(user)) }})
	if ui.dock_panel(&app.dock, u32(Panel.Files)) { files_build(app) }
	if ui.dock_panel(&app.dock, u32(Panel.Search)) { search_build(app) }
	for d in app.docs {
		if ui.dock_panel(&app.dock, d.id) { doc_build(app, d, em) }
	}
	res := ui.dock_end(&app.dock)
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
	if len(app.docs) == 0 && ui.dock_has(&app.dock, u32(Panel.Files)) == false && ui.dock_has(&app.dock, u32(Panel.Search)) == false { app.current = 0 }
}

@(private = "file")
dock_title :: proc(user: rawptr, panel: u32) -> string {
	app := (^App)(user)
	switch panel {
	case u32(Panel.Files):  return tr("Files")
	case u32(Panel.Search): return tr("Find in files")
	}
	// (a dot after the name while it holds edits; a lock when it cannot be written)
	if d := doc_by_id(app, panel); d != nil {
		switch {
		case doc_edited(d): return fmt.tprintf("%s ●", d.title)
		case d.read_only:   return fmt.tprintf("%s 🔒", d.title)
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
			editor_build(app, d)
			if app.focus_editor && app.current == d.id {
				ui.set_focus(app.editor_key)
				app.focus_editor = false
			}
			if ui.focus_key() == app.editor_key && app.editor_key != 0 { app.current = d.id }
			if app.git_preview.open && app.git_preview.doc == d.id {
				// (under the change's last row, at the text's left)
				if sb := ui.box_from_key(ui.Key(d.view.box_key)); sb != nil {
					r := app.git_preview.run
					last := r.line + max(r.count, 1) - 1
					y := sb.rect.min.y + d.view.pad + f32(vrow_of_line(d, min(last, text.line_count(d.version) - 1)) + 1) * d.view.line_h - sb.view_off.y
					git_preview_build(app, d, {{sb.rect.min.x, y}, {sb.rect.min.x + em * 4, y + 1}})
				}
			}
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
	e := ui.Empty_State{icon = lucide.FEATHER, title = tr("Plume"), note = tr("Drop files here, or open one."),
		actions = {{text = tr("New text"), icon = lucide.FILE_PLUS, intent = .Primary}, {text = tr("Open a file…"), icon = lucide.FOLDER_OPEN}, {text = tr("Open a folder…"), icon = lucide.FOLDER_TREE}}}
	ui.next({width = ui.fill(), height = ui.fill()})
	switch ui.empty_state("###empty", e) {
	case 0: action_run(app, .New)
	case 1: action_run(app, .Open)
	case 2: action_run(app, .Open_Folder)
	}
}

// The status bar: a message for a few seconds, else the caret's place and the document's format, each a button that
// changes it.
@(private = "file")
build_status :: proc(app: ^App, em: f32) {
	ui.next({width = ui.fill(), height = ui.px(ui.dense(em * STATUS_EM))})
	ui.a11y({role = .Status, live = .Polite})
	if ui.row(.Center) {
		ui.space(ui.SPACE_3)
		ui.next({height = ui.px(ui.dense(em * (STATUS_EM - 0.45)))})
		if b := prefs_page.update_badge(app.updates.updater, proc(user: rawptr) { app_restart((^App)(user)) }, app); b != nil {
			ui.space(ui.CONTROL_GAP)
		}
		if ui.style({font_size = em * 0.88}) {
			d := current_doc(app)
			msg := ui.status_text(&app.status)
			if msg == "" && d != nil && !app.settings_open {
				switch d.state {
				case .Loading, .Lazy: msg = fmt.tprintf(tr("Reading %s…"), d.title)
				case .Partial:        msg = fmt.tprintf(tr("Reading the rest of %s…"), d.title)
				case .Failed, .Ready:
				}
			}
			ui.next({width = ui.fill(), flags = {.Selectable}})
			if ui.tags("weak") { ui.label(fmt.tprintf("%s###status", msg)) }
			if d != nil && d.version != nil && !app.settings_open {
				p := doc_primary(d)
				place := fmt.tprintf(tr("Ln %d, Col %d"), p.head.line + 1, text.cells_at(text.line(d.version, p.head.line), p.head.col, d_tab(app, d)) + 1)
				if len(d.sels) > 1 { place = fmt.tprintf(tr("%s · %d selections"), place, len(d.sels)) }
				status_button(app, "st_place", place, .Go_To_Line)
				if d.read_only { status_button(app, "st_ro", tr("Read-only"), .Reload) }
				status_button(app, "st_indent", doc_uses_spaces(app, d) ? fmt.tprintf(tr("Spaces: %d"), d_tab(app, d)) : fmt.tprintf(tr("Tabs: %d"), d_tab(app, d)), .Indentation)
				status_button(app, "st_enc", text.ENCODING_NAMES[d.encoding], .Encoding)
				status_button(app, "st_eol", text.ENDING_NAMES[d.ending], .Line_Ending)
				status_button(app, "st_lang", d.has_language ? d.language.label : tr("Plain text"), .Language)
			}
			ui.space(ui.SPACE_2)
			if ui.tags("weak") {
				ui.kbd("Ctrl+K")
				ui.space(ui.SPACE_1)
				ui.label(fmt.tprintf("%s###palette_hint", tr("Commands")))
			}
		}
		ui.space(ui.SPACE_3)
	}
}

@(private = "file")
status_button :: proc(app: ^App, id, words: string, a: Action) {
	ui.next({height = ui.pct(1)})
	sig := ui.button(id, words, o = {face = .Ghost, tip = ui.command_tip(ACTIONS[a])})
	if sig.clicked { action_run(app, a) }
}
