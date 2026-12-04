package plume

// The program's state: the window, its settings, the documents, the panels, the workers. Everything here belongs to the
// interface's thread; the workers' answers arrive through ui.post. Reading the preferences and the themes file at the
// start is the one exception to "no file on this thread": they size and style the window before it is shown. The file
// asked on the command line and the session are read by workers from the start, while the window opens
// (src/md/features/opening.md).

import "base:runtime"
import "core:fmt"
import "core:log"
import "core:path/filepath"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:time"
import config "gt:config"
import crash_bar "gt:crash_bar"
import "gt:devtools"
import "gt:font"
import host "gt:host"
import i18n "gt:i18n"
import "gt:platform"
import prefs_page "gt:prefs_page"
import process "gt:process"
import "gt:render"
import setup "gt:setup"
import tasks "gt:tasks"
import "gt:ui"
import text "text"

// plume's own texts in each language it speaks besides English (the toolkit's are the toolkit's).
PROGRAM_CATALOGUES :: []i18n.Catalog{{"fr", #load("../i18n/fr.txt", string)}}
CHANGELOG :: #load("../CHANGELOG.md", string)

tr :: i18n.tr

// The opening's budget: from the program's start to the first frame that drew a file's text, for a file of a usual
// length, a release build (src/md/features/opening.md).
OPENING_BUDGET_MS :: 100

DOC_FIRST_ID :: 100

// What waits for a save to end (Save, then close the tab or quit).
After_Save :: enum u8 { None, Close, Quit }

App :: struct {
	shared:        host.Shared,
	main:          host.Host,
	headless:      bool,   // the tests: no window of the system, no system dialog, no file of the person's
	quit:          bool,
	launch_after:  string,   // the program started again once this one ends (an update, Restart); owned
	exe:           string,
	io:            tasks.Pool,   // files read and written, the session, the folder's tree
	bg:            tasks.Pool,   // colours, git, finds
	pool:          tasks.Pool,   // what waits on the system: launches (launch.odin)
	install:       prefs_page.Install,
	opened:        [dynamic]string,   // headless: what a launch would have started (owned)
	ready:         sync.One_Shot_Event,   // the window is open: the first answers may be posted
	hold_optional: bool,     // a test holds the colours, git and the tree back: the text shows without them
	started:       time.Tick,   // the process's start (main), for the opening's numbers
	shown_first:   f64,      // when the first text came (ui clock; 0: not yet)
	first_text_frame: time.Duration,   // from the start to the first frame that drew a file's text (0: not yet)
	probe:         bool,     // --probe-start: the numbers printed once the text is drawn, then the end
	first_build:   time.Duration,   // the first frame's build alone (its draw is the renderer's)
	build_ms:      ui.Value_History(120),   // each frame's build (the debug panel's plot)
	last_build:    time.Duration,   // the last frame's build alone (the debug panel, the opt-in tests of large files)
	phases:        [Phase]time.Duration,   // when each step of the opening ended, from the start (the probe prints them)

	// the settings and what follows them
	prefs:         config.Prefs,
	prefs_writer:  config.User_Writer,
	prefs_path:    string,
	settings:      Settings,
	standard:      prefs_page.Standard_Watch,
	themes_file:   prefs_page.Themes_File,
	theme_shown:   ui.Theme_Shown,
	placement:     prefs_page.Placement_Keeper,
	licence:       prefs_page.Licence,
	updates:       prefs_page.Updates,
	changelog:     prefs_page.Changelog,
	settings_open: bool,
	settings_page: prefs_page.Page,
	about_open:    bool,

	// the window's tools
	keymap:        ui.Keymap,
	views:         ui.Views,
	palette:       ui.Command_Palette,
	palette_state: Palette_State,
	sheet:         ui.Shortcuts_Sheet,
	announcer:     ui.Announcer,
	crash_bar:     crash_bar.Bar,
	devtools:      ^devtools.Server,
	status:        ui.Status_Line,
	zone:          ui.Zoom_Zone,   // the editors' zoom, this window's

	// the documents and the panels
	docs:          [dynamic]^Doc,
	closed:        [dynamic]Open_Request,   // the files of the tabs closed, the last at the end (Ctrl+Shift+T; paths owned)
	docs_gone:     [dynamic]^Doc,   // removed this frame, freed at the next step: the frame's draw still reads them
	next_id:       u32,
	current:       u32,          // the document the keys and the find act on (0: none)
	dock:          ui.Dock,
	folder:        string,       // the folder of the tree and of find in files (owned; "": none)
	files:         ui.File_Tree,   // the folder's files (tree.odin)
	git_status:    Git_Status,     // the folder's git letters
	search:        Search_Panel,
	find:          Find_Bar,
	doc_watch:     Doc_Watch,
	memory:        Memory,
	session:       Session,
	editor_key:       ui.Key,    // the text box of the document built last
	status_lang_key:  ui.Key,    // status bar buttons that anchor the scoped document pickers
	status_enc_key:   ui.Key,
	status_eol_key:   ui.Key,
	status_indent_key: ui.Key,
	follow_caret:  bool,         // the view brings the caret in at the next build
	click_ms:      f64,
	click_at:      [2]f32,
	clicks:        int,
	column_from:   text.Pos,
	clipboard:     string,       // what plume copied last (the tests read it; owned)
	saving:        int,          // saves under way
	after_save:    After_Save,
	after_doc:     u32,
	closing:       u32,          // the document whose close waits for an answer (0: none)
	menu_was_open: bool,
	git_preview:   Git_Preview,
	hint_hover:    Hint_Hover,   // the pointer on a hint (hints.odin)
	shells:        Shells,       // the Terminal panel and the project's recipes (shells.odin)
	focus_editor:  bool,         // the next build gives the current document's text the keyboard
	autosave_at:   f64,          // when the save by itself is due (ui clock; 0: none)
	frames:        int,          // the frames built
	restart_asked: bool,         // the quit asked is a restart
	text_built:    bool,         // a frame built the current document's text (its draw follows in the same frame)
	open_with:     ui.Open_With, // the applications that open the file, for the menus' "Open with"
	watch_in_tests: bool,        // a test follows the files on the disk (no test does by default: no thread of its own)
	writable:      proc(path: string) -> bool,   // a test gives whether a file can be written (nil: the system says, io.writable)
}

// The steps of the opening, measured (src/md/features/opening.md).
Phase :: enum u8 { Settings, Window, Watch, Ready, First_Frame }

@(private = "file")
phase :: proc(app: ^App, p: Phase) { app.phases[p] = time.tick_since(app.started) }

App_Options :: struct {
	paths:      []Open_Request,   // files to open at once, with a place in each
	headless:   bool,
	size:       [2]int,
	pref_args:  []string,
	last_crash: string,
	started:    time.Tick,
	probe:      bool,
}

// A file asked on the command line or by a second start, and where to put the caret (line and column from 1; 0: none).
Open_Request :: struct {
	path:      string,
	line, col: int,
}

app_open :: proc(o: App_Options) -> ^App {
	context.allocator = runtime.heap_allocator()
	app := new(App)
	app.headless = o.headless
	app.started = o.started if o.started != {} else time.tick_now()
	app.probe = o.probe
	app.next_id = DOC_FIRST_ID
	app.exe = strings.clone(process.executable_path())
	crash_bar.init(&app.crash_bar, o.last_crash)
	// the workers first: the files asked are read while the window opens
	tasks.start(&app.io, {threads = 2})
	tasks.start(&app.bg, {threads = 2})
	tasks.start(&app.pool, {threads = 1, grow = 2})
	problems := prefs_open(&app.prefs, o.pref_args, read_file = !o.headless)
	for p in problems { log.warnf("plume: %s", p) }
	app.settings = prefs_read(&app.prefs)
	phase(app, .Settings)
	ui.dock_init(&app.dock)
	for r in o.paths { open_request(app, r) }
	if len(o.paths) == 0 && app.settings.restore && !o.headless { session_read_ask(app) }

	if !o.headless {
		prefs_page.language_start(&app.prefs, PROGRAM_CATALOGUES)
		app.prefs_path = prefs_file(context.allocator)
		config.user_writer_start(&app.prefs_writer, &app.prefs, app.prefs_path)
	}
	prefs_page.themes_file_init(&app.themes_file, o.headless ? "" : themes_file(), themes())
	prefs_page.install_init(&app.install, &app.prefs, setup_options(), &app.announcer)
	memory_open(app)
	if !o.headless { platform.set_app_id(APP_NAME) }
	size := o.size != {} ? o.size : app.settings.size
	if !host.host_open(&app.main, &app.shared, {title = APP_TITLE, size = size, integrated_title = !o.headless && !app.settings.system_title, headless = o.headless}, view_build, app) {
		sync.one_shot_event_signal(&app.ready)
		app_free(app)
		return nil
	}
	h := &app.main
	phase(app, .Window)
	if r := config.ref_of(&app.prefs, prefs_page.SYSTEM_TITLE_PREF); r != config.NO_REF {
		config.entry(&app.prefs, r).def.hidden = !platform.system_title_available(h.win)
	}
	prefs_page.install_vendor_mark(&app.install, &app.shared.r, VENDOR_MARK_PNG)
	if !o.headless {
		if path := config.string_of(&app.prefs, prefs_page.EMOJI_FONT_PREF); path != "" { font.set_emoji_source(&app.shared.fonts, path) }
	}
	ui.views_init(&app.views, o.headless ? {} : {path = state_path("views.txt")})
	ui.set_views(&h.state, &app.views)
	ui.views_set_windows(&app.views, host.view_windows(h.shared))
	side_views_register(app)
	ui.keymap_known(&app.keymap, slice.enumerated_array(&ACTIONS))
	ui.keymap_use(&h.state, &app.keymap)
	app.announcer = {mode = announce_mode(app), window = h.win, state = &h.state}
	// (the editor's own monospace face, compiled in: no font is looked for on the disk before the first frame; the
	// person's family, when the settings name one, is loaded on a chore and replaces it)
	mono, _ := font.load_embedded(&app.shared.fonts, font.FALLBACK_MONO_DATA)
	prefs_page.standard_watch(&app.standard, &app.prefs, &h.state, {renderer = &app.shared.r, fonts = &app.shared.fonts, partial_redraw = &h.partial_redraw, pacer = &h.pacer, keymap = &app.keymap, faces = {.Interface = 0, .Mono = mono, .Prose = 0}})
	phase(app, .Watch)
	h.state.icon_font = ui.lucide_icons()
	ui.set_logo(&h.state, {ICON_PNGS[0].png, ICON_PNGS[1].png, ICON_PNGS[2].png, ICON_PNGS[3].png, ICON_PNGS[4].png})
	h.params = app_params
	h.input = app_input
	h.close_asked = proc(h: ^host.Host) { quit_asked((^App)(h.user)) }
	licence_init(app)
	app.changelog.english = CHANGELOG
	if !o.headless {
		ui.file_dialog_memory(&h.state, state_path("file_dialogs.txt"))
		platform.drop_target_enable(h.win, true)
		app.devtools = devtools.start_from_env(h.win, APP_NAME)
		h.before_input = proc(h: ^host.Host) { app := (^App)(h.user); devtools.service(app.devtools, &h.state, &app.shared.r) }
		prefs_page.placement_restore(&app.placement, &app.prefs, h.win)
		prefs_page.changelog_after_update(&app.changelog, &app.prefs, APP_VERSION, &app.announcer, proc(user: rawptr) {
			settings_open_whats_new((^App)(user))
		}, app)
	}
	palette_init(app)
	shells_register(app)
	doc_watch_start(app)
	debug_panel_register(app)
	// the answers of the workers may come now: the window is there
	sync.one_shot_event_signal(&app.ready)
	phase(app, .Ready)
	return app
}

// After the first frame: what can wait (the setup modal's logo, the updates, the other tabs of the session).
app_after_first_frame :: proc(app: ^App) {
	if app.headless { return }
	if app.install.logo == nil {
		if l, ok := setup.logo_make(&app.shared.r, ICON_PNGS[4].png); ok {
			app.install.logo = l
			if app.install.dialog.open { setup.set_logo(&app.install.dialog, l) }
		}
	}
	updates_init(app)
}

// One turn of the program's loop after the wait.
app_step :: proc(app: ^App) {
	docs_gone_free(app)
	if app.updates.updater != nil { app_updates_follow(app) }
	if !app.headless {
		prefs_page.placement_track(&app.placement, &app.prefs, app.main.win, ui.now_ms())
		config.user_writer_save(&app.prefs_writer, &app.prefs)
		if config.user_writer_failed(&app.prefs_writer) { say(app, tr("The preferences cannot be written")) }
	}
	if !app.quit && !platform.is_closed(app.main.win) { host.host_frame(&app.main) }
	if app.phases[.First_Frame] == 0 { phase(app, .First_Frame) }
	go_to_file_follow(app)
	shells_follow(app)
	// (the first frame that drew a file's text, drawn and shown: the opening's number)
	if app.text_built && app.first_text_frame == 0 {
		app.first_text_frame = time.tick_since(app.started)
		app_after_first_frame(app)
	}
}

// The tabs closed that Ctrl+Shift+T reopens, the oldest forgotten first.
CLOSED_KEPT :: 20

// The last tab closed, opened again at its place (a file opened since is shown).
reopen_tab :: proc(app: ^App) {
	if len(app.closed) == 0 { return }
	r := pop(&app.closed)
	defer delete(r.path, runtime.heap_allocator())
	open_request(app, r)
}

// The documents removed since the last step: their frame is drawn, nothing reads them now.
docs_gone_free :: proc(app: ^App) {
	for d in app.docs_gone { view_destroy(&d.view); doc_destroy(d) }
	clear(&app.docs_gone)
}

app_close :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()
	if !app.headless && app.main.win != nil { prefs_page.placement_keep(&app.placement, &app.prefs, app.main.win) }
	session_write_now(app)
	ui.post_close(&app.main.state)
	doc_watch_stop(app)
	tasks.stop(&app.io)
	tasks.stop(&app.bg)
	tasks.stop(&app.pool)
	prefs_page.updates_stop(&app.updates)
	devtools.stop(app.devtools)
	ui.chores_stop()
	prefs_page.install_end(&app.install)
	setup.logo_destroy(&app.shared.r, &app.install.logo)
	prefs_page.changelog_destroy(&app.changelog)
	crash_bar.destroy(&app.crash_bar)
	// (the terminals before the views and the window: a grid's box is the window's until its next build)
	shells_destroy(app)
	ui.views_destroy(&app.views)
	host.host_close(&app.main)
	prefs_page.install_launch(&app.install)
	launch := app.launch_after
	app.launch_after = ""
	app_free(app)
	if launch != "" {
		if !setup.launch(launch, nil) { log.errorf("plume: %s does not start", launch) }
		delete(launch)
	}
}

@(private = "file")
app_free :: proc(app: ^App) {
	// (the peek first: closing it reaches its document)
	git_preview_close(app)
	for d in app.docs { view_destroy(&d.view); doc_destroy(d) }
	delete(app.docs)
	docs_gone_free(app)
	delete(app.docs_gone)
	for r in app.closed { delete(r.path, runtime.heap_allocator()) }
	delete(app.closed)
	ui.dock_destroy(&app.dock)
	side_destroy(app)
	search_destroy(&app.search)
	find_destroy(&app.find)
	session_destroy(&app.session)
	delete(app.folder)
	delete(app.exe)
	delete(app.clipboard)
	for o in app.opened { delete(o) }
	delete(app.opened)
	memory_close(app)
	ui.status_destroy(&app.status)
	ui.zoom_zone_destroy(&app.zone)
	palette_sources_destroy(&app.palette_state.sources)
	ui.palette_destroy(&app.palette)
	palette_files_destroy(&app.palette_state.sources)
	ui.shortcuts_sheet_destroy(&app.sheet)
	prefs_page.destroy(&app.settings_page)
	prefs_page.themes_file_destroy(&app.themes_file)
	licence_destroy(app)
	settings_free(&app.settings)
	prefs_page.standard_unwatch(&app.standard)
	ui.keymap_destroy(&app.keymap)
	if !app.headless { config.user_writer_stop(&app.prefs_writer, &app.prefs) }
	prefs_page.placement_keeper_destroy(&app.placement)
	config.prefs_destroy(&app.prefs)
	delete(app.prefs_path)
	free(app)
}

// What each build is given: the theme of the settings and the base style.
@(private = "file")
app_params :: proc(h: ^host.Host, bp: ^ui.Build_Params) {
	app := (^App)(h.user)
	choice := prefs_page.appearance_choice(app.settings.look)
	if ui.theme_show(&app.shared.theme, app.themes_file.all[:], choice, &app.theme_shown, render.blend_space(&app.shared.r)) {
		platform.set_dark_title(h.win, !app.theme_shown.light)
		h.background = ui.theme_lookup(&app.shared.theme, {}, "background")
	}
	bp.base = ui.Style{pref = {.X = ui.text_size(), .Y = ui.px(28)}, font = app.shared.font, font_size = app.settings.look.font_size, text_pad = 6, cursor = .Arrow}
}

announce_mode :: proc(app: ^App) -> ui.Announce_Mode { return app.headless ? .Window : app.settings.messages }

app_title_follow :: proc(app: ^App) {
	if !app.headless { platform.set_integrated_title(app.main.win, !app.settings.system_title) }
}

// A message of the status bar for a few seconds.
say :: proc(app: ^App, format: string, args: ..any) {
	context.allocator = runtime.heap_allocator()   // (the message is the App's, whoever calls)
	ui.status_say(&app.status, format, ..args)
	host.host_settle(&app.main)
}

////////////////////////////////
// Documents

doc_by_id :: proc(app: ^App, id: u32) -> ^Doc {
	for d in app.docs { if d.id == id { return d } }
	return nil
}

// The document of a file. Its path and the one asked are both in their one form (path_clean); on Windows the case does
// not count (a string step: an 8.3 name of a folder is not resolved here, it reads the disk).
doc_by_path :: proc(app: ^App, path: string) -> ^Doc {
	if path == "" { return nil }
	p := path_clean(path)
	for d in app.docs { if paths_same(d.path, p) { return d } }
	return nil
}

// A path in one form: the system's separators, no "." nor "..", no doubled separator. Every path that comes in (the
// command line, a second start, a drop, a dialog, the tree, find in files, the session) takes it: "C:\a/b.txt" and
// "C:\a\b.txt" were two tabs of one file. A string step: no disk.
path_clean :: proc(p: string, allocator := context.temp_allocator) -> string {
	if p == "" { return strings.clone("", allocator) }
	c, err := filepath.clean(p, allocator)
	return err == nil ? c : strings.clone(p, allocator)
}

current_doc :: proc(app: ^App) -> ^Doc { return doc_by_id(app, app.current) }

// A new document in the dock, beside the current one (shown).
doc_new :: proc(app: ^App, path: string) -> ^Doc {
	context.allocator = runtime.heap_allocator()
	d := new(Doc)
	d.id = app.next_id
	app.next_id += 1
	d.path = path_clean(path, context.allocator)
	d.primary = 0
	d.view.hover_mark = -1
	d.view.peek_at = -1
	d.marks.line = -1
	append(&app.docs, d)
	target := app.current != 0 && ui.dock_has(&app.dock, app.current) ? ui.dock_with(&app.dock, app.current) : ui.dock_with(&app.dock, 0)
	ui.dock_add(&app.dock, d.id, target)
	ui.dock_activate(&app.dock, d.id)
	app.current = d.id
	doc_titles(app)
	return d
}

// A new text with no file.
doc_untitled :: proc(app: ^App) -> ^Doc {
	d := doc_new(app, "")
	doc_set_version(d, text.from_text(""), true)
	text.release(d.version)   // (doc_set_version holds it twice: as shown and as saved; from_text's hold goes)
	d.state = .Ready
	d.encoding, d.ending = .Utf8, .Lf
	return d
}

// A file asked (the command line, a second start, a drop, the tree, a find): shown when it is open, else opened in a
// new tab; the caret at its line and column when they are given.
open_request :: proc(app: ^App, r: Open_Request) {
	abs := r.path
	d := doc_by_path(app, abs)
	if d == nil {
		d = doc_new(app, abs)
		load_ask(app, d)
	} else {
		ui.dock_activate(&app.dock, d.id)
		app.current = d.id
		if d.state == .Lazy { load_ask(app, d) }
	}
	if r.line > 0 {
		d.go_to = text.Pos{r.line - 1, max(r.col - 1, 0)}
		d.center = true
		pending_caret(d, r.line - 1, max(r.col - 1, 0))
	}
	settings_close(app)
	focus_editor(app)
}

// The caret at a line and column: now when the text is there, else when it comes (load_done keeps the selections).
pending_caret :: proc(d: ^Doc, line, col: int) {
	context.allocator = runtime.heap_allocator()
	clear(&d.sels)
	append(&d.sels, Sel{anchor = {line, col}, head = {line, col}, cells = -1})
	d.primary = 0
	if d.version != nil { doc_caret(d, {line, col}) }
}

// The tabs' names: a file's name, its folder's added when two tabs share it; "Untitled", numbered.
doc_titles :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()
	untitled := 0
	for d in app.docs {
		delete(d.title)
		if d.path == "" {
			untitled += 1
			d.title = untitled == 1 ? strings.clone(tr("Untitled")) : fmt.aprintf("%s %d", tr("Untitled"), untitled)
			continue
		}
		name := filepath.base(d.path)
		shared := false
		for o in app.docs { if o != d && o.path != "" && filepath.base(o.path) == name { shared = true } }
		d.title = shared ? fmt.aprintf("%s · %s", name, filepath.base(filepath.dir(d.path))) : strings.clone(name)
	}
}

