package plume

// Every act of the program, named once: its label, group, keys and icon (gui_toolkit's commands). The same table gives
// the keys, the tools' tips, the command palette (Ctrl+K) and the sheet of the keys (F1). The document's acts act on the
// current document (the tab last shown or typed in).

import "base:runtime"
import "core:path/filepath"
import "core:slice"
import i18n "gt:i18n"
import lucide "gt:lucide"
import "gt:platform"
import prefs_page "gt:prefs_page"
import "gt:ui"
import text "text"

Action :: enum u8 {
	New, Open, Open_Folder, Recent, Save, Save_As, Save_All, Reload, Close_Tab,
	Go_To_File,
	Run_Recipe, Rerun_Recipe, Terminal, Next_Place, Previous_Place, Reopen_Tab,
	Undo, Redo, Find, Replace, Find_Next, Find_Previous, Find_In_Files, Go_To_Line,
	Select_Next, Select_All_Matches, Split_Lines, Select_Line, Delete_Line, Duplicate_Line, Move_Line_Up, Move_Line_Down,
	Toggle_Comment, Join_Lines, Line_Below, Line_Above, Go_To_Bracket, Upper_Case, Lower_Case, Sort_Lines,
	Fold, Unfold, Fold_All, Unfold_All, Next_Change, Previous_Change, Show_Change,
	Files, Wrap, Minimap, Whitespace, Markdown_Preview, Markdown_Side_By_Side, Split_Right, Split_Left,
	Language, Encoding, Line_Ending, Indentation, Reveal, Copy_Path, Open_With,
	Settings, Shortcuts,
	// the program's own (program_actions.odin): the suite's commands, by its ids and keys
	New_Window, Minimize, Maximize, Full_Screen, Check_Updates, Update_Install, Update_Restart, About, Website, Report,
	Changelog, Settings_Folder, Version_Copy, Theme_Next, Theme_Previous, Density, Animations, Text_Bigger, Text_Smaller,
	Text_Reset, Restart, Quit,
}

