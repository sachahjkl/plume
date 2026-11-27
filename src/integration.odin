package plume

// plume on the person's desktop (gui_toolkit's desktop and setup, through prefs_page.Install), and its single instance.
// The install puts the copy in a folder of its own, its launcher in the application menu with its icons, and plume on
// the PATH; everything in the person's profile. The settings' Installation page shows the install and acts on it.
//
//   plume --install     this copy installed for the person (no window)
//   plume --uninstall   the install taken away; the settings stay (no window)
//   plume --status      what is installed, and whether plume runs (no window)
//   plume --setup       the window, the install's dialog open
//
// One plume runs per person: a second start hands its files to the first (app_message), which opens them in tabs at
// once. The second process ends there: no window, no font, no settings of its own.

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import desktop "gt:desktop"
import host "gt:host"
import i18n "gt:i18n"
import instance "gt:instance"
import "gt:platform"
import prefs_page "gt:prefs_page"
import setup "gt:setup"
import "gt:ui"

ICON_PNGS := [?]desktop.Icon{
	{16, #load("../assets/logo_16.png")},
	{32, #load("../assets/logo_32.png")},
	{64, #load("../assets/logo_64.png")},
	{128, #load("../assets/logo_128.png")},
	{256, #load("../assets/logo_256.png")},
}

// The vendor's mark in the install's dialog and page ("By <mark> Froment Software").
VENDOR_MARK_PNG :: #load("../assets/froment-software-64.png")

@(private = "file") identity: desktop.Identity
@(private = "file") identity_once: sync.Once

plume_identity :: proc() -> desktop.Identity {
	sync.once_do(&identity_once, proc() {
		id := desktop.identity_of("Froment Software", APP_TITLE, APP_NAME, runtime.heap_allocator())
		id.description = "Write code and prose in a window that never waits."
		id.generic_name, id.categories = "Text Editor", "Utility;TextEditor;Development;"
		id.keywords = "text;editor;code;notes;write;programming;"
		id.uninstall_arguments = "--setup"
		identity = id
	})
	return identity
}

// The files plume opens: named always, whatever the boxes say (an install with the box off, and the uninstall, read them
// to know what to take away).
@(rodata) TEXT_TYPES := [?]desktop.Document_Type{
	{extension = ".txt", mime = "text/plain", description = "Text"},
	{extension = ".md", mime = "text/markdown", description = "Markdown"},
	{extension = ".log", mime = "text/x-log", description = "Log"},
	{extension = ".json", mime = "application/json", description = "JSON"},
	{extension = ".toml", mime = "application/toml", description = "TOML"},
	{extension = ".yaml", mime = "application/x-yaml", description = "YAML"},
	{extension = ".ini", mime = "text/plain", description = "Settings"},
	{extension = ".csv", mime = "text/csv", description = "CSV"},
	{extension = ".c", mime = "text/x-csrc", description = "C source"},
	{extension = ".h", mime = "text/x-chdr", description = "C header"},
	{extension = ".py", mime = "text/x-python", description = "Python"},
	{extension = ".sh", mime = "application/x-shellscript", description = "Shell script"},
	{extension = ".odin", mime = "text/x-odin", description = "Odin source"},
}

// plume's own parts of an install: the PATH (on Windows with plume.com, the console launcher the toolkit's build
// embeds), and the text files it opens.
plume_parts :: proc(o: ^desktop.Integration_Options) {
	o.add_to_path = true
	o.document_types = TEXT_TYPES[:]
	o.open_documents = true
}

@(private = "file")
env_lookup :: proc(name: string) -> string { return os.get_env(name, context.temp_allocator) }

setup_options :: proc() -> setup.Setup_Options {
	return setup.Setup_Options{
		identity = plume_identity(), version = APP_VERSION, icons = ICON_PNGS[:],
		vendor_url = "https://froment.software",
		choices = SETUP_CHOICES[:], square = true, running = app_running, quit = app_quit,
		prepare = proc(o: ^desktop.Integration_Options, choices: []bool, user: rawptr) {
			plume_parts(o)
			if len(choices) == len(SETUP_CHOICES) {
				o.add_to_path = choices[SETUP_PATH]
				o.open_documents = choices[SETUP_OPEN_TEXT] || choices[SETUP_DEFAULT_TEXT]
				o.default_documents = choices[SETUP_DEFAULT_TEXT]
			}
			desktop.roots_from_env(o, env_lookup)   // (a test's places: nothing of the person's)
		},
	}
}

SETUP_PATH         :: 0
SETUP_OPEN_TEXT    :: 1   // in the file managers' Open with
SETUP_DEFAULT_TEXT :: 2   // the text files' application (Windows: its Default apps page opens, the person chooses there)

@(private = "file")
SETUP_CHOICES := [?]setup.Choice{
	SETUP_PATH         = {label = i18n.later("Plume in the terminal (on the PATH)"), on = true, parts = {.Path}},
	SETUP_OPEN_TEXT    = {label = i18n.later("Open text files with Plume (in Open with)"), on = true, parts = {.Documents}},
	SETUP_DEFAULT_TEXT = {label = i18n.later("Plume opens text files by default"), on = false, parts = {.Default_Documents}},
}

// Each frame: the install's dialog and page. The installed copy started takes over once this one ends.
install_follow :: proc(app: ^App) {
	if prefs_page.install_frame(&app.install) == .Launched { quit_asked(app) }
}

////////////////////////////////
// The single instance (gt:instance)

// What a second start hands the first: its launcher's activation token on a line of its own, a line asking the
// install's dialog, then a line per file: its path, a tab, its line and column.
APP_MESSAGE_TOKEN :: "\x01"
APP_MESSAGE_SETUP :: "\x02"

app_instance_name :: proc() -> string {
	return instance.key(ODIN_DEBUG ? "plume.dev" : "plume", platform.user_dir(.Config, "", context.temp_allocator))
}

app_running :: proc() -> bool { return instance.running({name = app_instance_name()}) }
app_quit :: proc() -> bool { return instance.quit({name = app_instance_name()}) }

app_message_make :: proc(token: string, paths: []Open_Request, setup_asked: bool) -> string {
	b := strings.builder_make(context.temp_allocator)
	if token != "" { strings.write_string(&b, APP_MESSAGE_TOKEN); strings.write_string(&b, token); strings.write_byte(&b, '\n') }
	if setup_asked { strings.write_string(&b, APP_MESSAGE_SETUP); strings.write_byte(&b, '\n') }
	for p in paths { fmt.sbprintf(&b, "%s\t%d\t%d\n", p.path, p.line, p.col) }
	return strings.to_string(b)
}

app_message_read :: proc(text: string, allocator := context.temp_allocator) -> (token: string, paths: []Open_Request, setup_asked: bool) {
	out := make([dynamic]Open_Request, allocator)
	for line in strings.split_lines(text, context.temp_allocator) {
		switch {
		case strings.has_prefix(line, APP_MESSAGE_TOKEN): token = line[len(APP_MESSAGE_TOKEN):]
		case line == APP_MESSAGE_SETUP:                   setup_asked = true
		case line != "":
			parts := strings.split(line, "\t", context.temp_allocator)
			r := Open_Request{path = parts[0]}
			if len(parts) == 3 {
				r.line, _ = strconv.parse_int(parts[1])
				r.col, _ = strconv.parse_int(parts[2])
			}
			append(&out, r)
		}
	}
	return token, out[:], setup_asked
}

// A second start's files, or the toolkit's messages (--status, --quit), on the instance's thread: what acts is handed
// to the interface's.
app_message :: proc(user: rawptr, message: []byte) {
	app := (^App)(user)
	switch string(message) {
	case instance.MESSAGE_PING: return
	case instance.MESSAGE_QUIT:
		ui.post(&app.main.state, proc(data: rawptr, _: u64) { quit_asked((^App)(data)) }, app)
		return
	}
	heap := runtime.heap_allocator()
	m := new(App_Message, heap)
	m^ = {app = app, text = strings.clone(string(message), heap)}
	if !ui.post(&app.main.state, app_message_open, m) { app_message_free(m) }
}

@(private = "file")
App_Message :: struct {
	app:  ^App,
	text: string,
}

@(private = "file")
app_message_free :: proc(m: ^App_Message) {
	heap := runtime.heap_allocator()
	delete(m.text, heap)
	free(m, heap)
}

// The files of a second start open here in tabs; the window comes to the front.
@(private = "file")
app_message_open :: proc(data: rawptr, _: u64) {
	m := (^App_Message)(data)
	defer app_message_free(m)
	app := m.app
	token, paths, setup_asked := app_message_read(m.text)
	for p in paths { open_request(app, p) }
	if setup_asked { prefs_page.install_open(&app.install) }
	platform.raise_window_token(app.main.win, token)
	host.host_settle(&app.main)
}