// Something changed in a document's text: what follows it (the session's copy, the save by itself, the margin's
// changes, the find's matches).
doc_changed :: proc(app: ^App, d: ^Doc) {
	if app.git_preview.open && app.git_preview.doc == d.id { git_preview_close(app) }
	session_dirty(app)
	git_diff_ask(app, d)
	find_refresh(app, d)
	markdown_preview_dirty(app, d)
	if app.settings.autosave == .Delay && d.path != "" { app.autosave_at = ui.now_ms() + f64(app.settings.autosave_ms); ui.wake_within(&app.main.state, app.settings.autosave_ms + 1) }
}

// Removes a document (its tab is closed): nothing is asked here (close_tab asks first).
doc_remove :: proc(app: ^App, d: ^Doc) {
	if app.git_preview.open && app.git_preview.doc == d.id { git_preview_close(app) }
	ui.dock_close(&app.dock, d.id)
	for x, i in app.docs { if x == d { ordered_remove(&app.docs, i); break } }
	if app.current == d.id {
		app.current = 0
		for x in app.docs { if ui.dock_shown(&app.dock, x.id) { app.current = x.id } }
		if app.current == 0 && len(app.docs) > 0 { app.current = app.docs[len(app.docs) - 1].id }
	}
	if app.find.doc == d.id { find_result_clear(&d.find) }
	if d.path != "" && d.version != nil {
		// (its place too: reopened, the caret is where it was)
		if len(app.closed) >= CLOSED_KEPT { delete(app.closed[0].path, runtime.heap_allocator()); ordered_remove(&app.closed, 0) }
		head := doc_primary(d).head
		append(&app.closed, Open_Request{path = strings.clone(d.path, runtime.heap_allocator()), line = head.line + 1, col = head.col + 1})
	}
	append(&app.docs_gone, d)
	doc_titles(app)
	doc_watch_follow(app)
	session_dirty(app)
}