ACTIONS := [Action]ui.Command{
	.New            = {id = "new", label = i18n.later("New text"), group = i18n.later("File"), keys = {{.N, {.Ctrl}}}, icon = lucide.FILE_PLUS, tags = {"untitled", "blank", "tab"}, scope = .Window},
	.Open           = {id = "open", label = i18n.later("Open a file…"), group = i18n.later("File"), keys = {{.O, {.Ctrl}}}, icon = lucide.FOLDER_OPEN, tags = {"load"}, scope = .Window},
	.Open_Folder    = {id = "open_folder", label = i18n.later("Open a folder…"), group = i18n.later("File"), keys = {{.O, {.Ctrl, .Alt}}}, icon = lucide.FOLDER_TREE, tags = {"project", "workspace", "directory", "tree"}, scope = .Window},
	.Recent         = {id = "recent", label = i18n.later("Open a recent file…"), group = i18n.later("File"), keys = {{.O, {.Ctrl, .Shift}}}, icon = lucide.HISTORY, tags = {"history", "last", "reopen"}, scope = .Window},
	.Save           = {id = "save", label = i18n.later("Save"), group = i18n.later("File"), keys = {{.S, {.Ctrl}}}, icon = lucide.SAVE, tags = {"write"}, scope = .Window},
	.Save_As        = {id = "save_as", label = i18n.later("Save as…"), group = i18n.later("File"), keys = {{.S, {.Ctrl, .Shift}}}, icon = lucide.SAVE, tags = {"copy", "rename", "write"}, scope = .Window},
	.Save_All       = {id = "save_all", label = i18n.later("Save every file"), group = i18n.later("File"), keys = {{.S, {.Ctrl, .Alt}}}, icon = lucide.SAVE_ALL, tags = {"write"}, scope = .Window},
	.Reload         = {id = "reload", label = i18n.later("Read the file again"), group = i18n.later("File"), icon = lucide.REFRESH_CW, tags = {"revert", "discard", "disk"}, scope = .Window},
	.Close_Tab      = {id = "close_tab", label = i18n.later("Close the tab"), group = i18n.later("File"), keys = {{.W, {.Ctrl}}, {.F4, {.Ctrl}}}, icon = lucide.X, tags = {"close", "file"}, scope = .Window},
	.Undo           = {id = "undo", label = i18n.later("Undo"), group = i18n.later("Edit"), keys = {{.Z, {.Ctrl}}}, icon = lucide.UNDO_2, tags = {"back", "revert"}},
	.Redo           = {id = "redo", label = i18n.later("Redo"), group = i18n.later("Edit"), keys = {{.Z, {.Ctrl, .Shift}}, {.Y, {.Ctrl}}}, icon = lucide.REDO_2, tags = {"again"}},
	.Find           = {id = "find", label = i18n.later("Find"), group = i18n.later("Find"), keys = {{.F, {.Ctrl}}}, icon = lucide.SEARCH, tags = {"search", "look for"}, scope = .Window},
	.Replace        = {id = "replace", label = i18n.later("Replace"), group = i18n.later("Find"), keys = {{.H, {.Ctrl}}}, icon = lucide.REPLACE, tags = {"substitute", "change"}, scope = .Window},
	.Find_Next      = {id = "find_next", label = i18n.later("Next match"), group = i18n.later("Find"), keys = {{.F3, {}}}, icon = lucide.ARROW_DOWN, tags = {"search", "again"}, scope = .Window},
	.Find_Previous  = {id = "find_previous", label = i18n.later("Previous match"), group = i18n.later("Find"), keys = {{.F3, {.Shift}}}, icon = lucide.ARROW_UP, tags = {"search", "back"}, scope = .Window},
	.Find_In_Files  = {id = "find_in_files", label = i18n.later("Find in the folder's files"), group = i18n.later("Find"), keys = {{.F, {.Ctrl, .Shift}}}, icon = lucide.FILE_SEARCH, tags = {"grep", "search", "project", "all files"}, scope = .Window},
	.Run_Recipe     = {id = "run_recipe", label = i18n.later("Run a recipe…"), group = i18n.later("Terminal"), keys = {{.R, {.Ctrl, .Shift}}}, icon = lucide.PLAY, tags = {"task", "build", "make", "just", "npm"}, scope = .Window},
	.Rerun_Recipe   = {id = "rerun_recipe", label = i18n.later("Run the last recipe again"), group = i18n.later("Terminal"), keys = {{.B, {.Ctrl, .Shift}}}, icon = lucide.PLAY, tags = {"build", "again", "task"}, scope = .Window},
	.Terminal       = {id = "terminal", label = i18n.later("Terminal"), group = i18n.later("Terminal"), keys = {{.Grave, {.Ctrl}}}, icon = lucide.TERMINAL, tags = {"shell", "console", "command line"}, scope = .Window},
	.Next_Place     = {id = "next_place", label = i18n.later("Next error"), group = i18n.later("Terminal"), keys = {{.F8, {}}}, icon = lucide.ALERT_TRIANGLE, tags = {"problem", "warning", "compiler"}, scope = .Window},
	.Previous_Place = {id = "previous_place", label = i18n.later("Previous error"), group = i18n.later("Terminal"), keys = {{.F8, {.Shift}}}, icon = lucide.ALERT_TRIANGLE, tags = {"problem", "warning", "compiler"}, scope = .Window},
	.Reopen_Tab     = {id = "reopen_tab", label = i18n.later("Reopen the closed tab"), group = i18n.later("File"), keys = {{.T, {.Ctrl, .Shift}}}, icon = lucide.HISTORY, tags = {"undo close", "restore", "last"}, scope = .Window},
	.Go_To_File     = {id = "go_to_file", label = i18n.later("Go to a file…"), group = i18n.later("File"), keys = {{.P, {.Ctrl}}}, icon = lucide.FILE_SEARCH_2, tags = {"quick open", "find file", "name"}, scope = .Window},
	.Go_To_Line     = {id = "go_to_line", label = i18n.later("Go to a line…"), group = i18n.later("Find"), keys = {{.G, {.Ctrl}}}, icon = lucide.HASH, tags = {"line number", "column", "jump"}},
	.Select_Next    = {id = "select_next", label = i18n.later("Select the next one too"), group = i18n.later("Selection"), keys = {{.D, {.Ctrl}}}, icon = lucide.TEXT_CURSOR_INPUT, tags = {"multiple cursors", "occurrence", "word"}},
	.Select_All_Matches = {id = "select_all_matches", label = i18n.later("Select every one"), group = i18n.later("Selection"), keys = {{.L, {.Ctrl, .Shift}}}, icon = lucide.SQUARE_DASHED_TEXT, tags = {"multiple cursors", "occurrences", "all"}},
	.Split_Lines    = {id = "split_lines", label = i18n.later("A caret on each line of the selection"), group = i18n.later("Selection"), keys = {{.I, {.Alt, .Shift}}}, icon = lucide.TEXT_CURSOR, tags = {"multiple cursors", "lines", "column"}},
	.Select_Line    = {id = "select_line", label = i18n.later("Select the line"), group = i18n.later("Selection"), keys = {{.L, {.Ctrl}}}, icon = lucide.SQUARE_DASHED_TEXT, tags = {"expand"}},
	.Delete_Line    = {id = "delete_line", label = i18n.later("Delete the line"), group = i18n.later("Lines"), keys = {{.K, {.Ctrl, .Shift}}}, icon = lucide.TRASH_2, tags = {"remove", "erase"}},
	.Duplicate_Line = {id = "duplicate_line", label = i18n.later("Duplicate"), group = i18n.later("Lines"), keys = {{.D, {.Ctrl, .Shift}}}, icon = lucide.COPY, tags = {"copy", "clone", "line"}},
	.Move_Line_Up   = {id = "move_line_up", label = i18n.later("Move the line up"), group = i18n.later("Lines"), keys = {{.Up, {.Alt}}}, icon = lucide.ARROW_UP, tags = {"swap", "reorder"}},
	.Move_Line_Down = {id = "move_line_down", label = i18n.later("Move the line down"), group = i18n.later("Lines"), keys = {{.Down, {.Alt}}}, icon = lucide.ARROW_DOWN, tags = {"swap", "reorder"}},
	.Toggle_Comment = {id = "toggle_comment", label = i18n.later("Comment or uncomment"), group = i18n.later("Lines"), keys = {{.Slash, {.Ctrl}}}, icon = lucide.MESSAGE_SQUARE, tags = {"comment out", "remark"}},
	.Join_Lines     = {id = "join_lines", label = i18n.later("Join the lines"), group = i18n.later("Lines"), keys = {{.J, {.Ctrl}}}, icon = lucide.MERGE, tags = {"merge", "unwrap"}},
	.Line_Below     = {id = "line_below", label = i18n.later("A new line below"), group = i18n.later("Lines"), keys = {{.Return, {.Ctrl}}}, icon = lucide.CORNER_DOWN_LEFT, tags = {"insert", "open line"}},
	.Line_Above     = {id = "line_above", label = i18n.later("A new line above"), group = i18n.later("Lines"), keys = {{.Return, {.Ctrl, .Shift}}}, icon = lucide.CORNER_UP_LEFT, tags = {"insert", "open line"}},
	.Go_To_Bracket  = {id = "go_to_bracket", label = i18n.later("Go to the matching bracket"), group = i18n.later("Find"), keys = {{.M, {.Ctrl}}}, icon = lucide.BRACES, tags = {"parenthesis", "brace", "pair", "jump"}},
	.Upper_Case     = {id = "upper_case", label = i18n.later("Capital letters"), group = i18n.later("Lines"), keys = {{.U, {.Ctrl, .Shift}}}, icon = lucide.CASE_UPPER, tags = {"uppercase", "caps"}},
	.Lower_Case     = {id = "lower_case", label = i18n.later("Small letters"), group = i18n.later("Lines"), keys = {{.U, {.Ctrl}}}, icon = lucide.CASE_LOWER, tags = {"lowercase"}},
	.Sort_Lines     = {id = "sort_lines", label = i18n.later("Sort the lines"), group = i18n.later("Lines"), keys = {{.F9, {}}}, icon = lucide.ARROW_DOWN_A_Z, tags = {"order", "alphabetical"}},
	.Fold           = {id = "fold", label = i18n.later("Fold"), group = i18n.later("Folding"), keys = {{.Minus, {.Alt}}}, icon = lucide.CHEVRON_RIGHT, tags = {"collapse", "hide"}},
	.Unfold         = {id = "unfold", label = i18n.later("Unfold"), group = i18n.later("Folding"), keys = {{.Equal, {.Alt}}}, icon = lucide.CHEVRON_DOWN, tags = {"expand", "show"}},
	.Fold_All       = {id = "fold_all", label = i18n.later("Fold every block"), group = i18n.later("Folding"), keys = {{.Minus, {.Alt, .Shift}}}, icon = lucide.CHEVRONS_DOWN_UP, tags = {"collapse all", "outline"}},
	.Unfold_All     = {id = "unfold_all", label = i18n.later("Unfold everything"), group = i18n.later("Folding"), keys = {{.Equal, {.Alt, .Shift}}}, icon = lucide.CHEVRONS_UP_DOWN, tags = {"expand all"}},
	.Next_Change    = {id = "next_change", label = i18n.later("Next change"), group = i18n.later("Changes"), keys = {{.F7, {.Alt}}}, icon = lucide.ARROW_DOWN, tags = {"git", "diff", "hunk"}},
	.Previous_Change = {id = "previous_change", label = i18n.later("Previous change"), group = i18n.later("Changes"), keys = {{.F7, {.Alt, .Shift}}}, icon = lucide.ARROW_UP, tags = {"git", "diff", "hunk"}},
	.Show_Change    = {id = "show_change", label = i18n.later("Show what was there"), group = i18n.later("Changes"), keys = {{.F7, {.Ctrl, .Alt}}}, icon = lucide.GIT_COMPARE, tags = {"git", "diff", "preview", "before"}},
	.Files          = {id = "files", label = i18n.later("The folder's files"), group = i18n.later("View"), keys = {{.B, {.Ctrl}}}, icon = lucide.PANEL_LEFT, tags = {"tree", "sidebar", "explorer", "project"}, toggle = true, scope = .Window},
	.Wrap           = {id = "wrap", label = i18n.later("Wrap long lines"), group = i18n.later("View"), keys = {{.Z, {.Alt}}}, icon = lucide.TEXT_WRAP, tags = {"word wrap", "soft wrap"}, toggle = true, scope = .Window},
	.Minimap        = {id = "minimap", label = i18n.later("Minimap"), group = i18n.later("View"), icon = lucide.MAP, tags = {"overview"}, toggle = true, scope = .Window},
	.Whitespace     = {id = "whitespace", label = i18n.later("Show every space and tab"), group = i18n.later("View"), icon = lucide.PILCROW, tags = {"invisibles", "whitespace"}, toggle = true, scope = .Window},
	.Markdown_Preview      = {id = "markdown_preview", label = i18n.later("Markdown preview"), group = i18n.later("View"), keys = {{.V, {.Ctrl, .Shift}}}, icon = lucide.EYE, tags = {"markdown", "render", "preview", "read"}, toggle = true, scope = .Window},
	.Markdown_Side_By_Side = {id = "markdown_side_by_side", label = i18n.later("Markdown preview beside text"), group = i18n.later("View"), keys = {{.V, {.Ctrl, .Alt}}}, icon = lucide.COLUMNS_2, tags = {"markdown", "split", "side by side", "live preview"}, toggle = true, scope = .Window},
	.Split_Right    = {id = "split_right", label = i18n.later("Move the tab to the right"), group = i18n.later("View"), keys = {{.Right, {.Ctrl, .Alt, .Shift}}}, icon = lucide.COLUMNS_2, tags = {"split", "side by side", "pane"}, scope = .Window},
	.Split_Left     = {id = "split_left", label = i18n.later("Move the tab to the left"), group = i18n.later("View"), keys = {{.Left, {.Ctrl, .Alt, .Shift}}}, icon = lucide.COLUMNS_2, tags = {"split", "side by side", "pane"}, scope = .Window},
	.Language       = {id = "language", label = i18n.later("Language of the file…"), group = i18n.later("Document"), icon = lucide.CODE, tags = {"syntax", "mode", "highlighting"}, scope = .Window},
	.Encoding       = {id = "encoding", label = i18n.later("Encoding…"), group = i18n.later("Document"), icon = lucide.BINARY, tags = {"utf-8", "utf-16", "latin-1", "bom", "charset"}, scope = .Window},
	.Line_Ending    = {id = "line_ending", label = i18n.later("Line ending…"), group = i18n.later("Document"), icon = lucide.CORNER_DOWN_LEFT, tags = {"crlf", "lf", "eol", "newline"}, scope = .Window},
	.Indentation    = {id = "indentation", label = i18n.later("Indentation…"), group = i18n.later("Document"), icon = lucide.INDENT_INCREASE, tags = {"tabs", "spaces", "convert"}, scope = .Window},
	.Reveal         = {id = "reveal", label = i18n.later("Show in folder"), group = i18n.later("Document"), icon = lucide.FOLDER_SEARCH, tags = {"file manager", "explorer", "where"}, scope = .Window},
	.Copy_Path      = {id = "copy_path", label = i18n.later("Copy the path"), group = i18n.later("Document"), keys = {{.C, {.Ctrl, .Alt}}}, icon = lucide.LINK, tags = {"clipboard", "file name", "location"}, scope = .Window},
	.Open_With      = {id = "open_with", label = i18n.later("Open with another application…"), group = i18n.later("Document"), icon = lucide.APP_WINDOW, tags = {"system's application", "external", "default app"}, scope = .Window},
	.Settings       = {id = "settings", label = i18n.later("Settings"), group = i18n.later("Plume"), keys = {{.Comma, {.Ctrl}}}, icon = lucide.SETTINGS, tags = {"preferences", "options", "configure"}, scope = .Window},
	.Shortcuts      = {id = "shortcuts", label = i18n.later("Keyboard shortcuts"), group = i18n.later("Plume"), keys = {{.F1, {}}}, icon = lucide.KEYBOARD, tags = {"help", "keys", "hotkeys"}, scope = .Window},
	.New_Window     = {id = "app_new_window", label = i18n.later("New window"), group = i18n.later("Window"), keys = {{.N, {.Ctrl, .Shift}}}, icon = lucide.APP_WINDOW, tags = {"another window", "open"}, scope = .Window},
	.Minimize       = {id = "app_minimize", label = i18n.later("Minimize window"), group = i18n.later("Window"), keys = {{.F9, {.Alt}}}, icon = lucide.ARROW_DOWN, tags = {"hide", "iconify", "taskbar"}, scope = .Window},
	.Maximize       = {id = "app_maximize", label = i18n.later("Maximize window"), group = i18n.later("Window"), keys = {{.F10, {.Alt}}}, icon = lucide.MONITOR, tags = {"restore", "whole screen", "zoom window"}, scope = .Window},
	.Full_Screen    = {id = "app_full_screen", label = i18n.later("Full screen"), group = i18n.later("Window"), keys = {{.F11, {}}}, icon = lucide.FILM, tags = {"fullscreen", "kiosk", "whole screen"}, scope = .Window},
	.Check_Updates  = {id = "app_update_check", label = i18n.later("Check for updates"), group = i18n.later("Plume"), keys = {{.U, {.Ctrl, .Alt}}}, icon = lucide.DOWNLOAD, tags = {"upgrade", "new version", "release"}, scope = .Window},
	.Update_Install = {id = "app_update_install", label = i18n.later("Install the update"), group = i18n.later("Plume"), keys = {{.U, {.Ctrl, .Shift, .Alt}}}, icon = lucide.HARD_DRIVE_DOWNLOAD, tags = {"upgrade", "download", "new version"}, scope = .Window},
	.Update_Restart = {id = "app_update_restart", label = i18n.later("Restart to update"), group = i18n.later("Plume"), keys = {{.Q, {.Ctrl, .Shift, .Alt}}}, icon = lucide.FILE_DOWN, tags = {"relaunch", "upgrade", "new version"}, scope = .Window},
	.About          = {id = "app_about", label = i18n.later("About Plume"), group = i18n.later("Plume"), keys = {{.F1, {.Shift}}}, icon = lucide.LIGHTBULB, tags = {"version", "credits", "info"}, scope = .Window},
	.Website        = {id = "app_website", label = i18n.later("Open the website"), group = i18n.later("Plume"), keys = {{.F1, {.Ctrl}}}, icon = lucide.GLOBE, tags = {"site", "home page", "web"}, scope = .Window},
	.Report         = {id = "app_report", label = i18n.later("Report a problem"), group = i18n.later("Plume"), keys = {{.F1, {.Ctrl, .Shift}}}, icon = lucide.BUG, tags = {"bug", "issue", "feedback", "help"}, scope = .Window},
	.Changelog      = {id = "app_changelog", label = i18n.later("Release notes"), group = i18n.later("Plume"), keys = {{.F2, {.Shift}}}, icon = lucide.SCROLL_TEXT, tags = {"changelog", "what is new", "changes", "releases"}, scope = .Window},
	.Settings_Folder = {id = "app_settings_folder", label = i18n.later("Open settings folder"), group = i18n.later("Plume"), keys = {{.Comma, {.Ctrl, .Shift}}}, icon = lucide.WRENCH, tags = {"configuration", "config", "preferences file"}, scope = .Window},
	.Version_Copy   = {id = "app_version_copy", label = i18n.later("Copy the version"), group = i18n.later("Plume"), keys = {{.V, {.Ctrl, .Shift, .Alt}}}, icon = lucide.CODE, tags = {"about", "number", "clipboard"}, scope = .Window},
	.Theme_Next     = {id = "app_theme_next", label = i18n.later("Next theme"), group = i18n.later("Appearance"), keys = {{.Period, {.Ctrl, .Shift, .Alt}}}, icon = lucide.PALETTE, tags = {"color", "colour", "dark", "light", "look"}, scope = .Window},
	.Theme_Previous = {id = "app_theme_previous", label = i18n.later("Previous theme"), group = i18n.later("Appearance"), keys = {{.Comma, {.Ctrl, .Shift, .Alt}}}, icon = lucide.PALETTE, tags = {"color", "colour", "dark", "light", "look"}, scope = .Window},
	// (Ctrl+Alt+Shift+D is the toolkit's debug window; compact rows uses R across the suite)
	.Density        = {id = "app_density", label = i18n.later("Compact rows"), group = i18n.later("Appearance"), keys = {{.R, {.Ctrl, .Shift, .Alt}}}, icon = lucide.MENU, tags = {"density", "comfortable", "spacing"}, scope = .Window},
	.Animations     = {id = "app_animations", label = i18n.later("Animations"), group = i18n.later("Appearance"), keys = {{.A, {.Ctrl, .Shift, .Alt}}}, icon = lucide.PLAY, tags = {"motion", "transitions", "on or off"}, scope = .Window},
	.Text_Bigger    = {id = "app_text_bigger", label = i18n.later("Larger text"), group = i18n.later("Appearance"), keys = {{.Equal, {.Ctrl, .Alt}}}, icon = lucide.TYPE, tags = {"font size", "bigger", "interface", "scale"}, scope = .Window},
	.Text_Smaller   = {id = "app_text_smaller", label = i18n.later("Smaller text"), group = i18n.later("Appearance"), keys = {{.Minus, {.Ctrl, .Alt}}}, icon = lucide.TYPE, tags = {"font size", "interface", "scale"}, scope = .Window},
	// (not Ctrl+0, the suite's key: here Ctrl+0 is the editors' zoom back to the text's size, the zoom zone's own key)
	.Text_Reset     = {id = "app_text_reset", label = i18n.later("Default text size"), group = i18n.later("Appearance"), keys = {{.N0, {.Ctrl, .Alt}}}, icon = lucide.TYPE, tags = {"font size", "reset", "interface", "scale"}, scope = .Window},
	.Restart        = {id = "app_restart", label = i18n.later("Restart Plume"), group = i18n.later("Plume"), keys = {{.Q, {.Ctrl, .Shift}}}, icon = lucide.ZAP, tags = {"relaunch", "reload", "reboot", "start again"}, scope = .Window},
	.Quit           = {id = "app_quit", label = i18n.later("Quit Plume"), group = i18n.later("Plume"), keys = {{.Q, {.Ctrl}}}, icon = lucide.POWER, tags = {"exit", "close", "leave"}, scope = .Window},
}

