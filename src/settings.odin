package plume

// The preferences: one registry (gt:config). The user's file is $XDG_CONFIG_HOME/FromentSoftware/Plume/prefs;
// "--pref name=value" overrides it for one run. The look, the text, the scrolling (smooth or not), the input, the delays,
// the rendering, the keys, the updates and the messages are the toolkit's standard settings
// (prefs_page.standard_register); the editor's and the files' are plume's, after them. Each one here has its line in
// docs/configuration.md (settings_test.odin checks it). They are read once, at the start, then at each change.

import "core:strconv"
import "core:strings"
import config "gt:config"
import i18n "gt:i18n"
import "gt:platform"
import prefs_page "gt:prefs_page"
import "gt:ui"

Wrap_Mode       :: enum u8 { Off, Window, Column }
Numbers_Mode    :: enum u8 { Absolute, Relative, Off }
Whitespace_Mode :: enum u8 { Off, Selection, Trailing, All }
Cursor_Style    :: enum u8 { Line, Block, Underline }
Autosave_Mode   :: enum u8 { Off, Focus, Delay }

@(rodata) WRAP_CHOICES       := [?]string{"off", "window", "column"}
@(rodata) NUMBERS_CHOICES    := [?]string{"absolute", "relative", "off"}
@(rodata) WHITESPACE_CHOICES := [?]string{"off", "selection", "trailing", "all"}
@(rodata) CURSOR_CHOICES     := [?]string{"line", "block", "underline"}
@(rodata) AUTOSAVE_CHOICES   := [?]string{"off", "focus", "delay"}

FONT_SIZE_PREF   :: "editor.font_size"
SCHEME_PREF      :: "editor.scheme"
RESTORE_PREF     :: "general.restore_session"

// plume's identity in the standard settings: its theme and its name; the rest is the toolkit's.
@(private = "file")
standard_defaults :: proc() -> prefs_page.Standard_Defaults {
	d := prefs_page.STANDARD_DEFAULTS
	d.theme, d.app_name = "Plume", APP_TITLE
	return d
}

