package plume

// The context menus: a right click in the text opens its menu (the clipboard, the selections, the lines, the file), a
// right click on a tab the dock's own. Their items are the actions of the table (actions.odin): their labels, keys and
// icons.

import "core:fmt"
import i18n "gt:i18n"
import syntax "gt:syntax"
import "gt:ui"
import text "text"

TEXT_MENU        :: "plume_text_menu"
OPEN_WITH_MENU   :: "plume_open_with_menu"
LANGUAGE_MENU    :: "plume_language_menu"
ENCODING_MENU    :: "plume_encoding_menu"
LINE_ENDING_MENU :: "plume_line_ending_menu"
INDENTATION_MENU :: "plume_indentation_menu"
MENU_WIDTH_EM    :: 17

// Opens a dedicated scoped picker anchored above its status bar button (toggles closed if already open).
picker_open :: proc(app: ^App, menu_id: string, anchor_key: ui.Key) {
	if ui.menu_is_open(menu_id) { ui.menu_close(); return }
	if b := ui.box_from_key(anchor_key); b != nil && b.rect.max.x > b.rect.min.x {
		ui.menu_open(menu_id, b.rect, b.key, from_keyboard = true, align = .End)
		return
	}
	ui.menu_open(menu_id, ui.mouse_pos(), from_keyboard = true)
}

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
	picker_menus_build(app, em)
}

@(private = "file")
picker_menus_build :: proc(app: ^App, em: f32) {
	d := current_doc(app)
	if d == nil || d.version == nil { return }
	if ui.menu(LANGUAGE_MENU, em * 15) {
		ui.menu_heading(i18n.tr("Language"))
		if ui.menu_item(i18n.tr("Plain text"), checked = !d.has_language).clicked {
			d.has_language = false
			focus_editor(app)
		}
		for l in syntax.LANGUAGES {
			if !l.highlight && l.label != "Markdown" { continue }
			if ui.menu_item(l.label, checked = d.has_language && d.language.label == l.label).clicked {
				d.language, d.has_language = l, true
				focus_editor(app)
			}
		}
	}
	if ui.menu(ENCODING_MENU, em * 14) {
		ui.menu_heading(i18n.tr("Encoding"))
		for name, e in text.ENCODING_NAMES {
			if ui.menu_item(name, checked = d.encoding == e).clicked {
				doc_set_encoding(app, d, e)
				focus_editor(app)
			}
		}
	}
	if ui.menu(LINE_ENDING_MENU, em * 11) {
		ui.menu_heading(i18n.tr("Line ending"))
		for name, e in text.ENDING_NAMES {
			if ui.menu_item(name, checked = d.ending == e).clicked {
				doc_set_ending(app, d, e)
				focus_editor(app)
			}
		}
	}
	if ui.menu(INDENTATION_MENU, em * 17) {
		ui.menu_heading(i18n.tr("Indentation"))
		spaces := doc_uses_spaces(app, d)
		if ui.menu_item(i18n.tr("Indent with spaces"), checked = spaces).clicked {
			d.indent_spaces = true
			pref_set_string(app, "editor.insert_spaces", "true")
			focus_editor(app)
		}
		if ui.menu_item(i18n.tr("Indent with tabs"), checked = !spaces).clicked {
			d.indent_spaces = false
			pref_set_string(app, "editor.insert_spaces", "false")
			focus_editor(app)
		}
		ui.menu_separator()
		ui.menu_heading(i18n.tr("Tab width"))
		cur_w := d_tab(app, d)
		for w in ([3]int{2, 4, 8}) {
			if ui.menu_item(fmt.tprintf(i18n.tr("Tab width: %d"), w), checked = cur_w == w).clicked {
				d.tab_width = w
				d.view.dirty = true
				pref_set_string(app, "editor.tab_width", fmt.tprintf("%d", w))
				focus_editor(app)
			}
		}
		ui.menu_separator()
		if ui.menu_item(i18n.tr("Convert indentation to spaces")).clicked {
			convert_indentation(app, d, true)
			focus_editor(app)
		}
		if ui.menu_item(i18n.tr("Convert indentation to tabs")).clicked {
			convert_indentation(app, d, false)
			focus_editor(app)
		}
	}
}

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