// Whether the act can be done now.
action_enabled :: proc(app: ^App, a: Action) -> bool {
	d := current_doc(app)
	doc := d != nil && d.version != nil && !app.settings_open
	edit := doc && doc_writable(d)
	named := d != nil && d.path != ""
	#partial switch a {
	case .Undo:            return edit && len(d.undo) > 0
	case .Redo:            return edit && len(d.redo) > 0
	case .Save, .Save_As:  return doc && d.state == .Ready
	case .Save_All:        return len(app.docs) > 0
	case .Reload:          return named
	case .Close_Tab:       return d != nil
	case .Find, .Replace, .Find_Next, .Find_Previous, .Go_To_Line, .Go_To_Bracket, .Fold, .Unfold, .Fold_All, .Unfold_All,
	     .Select_Next, .Select_All_Matches, .Split_Lines, .Select_Line, .Language:
		return doc
	case .Delete_Line, .Duplicate_Line, .Move_Line_Up, .Move_Line_Down, .Toggle_Comment, .Join_Lines, .Line_Below,
	     .Line_Above, .Upper_Case, .Lower_Case, .Sort_Lines, .Encoding, .Line_Ending, .Indentation:
		return edit
	case .Next_Change, .Previous_Change, .Show_Change:
		return doc && len(d.marks.runs) > 0
	case .Markdown_Preview, .Markdown_Side_By_Side:
		return doc && doc_is_markdown(d)
	case .Find_In_Files:   return app.folder != "" || named
	case .Reveal, .Copy_Path, .Open_With: return named
	case .Recent:          return len(app.memory.recent) > 0
	case .Next_Place, .Previous_Place: return len(app.shells.places) > 0
	case .Reopen_Tab:      return len(app.closed) > 0
	case .Check_Updates:   return has_updater(app)
	case .Update_Install:  return update_available(app)
	case .Update_Restart:  return update_installed(app)
	}
	return true
}