// Registered in English before the language is known: the settings page translates them where it shows them.
PREF_DEFS := [?]config.Def{
	{name = RESTORE_PREF, title = i18n.later("Restore the last session"), description = i18n.later("With no file given, Plume opens the tabs of the last session again, their unsaved text kept, the shown tab first."), kind = .Bool, default = {b = true}, tags = {"tabs", "start", "reopen", "session", "unsaved"}},
	{name = FONT_SIZE_PREF, title = i18n.later("Text size"), description = i18n.later("The size of the text in the editor. Ctrl+wheel and Ctrl+= zoom one window's editors on top of it."), kind = .Float, default = {f = 14}, min = 6, max = 72, bounded = true, tags = {"font", "zoom", "bigger", "smaller"}},
	{name = "editor.line_height", title = i18n.later("Line height"), description = i18n.later("The height of a line, as a multiple of the text's size."), kind = .Float, default = {f = 1.45}, min = 1, max = 3, bounded = true, value_kind = .Factor, unit = .Times, tags = {"spacing", "leading"}},
	{name = SCHEME_PREF, title = i18n.later("Colour scheme"), description = i18n.later("The colours of the code. Theme: the colours of the window's theme. Each scheme has a dark and a light version, which follow the theme's."), kind = .String, default = {s = "plume"}, choices = SCHEME_IDS[:], choice_labels = SCHEME_LABELS[:], tags = {"colours", "syntax", "highlighting", "dark", "light"}},
	{name = "editor.tab_width", title = i18n.later("Tab width"), description = i18n.later("How many columns a tab takes, and an indentation step."), kind = .Int, default = {i = 4}, min = 1, max = 16, bounded = true, tags = {"indent", "tab size"}},
	{name = "editor.insert_spaces", title = i18n.later("Indent with spaces"), description = i18n.later("Tab puts spaces. Off: a tab character. A file that is opened keeps its own indentation when it has one."), kind = .Bool, default = {b = true}, tags = {"tabs", "indent", "soft tabs"}},
	{name = "editor.detect_indent", title = i18n.later("Follow the file's indentation"), description = i18n.later("A file indented with tabs, or with a number of spaces, is indented that way."), kind = .Bool, default = {b = true}, tags = {"tabs", "spaces", "indent"}},
	{name = "editor.whitespace", title = i18n.later("Show whitespace"), description = i18n.later("Spaces as dots and tabs as arrows: never, in the selection, at the end of lines, or everywhere."), kind = .String, default = {s = "selection"}, choices = WHITESPACE_CHOICES[:], tags = {"invisibles", "spaces", "tabs", "trailing"}},
	{name = "editor.indent_guides", title = i18n.later("Indent guides"), description = i18n.later("A thin line at each step of a line's indentation."), kind = .Bool, default = {b = true}, tags = {"indentation", "lines"}},
	{name = "editor.rulers", title = i18n.later("Rulers"), description = i18n.later("Vertical lines at these columns, separated by commas (80,120). Empty: none."), kind = .String, default = {s = ""}, tags = {"column", "margin", "line length"}},
	{name = "editor.wrap", title = i18n.later("Wrap long lines"), description = i18n.later("Off: a long line goes on to the right. Window: it wraps at the view's edge. Column: at the wrap column."), kind = .String, default = {s = "off"}, choices = WRAP_CHOICES[:], tags = {"word wrap", "soft wrap", "lines"}},
	{name = "editor.wrap_column", title = i18n.later("Wrap column"), description = i18n.later("Where lines wrap when Wrap long lines is Column."), kind = .Int, default = {i = 100}, min = 20, max = 1000, bounded = true, tags = {"word wrap", "width"}},
	{name = "editor.line_numbers", title = i18n.later("Line numbers"), description = i18n.later("Absolute, relative to the caret's line, or none."), kind = .String, default = {s = "absolute"}, choices = NUMBERS_CHOICES[:], tags = {"gutter", "relative"}},
	{name = "editor.current_line", title = i18n.later("Light the caret's line"), description = i18n.later("The line the caret is on has a background of its own."), kind = .Bool, default = {b = true}, tags = {"highlight", "current line"}},
	{name = "editor.brackets", title = i18n.later("Match brackets"), description = i18n.later("The bracket that pairs with the one at the caret is marked."), kind = .Bool, default = {b = true}, tags = {"parentheses", "braces", "pairs"}},
	{name = "editor.minimap", title = i18n.later("Minimap"), description = i18n.later("A small picture of the text beside the view; a click or a drag on it moves the view."), kind = .Bool, default = {b = false}, tags = {"overview", "map"}},
	{name = "editor.folding", title = i18n.later("Folding"), description = i18n.later("Markers in the margin fold and unfold the blocks of the text, by their indentation."), kind = .Bool, default = {b = true}, tags = {"fold", "collapse", "outline"}},
	{name = "editor.git_gutter", title = i18n.later("Changes in the margin"), description = i18n.later("In a git repository, the lines added, changed and removed since the last commit are marked in the margin. A click on a mark shows what was there."), kind = .Bool, default = {b = true}, tags = {"git", "diff", "changes", "version control"}},
	{name = "editor.cursor", title = i18n.later("Caret"), description = i18n.later("A line, a block or an underline."), kind = .String, default = {s = "line"}, choices = CURSOR_CHOICES[:], tags = {"cursor", "insertion point"}},
	{name = "editor.cursor_blink", title = i18n.later("Blinking caret"), description = i18n.later("The caret blinks while the window has the keyboard."), kind = .Bool, default = {b = true}, tags = {"cursor", "blink"}},
	{name = "editor.scroll_past_end", title = i18n.later("Scroll past the end"), description = i18n.later("The last line can come up to the top of the view."), kind = .Bool, default = {b = true}, tags = {"scrolling", "end"}},
	{name = "find.context_lines", title = i18n.later("Lines around a match"), description = i18n.later("In the results of a find in the folder's files, the lines shown before and after each match."), kind = .Int, default = {i = 2}, min = 0, max = 10, bounded = true, tags = {"find in files", "context", "search"}},
	{name = "files.autosave", title = i18n.later("Save by itself"), description = i18n.later("Off; when the window loses the keyboard; or a moment after the last edit. Only files that have a name are saved."), kind = .String, default = {s = "off"}, choices = AUTOSAVE_CHOICES[:], tags = {"auto save", "automatic"}},
	{name = "files.autosave_delay", title = i18n.later("Save delay"), description = i18n.later("How long after the last edit a file is saved, when Save by itself is Delay."), kind = .Int, default = {i = 1000}, min = 100, max = 60000, bounded = true, value_kind = .Duration, unit = .Millisecond, tags = {"auto save"}},
	{name = "files.trim_whitespace", title = i18n.later("Trim trailing whitespace"), description = i18n.later("Spaces and tabs at the end of lines are removed when a file is saved."), kind = .Bool, default = {b = false}, tags = {"spaces", "save", "clean"}},
	{name = "files.final_newline", title = i18n.later("End with a line break"), description = i18n.later("A saved file ends with a line break."), kind = .Bool, default = {b = false}, tags = {"newline", "eol", "save"}},
	{name = "window.width", title = i18n.later("Width"), description = i18n.later("The window's width at its first start, in logical pixels."), kind = .Int, default = {i = 1100}, min = 320, max = 6000, bounded = true, value_kind = .Length, unit = .Pixel, tags = {"size", "window"}},
	{name = "window.height", title = i18n.later("Height"), description = i18n.later("The window's height at its first start, in logical pixels."), kind = .Int, default = {i = 800}, min = 240, max = 6000, bounded = true, value_kind = .Length, unit = .Pixel, tags = {"size", "window"}},
}