// The menu bar of the title bar: File, Edit, Selection, View, Go, Find, Help. Each line is an action of the table
// (its words, its keys, its icon), greyed when it cannot act.
menus_bar :: proc(app: ^App, em: f32) {
	file := ui.menu_bar_button(fmt.tprintf("%s###menu_file", i18n.tr("File")))
	edit := ui.menu_bar_button(fmt.tprintf("%s###menu_edit", i18n.tr("Edit")))
	sel  := ui.menu_bar_button(fmt.tprintf("%s###menu_selection", i18n.tr("Selection")))
	view := ui.menu_bar_button(fmt.tprintf("%s###menu_view", i18n.tr("View")))
	go   := ui.menu_bar_button(fmt.tprintf("%s###menu_go", i18n.tr("Go")))
	find := ui.menu_bar_button(fmt.tprintf("%s###menu_find", i18n.tr("Find")))
	help := ui.menu_bar_button(fmt.tprintf("%s###menu_help", i18n.tr("Help")))
	w := em * MENU_WIDTH_EM
	if ui.menu(file, w) {
		item(app, .New); item(app, .Open); item(app, .Open_Folder); item(app, .Recent)
		ui.menu_separator()
		item(app, .Save); item(app, .Save_As); item(app, .Save_All); item(app, .Reload)
		ui.menu_separator()
		item(app, .Close_Tab); item(app, .New_Window)
		ui.menu_separator()
		item(app, .Settings); item(app, .Quit)
	}
	if ui.menu(edit, w) {
		item(app, .Undo); item(app, .Redo)
		ui.menu_separator()
		if d := current_doc(app); d != nil && d.version != nil {
			clip_item(app, i18n.tr("Cut"), "cut", true)
			clip_item(app, i18n.tr("Copy"), "copy", false)
			clip_item(app, i18n.tr("Paste"), "paste", false)
			ui.menu_separator()
		}
		item(app, .Toggle_Comment); item(app, .Duplicate_Line); item(app, .Delete_Line); item(app, .Join_Lines)
		item(app, .Upper_Case); item(app, .Lower_Case); item(app, .Sort_Lines)
		ui.menu_separator()
		item(app, .Encoding); item(app, .Line_Ending); item(app, .Indentation); item(app, .Language)
	}
	if ui.menu(sel, w) {
		item(app, .Select_Line); item(app, .Select_Next); item(app, .Select_All_Matches); item(app, .Split_Lines)
		ui.menu_separator()
		item(app, .Move_Line_Up); item(app, .Move_Line_Down); item(app, .Line_Below); item(app, .Line_Above)
	}
	if ui.menu(view, w) {
		item(app, .Files); item(app, .Wrap); item(app, .Minimap); item(app, .Whitespace)
		ui.menu_separator()
		item(app, .Markdown_Preview); item(app, .Markdown_Side_By_Side)
		ui.menu_separator()
		item(app, .Split_Right); item(app, .Split_Left)
		ui.menu_separator()
		item(app, .Fold); item(app, .Unfold); item(app, .Fold_All); item(app, .Unfold_All)
		ui.menu_separator()
		item(app, .Theme_Next); item(app, .Text_Bigger); item(app, .Text_Smaller); item(app, .Full_Screen)
		ui.menu_separator()
		item(app, .Terminal); item(app, .Run_Recipe); item(app, .Rerun_Recipe)
	}
	if ui.menu(go, w) {
		item(app, .Go_To_File); item(app, .Go_To_Line); item(app, .Go_To_Bracket)
		ui.menu_separator()
		item(app, .Next_Change); item(app, .Previous_Change); item(app, .Show_Change)
		ui.menu_separator()
		item(app, .Next_Place); item(app, .Previous_Place)
		ui.menu_separator()
		item(app, .Recent)
	}
	if ui.menu(find, w) {
		item(app, .Find); item(app, .Replace); item(app, .Find_Next); item(app, .Find_Previous)
		ui.menu_separator()
		item(app, .Find_In_Files)
	}
	if ui.menu(help, w) {
		item(app, .Shortcuts); item(app, .Changelog); item(app, .Website); item(app, .Report)
		ui.menu_separator()
		item(app, .Check_Updates); item(app, .About)
	}
}