// Whether a switch of the table is on.
action_on :: proc(app: ^App, a: Action) -> bool {
	#partial switch a {
	case .Files:      return files_shown(app)
	case .Wrap:       return app.settings.editor.wrap != .Off
	case .Minimap:    return app.settings.editor.minimap
	case .Whitespace: return app.settings.editor.whitespace == .All
	case .Markdown_Preview:      d := current_doc(app); return d != nil && d.preview.mode == .Preview
	case .Markdown_Side_By_Side: d := current_doc(app); return d != nil && d.preview.mode == .Side_By_Side
	}
	return false
}

action_run :: proc(app: ^App, a: Action) {
	if !action_enabled(app, a) { return }
	d := current_doc(app)
	switch a {
	case .New:            doc_untitled(app); focus_editor(app)
	case .Open:           open_dialog(app)
	case .Open_Folder:    folder_dialog(app)
	case .Recent:         palette_open_on(app, .Paths)
	case .Go_To_File:     palette_open_on(app, .Paths)
	case .Run_Recipe:     palette_open_on(app, .Commands)
	case .Rerun_Recipe:   recipe_rerun(app)
	case .Terminal:       terminal_toggle(app)
	case .Reopen_Tab:     reopen_tab(app)
	case .Next_Place:     place_step(app, false)
	case .Previous_Place: place_step(app, true)
	case .Save:           save_doc(app, d, false)
	case .Save_As:        save_doc(app, d, true)
	case .Save_All:       for x in app.docs { if doc_edited(x) && x.state == .Ready { save_doc(app, x, false) } }
	case .Reload:         reload_doc(app, d)
	case .Close_Tab:      close_tab(app, d)
	case .Undo:           if doc_undo(d) { after_command(app, d) }
	case .Redo:           if doc_redo(d) { after_command(app, d) }
	case .Find:           find_open(app, false)
	case .Replace:        find_open(app, true)
	case .Find_Next:      find_step(app, 1)
	case .Find_Previous:  find_step(app, -1)
	case .Find_In_Files:  search_open(app)
	case .Go_To_Line:     palette_open_on(app, .Go_To)
	case .Select_Next:    select_next(app, d)
	case .Select_All_Matches: select_all_matches(app, d)
	case .Split_Lines:    split_lines(app, d)
	case .Select_Line:    select_line(app, d)
	case .Delete_Line:    delete_lines(app, d)
	case .Duplicate_Line: duplicate(app, d)
	case .Move_Line_Up:   move_lines(app, d, -1)
	case .Move_Line_Down: move_lines(app, d, 1)
	case .Toggle_Comment: toggle_comment(app, d)
	case .Join_Lines:     join_lines(app, d)
	case .Line_Below:     open_line(app, d, false)
	case .Line_Above:     open_line(app, d, true)
	case .Go_To_Bracket:  go_to_bracket(app, d)
	case .Upper_Case:     change_case(app, d, true)
	case .Lower_Case:     change_case(app, d, false)
	case .Sort_Lines:     sort_lines(app, d)
	case .Fold:           fold_here(app, d, true)
	case .Unfold:         fold_here(app, d, false)
	case .Fold_All:       fold_all(app, d)
	case .Unfold_All:     folds_clear(d)
	case .Next_Change:    change_step(app, d, 1)
	case .Previous_Change: change_step(app, d, -1)
	case .Show_Change:    git_preview_open(app, d, doc_primary(d).head.line)
	case .Files:          files_toggle(app)
	case .Wrap:           pref_set_string(app, "editor.wrap", app.settings.editor.wrap == .Off ? "window" : "off")
	case .Minimap:        pref_set_string(app, "editor.minimap", app.settings.editor.minimap ? "false" : "true")
	case .Whitespace:     pref_set_string(app, "editor.whitespace", app.settings.editor.whitespace == .All ? "selection" : "all")
	case .Markdown_Preview:      markdown_preview_toggle(app, d)
	case .Markdown_Side_By_Side: markdown_preview_toggle_split(app, d)
	case .Split_Right:    split_move(app, d, .Right)
	case .Split_Left:     split_move(app, d, .Left)
	case .Language:       picker_open(app, LANGUAGE_MENU, app.status_lang_key)
	case .Encoding:       picker_open(app, ENCODING_MENU, app.status_enc_key)
	case .Line_Ending:    picker_open(app, LINE_ENDING_MENU, app.status_eol_key)
	case .Indentation:    picker_open(app, INDENTATION_MENU, app.status_indent_key)
	case .Reveal:         act_reveal(app)
	case .Copy_Path:      act_copy_path(app)
	case .Open_With:      act_open_with(app)
	case .Settings:       settings_toggle(app)
	case .Shortcuts:      ui.shortcuts_sheet_open(&app.sheet, slice.enumerated_array(&ACTIONS), i18n.tr("Plume's keys"))
	case .New_Window:     act_new_window(app)
	case .Minimize:       act_minimize(app)
	case .Maximize:       act_maximize(app)
	case .Full_Screen:    act_full_screen(app)
	case .Check_Updates:  act_update_check(app)
	case .Update_Install: act_update_install(app)
	case .Update_Restart: quit_asked(app, restart = true)
	case .About:          act_about(app)
	case .Website:        act_website(app)
	case .Report:         act_report(app)
	case .Changelog:      act_changelog(app)
	case .Settings_Folder: act_settings_folder(app)
	case .Version_Copy:   act_version_copy(app)
	case .Theme_Next:     act_theme_next(app)
	case .Theme_Previous: act_theme_previous(app)
	case .Density:        act_density(app)
	case .Animations:     act_animations(app)
	case .Text_Bigger:    act_text_bigger(app)
	case .Text_Smaller:   act_text_smaller(app)
	case .Text_Reset:     act_text_reset(app)
	case .Restart:        quit_asked(app, restart = true)
	case .Quit:           quit_asked(app)
	}
}