// What the editor draws by, copied out of the registry (prefs_read): a frame reads these, never the registry.
Editor_Settings :: struct {
	font_size:       f32,
	line_height:     f32,
	scheme:          string,   // owned
	tab_width:       int,
	insert_spaces:   bool,
	detect_indent:   bool,
	whitespace:      Whitespace_Mode,
	indent_guides:   bool,
	rulers:          [dynamic]int,
	wrap:            Wrap_Mode,
	wrap_column:     int,
	numbers:         Numbers_Mode,
	current_line:    bool,
	brackets:        bool,
	minimap:         bool,
	folding:         bool,
	git_gutter:      bool,
	cursor:          Cursor_Style,
	cursor_blink:    bool,
	scroll_past_end: bool,
}

Settings :: struct {
	editor:          Editor_Settings,
	restore:         bool,
	autosave:        Autosave_Mode,
	autosave_ms:     int,
	trim_whitespace: bool,
	final_newline:   bool,
	look:            prefs_page.Appearance,
	size:            [2]int,
	system_title:    bool,
	messages:        ui.Announce_Mode,
	find_context:    int,      // the lines around a match in the find's results
}

prefs_file :: proc(allocator := context.temp_allocator) -> string {
	return strings.concatenate({platform.user_dir(.Config, APP_FOLDER, context.temp_allocator), "/prefs"}, allocator)
}

// The user's own themes, beside the preferences (prefs_page.Themes_File).
themes_file :: proc(allocator := context.temp_allocator) -> string {
	return strings.concatenate({platform.user_dir(.Config, APP_FOLDER, context.temp_allocator), "/themes.txt"}, allocator)
}

state_path :: proc(name: string, allocator := context.temp_allocator) -> string {
	return strings.concatenate({platform.user_dir(.State, APP_FOLDER, context.temp_allocator), "/", name}, allocator)
}