// Whether the document uses spaces to indent: the settings', unless its text says otherwise.
doc_uses_spaces :: proc(app: ^App, d: ^Doc) -> bool {
	if v, ok := d.indent_spaces.?; ok { return v }
	if app.settings.editor.detect_indent && d.version != nil {
		n := min(text.line_count(d.version), 200)
		tabs, spaces := 0, 0
		for i in 0 ..< n {
			l := text.line(d.version, i)
			if len(l) == 0 { continue }
			if l[0] == '\t' { tabs += 1 } else if l[0] == ' ' { spaces += 1 }
		}
		if tabs > spaces { return false }
		if spaces > tabs { return true }
	}
	return app.settings.editor.insert_spaces
}

// The keyboard to the current document's text.
focus_editor :: proc(app: ^App) { app.focus_editor = true }

////////////////////////////////
// Files dropped

@(private = "file")
app_input :: proc(h: ^host.Host, events: []platform.Event) -> []platform.Event {
	app := (^App)(h.user)
	kept := make([dynamic]platform.Event, 0, len(events), context.temp_allocator)
	for e in events {
		#partial switch e.kind {
		case .Drop_Enter, .Drop_Over, .Drop_Leave, .Drop:
			d := platform.drop_data(h.win)
			effect: Maybe(platform.Drop_Effect) = .Copy
			if e.kind == .Drop {
				if d != nil && len(d.files) > 0 {
					for f in d.files { open_request(app, {path = f}) }
				} else {
					effect = nil
				}
			}
			platform.drop_set_effect(h.win, effect)
			if e.kind == .Drop || e.kind == .Drop_Leave { platform.drop_data_release(h.win) }
			continue
		case .Activate:
			if !h.win.active && app.settings.autosave == .Focus { autosave_all(app) }
		}
		append(&kept, e)
	}
	return shells_input(app, &h.state, kept[:])
}