// What follows an edit made by a command: the view brings the caret in, the session and the rest follow.
after_command :: proc(app: ^App, d: ^Doc) {
	app.follow_caret = true
	d.view.blink_from = ui.now_ms()
	doc_changed(app, d)
}

// The keys of the window's actions (scope .Window): before anything else reads a key. The palette's first.
window_keys :: proc(app: ^App) {
	if palette_keys(app) { return }
	for a in Action {
		if ACTIONS[a].scope != .Window { continue }
		if ui.command_pressed(ACTIONS[a], !action_enabled(app, a)) { action_run(app, a); return }
	}
}

// The keys of the document's actions, while its text has the keyboard.
actions_keys :: proc(app: ^App) {
	for a in Action {
		if ACTIONS[a].scope == .Window { continue }
		if ui.command_pressed(ACTIONS[a], !action_enabled(app, a)) { action_run(app, a); return }
	}
}

// (package arrays: the dialog reads them on another thread, after the build that asked)
@(rodata) ALL_PATTERNS := [?]string{"*"}
TEXT_FILTERS := [?]platform.File_Filter{{name = "All files", patterns = ALL_PATTERNS[:]}}

open_dialog :: proc(app: ^App) {
	start := ""
	if d := current_doc(app); d != nil && d.path != "" { start = filepath.dir(d.path) } else { start = app.folder }
	ui.file_dialog(&app.main.state, .Open, {owner = app.main.win, title = i18n.tr("Open a file"), filters = TEXT_FILTERS[:], all_files = true, multiple = true, start_dir = start, remember_id = "open"}, open_chosen, app)
}