// The registry, the user's file read in unless "read_file" is false (the tests), then the arguments' --pref. Returns
// what was wrong.
prefs_open :: proc(p: ^config.Prefs, args: []string, read_file := true, descriptions := context.allocator) -> (problems: [dynamic]string) {
	p^ = config.prefs_make()
	prefs_page.standard_register(p, prefs_page.STANDARD_ALL, standard_defaults(), descriptions)
	config.register(p, PREF_DEFS[:])
	prefs_page.changelog_register(p)   // (the version last started: What's new after an update)
	file_problems: [dynamic]string
	if read_file { _, file_problems = config.load_file(p, prefs_file(), .User) }
	_, problems = config.apply_args(p, args, context.temp_allocator)
	append(&problems, ..file_problems[:])
	return
}

prefs_read :: proc(p: ^config.Prefs, allocator := context.allocator) -> (s: Settings) {
	e := &s.editor
	e.font_size = f32(config.float_of(p, FONT_SIZE_PREF))
	e.line_height = f32(config.float_of(p, "editor.line_height"))
	e.scheme = strings.clone(config.string_of(p, SCHEME_PREF), allocator)
	e.tab_width = int(config.int_of(p, "editor.tab_width"))
	e.insert_spaces = config.bool_of(p, "editor.insert_spaces")
	e.detect_indent = config.bool_of(p, "editor.detect_indent")
	e.whitespace = Whitespace_Mode(choice_index(config.string_of(p, "editor.whitespace"), WHITESPACE_CHOICES[:]))
	e.indent_guides = config.bool_of(p, "editor.indent_guides")
	e.rulers = make([dynamic]int, allocator)
	for part in strings.split(config.string_of(p, "editor.rulers"), ",", context.temp_allocator) {
		if n, ok := strconv.parse_int(strings.trim_space(part)); ok && n > 0 { append(&e.rulers, n) }
	}
	e.wrap = Wrap_Mode(choice_index(config.string_of(p, "editor.wrap"), WRAP_CHOICES[:]))
	e.wrap_column = int(config.int_of(p, "editor.wrap_column"))
	e.numbers = Numbers_Mode(choice_index(config.string_of(p, "editor.line_numbers"), NUMBERS_CHOICES[:]))
	e.current_line = config.bool_of(p, "editor.current_line")
	e.brackets = config.bool_of(p, "editor.brackets")
	e.minimap = config.bool_of(p, "editor.minimap")
	e.folding = config.bool_of(p, "editor.folding")
	e.git_gutter = config.bool_of(p, "editor.git_gutter")
	e.cursor = Cursor_Style(choice_index(config.string_of(p, "editor.cursor"), CURSOR_CHOICES[:]))
	e.cursor_blink = config.bool_of(p, "editor.cursor_blink")
	e.scroll_past_end = config.bool_of(p, "editor.scroll_past_end")
	s.restore = config.bool_of(p, RESTORE_PREF)
	s.autosave = Autosave_Mode(choice_index(config.string_of(p, "files.autosave"), AUTOSAVE_CHOICES[:]))
	s.autosave_ms = int(config.int_of(p, "files.autosave_delay"))
	s.find_context = int(config.int_of(p, "find.context_lines"))
	s.trim_whitespace = config.bool_of(p, "files.trim_whitespace")
	s.final_newline = config.bool_of(p, "files.final_newline")
	s.look = prefs_page.appearance_read(p, allocator)
	s.system_title = config.bool_of(p, prefs_page.SYSTEM_TITLE_PREF)
	s.size = {int(config.int_of(p, "window.width")), int(config.int_of(p, "window.height"))}
	s.messages = prefs_page.announce_mode(p)
	return
}

@(private = "file")
choice_index :: proc(v: string, choices: []string) -> int {
	for c, i in choices { if c == v { return i } }
	return 0
}

settings_free :: proc(s: ^Settings, allocator := context.allocator) {
	prefs_page.appearance_destroy(&s.look, allocator)
	delete(s.editor.scheme, allocator)
	delete(s.editor.rulers)
	s^ = {}
}