// Every named document with edits, saved (the save by itself).
autosave_all :: proc(app: ^App) {
	for d in app.docs {
		if d.path != "" && doc_edited(d) && doc_writable(d) && !d.disk_changed { save_ask(app, d, d.path, quiet = true) }
	}
}

// plume's own theme, first of the list: a deep ink and a paper light, the accent of a quill's blue.
THEME_PLUME :: ui.Theme_Def{"Plume",
	{{0x111317ff, 0x16181dff, 0x1c1f25ff, 0x1c1f25ff, 0x24272fff, 0x2c3039ff}, {0x5a5f69ff, 0x8d929cff, 0xe4e1d9ff, 0xfbf9f4ff},
		{0x6fa8f5ff, 0x74b5f0ff, 0xd08ae8ff, 0x9fcf7aff, 0xe7b86aff, 0xe0675cff, 0x7fd0d6ff, 0xe39aa5ff}},
	{{0xf1efe8ff, 0xfbfaf6ff, 0xffffffff, 0xffffffff, 0xf3f1eaff, 0xe6e3daff}, {0xa4a29aff, 0x6c6a63ff, 0x24262bff, 0x000000ff},
		{0x2f6fc4ff, 0x1f5faeff, 0x8a3fb8ff, 0x2f8f46ff, 0xc98a10ff, 0xd03b31ff, 0x2f7c86ff, 0xb5476aff}},
	.Both, nil, false, 0, {}}

themes :: proc() -> []ui.Theme_Def {
	@(static) list: [len(ui.THEMES) + 1]ui.Theme_Def
	if list[0].name == "" {
		list[0] = THEME_PLUME
		copy(list[1:], ui.THEMES[:])
	}
	return list[:]
}

// A preference set in the user's layer (the writer saves it).
config_set :: proc(app: ^App, name, value: string) -> bool {
	return config.set_from_string(&app.prefs, name, value, .User) == .None
}

// The program again once this one has ended (an update, Restart).
app_restart :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()
	delete(app.launch_after)
	app.launch_after = strings.clone(app.exe)
	app.quit = true
}

// A path made of its parts with the system's separator (temporary memory unless told).
path_join :: proc(parts: []string, allocator := context.temp_allocator) -> string {
	s, _ := filepath.join(parts, allocator)
	return s
}