@(private = "file")
open_chosen :: proc(r: platform.Dialog_Result, user: rawptr) {
	if r.status != .Chosen { return }
	app := (^App)(user)
	for p in r.paths { open_request(app, {path = p}) }
}

folder_dialog :: proc(app: ^App) {
	ui.file_dialog(&app.main.state, .Folder, {owner = app.main.win, title = i18n.tr("Open a folder"), start_dir = app.folder, remember_id = "folder"}, folder_chosen, app)
}

@(private = "file")
folder_chosen :: proc(r: platform.Dialog_Result, user: rawptr) {
	if r.status != .Chosen || len(r.paths) == 0 { return }
	folder_set((^App)(user), r.paths[0])
}

// Save: a file with a name is written; one without asks for its name. "as": always asks.
save_doc :: proc(app: ^App, d: ^Doc, as: bool) {
	if d == nil { return }
	if d.path != "" && !as {
		if d.disk_changed {
			app.after_doc = d.id
			ui.confirm_open("overwrite", {title = i18n.tr("The file changed on the disk"), note = i18n.tr("Another program wrote it since it was opened. Saving writes over its changes."), act = i18n.tr("Write over it")})
			return
		}
		save_ask(app, d, d.path)
		return
	}
	start := d.path != "" ? filepath.dir(d.path) : app.folder
	name := d.path != "" ? filepath.base(d.path) : "untitled.txt"
	app.after_doc = d.id
	ui.file_dialog(&app.main.state, .Save, {owner = app.main.win, title = i18n.tr("Save as"), filters = TEXT_FILTERS[:], start_dir = start, suggested_name = name, overwrite_prompt = true, remember_id = "save"}, save_chosen, app)
}

