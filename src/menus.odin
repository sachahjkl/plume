package plume

// The context menus: a right click in the text opens its menu (the clipboard, the selections, the lines, the file), a
// right click on a tab the dock's own. Their items are the actions of the table (actions.odin): their labels, keys and
// icons.

import i18n "gt:i18n"
import "gt:ui"

TEXT_MENU      :: "plume_text_menu"
OPEN_WITH_MENU :: "plume_open_with_menu"
MENU_WIDTH_EM  :: 17

text_menu_open :: proc(app: ^App, d: ^Doc) {
	app.current = d.id
	if d.path != "" { open_with_ask(app, d.path) }
	ui.menu_open(TEXT_MENU, ui.mouse_pos())
}

menus_build :: proc(app: ^App, em: f32) {
	if ui.menu(TEXT_MENU, em * MENU_WIDTH_EM) {
		app.menu_was_open = true
		clip_item(app, i18n.tr("Cut"), "cut", true)
		clip_item(app, i18n.tr("Copy"), "copy", false)
		clip_item(app, i18n.tr("Paste"), "paste", false)
		ui.menu_separator()
		item(app, .Select_Next)
		item(app, .Select_All_Matches)
		item(app, .Toggle_Comment)
		item(app, .Duplicate_Line)
		item(app, .Delete_Line)
		ui.menu_separator()
		item(app, .Find)
		item(app, .Go_To_Line)
		item(app, .Show_Change)
		ui.menu_separator()
		item(app, .Copy_Path)
		item(app, .Reveal)
		if ui.menu_submenu(i18n.tr("Open with"), icon = ACTIONS[.Open_With].icon) { open_with_items(app) }
	} else if app.menu_was_open {
		app.menu_was_open = false
	}
	if ui.menu(OPEN_WITH_MENU, em * MENU_WIDTH_EM) { open_with_items(app) }
}

@(private = "file")
item :: proc(app: ^App, a: Action) {
	c := ACTIONS[a]
	sig := ui.menu_item(i18n.tr(c.label), ui.command_shortcut(c), disabled = !action_enabled(app, a), icon = c.icon)
	ui.act_command(sig.box, c.id)
	if sig.clicked { action_run(app, a) }
}

// Cut, copy and paste of the text, by the text's own keys.
@(private = "file")
clip_item :: proc(app: ^App, label, id: string, cut: bool) {
	d := current_doc(app)
	if d == nil || d.version == nil { return }
	sig := ui.menu_item(label, "", disabled = cut && !doc_writable(d))
	if !sig.clicked { return }
	switch id {
	case "cut":   copy_selection(app, d, true)
	case "copy":  copy_selection(app, d, false)
	case "paste": ui.paste_request(app.editor_key)
	}
}

@(private = "file")
open_with_items :: proc(app: ^App) {
	if !ui.open_with_items(&app.open_with, "ow") { return }
	if h, ok := ui.open_with_chosen(&app.open_with); ok { launch(app, .Open_With, app.open_with.path, h.id, h.name) }
}