@(private = "file")
save_chosen :: proc(r: platform.Dialog_Result, user: rawptr) {
	app := (^App)(user)
	d := doc_by_id(app, app.after_doc)
	if r.status != .Chosen || len(r.paths) == 0 || d == nil { app.after_save = .None; return }
	save_ask(app, d, r.paths[0])
}

// The file read again: its edits lost (asked first when it holds some).
reload_doc :: proc(app: ^App, d: ^Doc) {
	if doc_edited(d) {
		app.after_doc = d.id
		ui.confirm_open("reload", {title = i18n.tr("Read the file again?"), note = i18n.tr("The edits made since the last save are lost."), act = i18n.tr("Read it again")})
		return
	}
	load_ask(app, d)
}

// A tab closed; with edits, the person chooses first: save, leave them, or keep the tab.
close_tab :: proc(app: ^App, d: ^Doc) {
	if d == nil { return }
	if doc_edited(d) {
		app.closing = d.id
		ui.confirm_open("close", {title = i18n.tr("Save the changes?"), note = i18n.tr("The tab holds edits that are not saved. Leave them and they are lost."), act = i18n.tr("Leave them")})
		return
	}
	doc_remove(app, d)
}

// Quit (or restart): unsaved edits are kept by the session when it is on (they come back at the next start); with it
// off, the person is asked.
quit_asked :: proc(app: ^App, restart := false) {
	app.restart_asked = restart
	edited := false
	for d in app.docs { if doc_edited(d) { edited = true } }
	if edited && !app.settings.restore {
		ui.confirm_open("quit", {title = i18n.tr("Quit with unsaved changes?"), note = i18n.tr("Some tabs hold edits that are not saved. Leave them and they are lost."), act = i18n.tr("Leave them")})
		return
	}
	quit_now(app)
}

quit_now :: proc(app: ^App) {
	if app.restart_asked { app_restart(app) } else { app.quit = true }
}

after_save_continue :: proc(app: ^App) {
	switch app.after_save {
	case .None:
	case .Close:
		if d := doc_by_id(app, app.after_doc); d != nil && !doc_edited(d) { doc_remove(app, d) }
	case .Quit:
		quit_now(app)
	}
	app.after_save = .None
}

// The answers of the confirmations, at each build.
confirms_follow :: proc(app: ^App) {
	switch ui.confirm_answer("close") {
	case .Confirmed: if d := doc_by_id(app, app.closing); d != nil { doc_remove(app, d) }; app.closing = 0
	case .Cancelled: app.closing = 0
	case .None:
	}
	switch ui.confirm_answer("quit") {
	case .Confirmed: quit_now(app)
	case .Cancelled, .None:
	}
	switch ui.confirm_answer("reload") {
	case .Confirmed: if d := doc_by_id(app, app.after_doc); d != nil { load_ask(app, d) }
	case .Cancelled, .None:
	}
	switch ui.confirm_answer("overwrite") {
	case .Confirmed: if d := doc_by_id(app, app.after_doc); d != nil { d.disk_changed = false; save_ask(app, d, d.path, over = true) }
	case .Cancelled, .None:
	}
}

// A preference set as the settings page sets it: the user's layer, which the writer saves.
pref_set_string :: proc(app: ^App, name, value: string) {
	context.allocator = runtime.heap_allocator()
	_ = config_set(app, name, value)
	settings_reread(app)
}

// The palette is the toolkit's: its commands source lists the actions, prefs_page's settings source the settings (':').
Palette_State :: struct {
	disabled: [Action]bool,
	version:  u64,
	made_for: Palette_Key,
	made:     bool,
	settings: prefs_page.Palette_Settings,
	sources:  Palette_Sources,
}

Palette_Key :: struct {
	current:  u32,
	revision: u64,
	settings: bool,
	docs:     int,
	recent:   u64,
	marks:    int,
	markdown: bool,
	preview:  Preview_Mode,
	updates:  [3]bool,
}

palette_init :: proc(app: ^App) {
	if !app.headless { ui.palette_memory_open(&app.palette, &app.main.state, state_path("palette_choices.txt")) }
	open :: proc(user: rawptr) { settings_open((^App)(user)) }
	options :: proc(user: rawptr) -> prefs_page.Page_Options { return settings_options((^App)(user)) }
	prefs_page.palette_settings_add(&app.palette, &app.palette_state.settings, &app.prefs, &app.settings_page, options, open, app)
	palette_sources_add(app)
}

@(private = "file")
palette_give :: proc(app: ^App) {
	ps := &app.palette_state
	d := current_doc(app)
	key := Palette_Key{
		app.current, d != nil ? d.revision : 0, app.settings_open, len(app.docs), app.memory.version, d != nil ? len(d.marks.runs) : 0,
		doc_is_markdown(d), d != nil ? d.preview.mode : .Off,
		{has_updater(app), update_available(app), update_installed(app)},
	}
	if !ps.made || key != ps.made_for {
		for a in Action { ps.disabled[a] = !action_enabled(app, a) }
		ps.made_for, ps.made = key, true
		ps.version += 1
	}
	ui.palette_commands(&app.palette, slice.enumerated_array(&ACTIONS), slice.enumerated_array(&ps.disabled), {version = ps.version})
}

palette_keys :: proc(app: ^App) -> bool {
	if !ui.palette_keys(&app.palette) { return false }
	palette_give(app)
	return true
}

// The palette's choice, the confirmations' answers: at each build.
actions_build :: proc(app: ^App) {
	if c, ok := ui.palette_chosen(&app.palette); ok {
		if i, is := ui.palette_chosen_command(&app.palette, c); is && i >= 0 && i < len(Action) { action_run(app, Action(i)) }
		if files := &app.palette_state.sources.files; c.source == &files.source { go_to_file_chosen(app, c.id) }
	}
	go_to_peek_follow(app)
	confirms_follow(app)
	if ui.palette_is_open(&app.palette) { palette_give(app) }
}

_ :: text
