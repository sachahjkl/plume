// plume: write code and prose in a window that never waits. src/md/README.md says how it is built.
package plume

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import "gt:cli"
import host "gt:host"
import instance "gt:instance"
import "gt:platform"
import prefs_page "gt:prefs_page"
import "gt:process"
import "gt:render"
import setup "gt:setup"

APP_VERSION :: "0.1.0"
APP_NAME    :: "plume"
APP_TITLE   :: "Plume"
APP_FOLDER  :: "FromentSoftware" + platform.USER_DIR_SEPARATOR + APP_TITLE

main :: proc() {
	started := time.tick_now()
	cli.exit(run(os.args[1:], started))
}

USAGE :: `plume: write code and prose in a window that never waits

  plume [file ...]       the files in tabs; a running plume opens them in its own window
  plume file:12          the file, the caret on line 12; file:12:5 on its column 5
  plume +12 file         the same, as other editors write it
  plume --setup          the window, the install's dialog open: install plume for you, repair or upgrade the
                         install, or uninstall it (also in the settings: Installation)
  plume --install        install this copy for you: the program, its launcher in the applications menu, its icons,
                         plume on the PATH
  plume --uninstall      take the install away (your settings stay)
  plume --status         what is installed, and whether plume runs (exit 0 installed, 2 to repair, 1 not installed)
  plume --probe-start f  open f with no window of the system, print the times of the opening, end
  plume version          the version
  --pref name=value      a preference for this run only
`

run :: proc(given: []string, started: time.Tick) -> cli.Exit {
	cmd, args := setup.command_of(given)
	if setup.command_alone(cmd) { return setup.command_run(cmd, setup_options(), process.console_write) }
	setup_asked := cmd == .Setup
	paths := make([dynamic]Open_Request, context.temp_allocator)
	prefs := make([dynamic]string, context.temp_allocator)
	probe := false
	next_line := 0
	for i := 0; i < len(args); i += 1 {
		a := args[i]
		switch {
		case a == "version" || a == "--version":
			fmt.println(APP_NAME, APP_VERSION)
			return .Done
		case a == "help" || a == "-h" || a == "--help":
			fmt.print(USAGE)
			return .Done
		case a == "--pref" && i + 1 < len(args):
			i += 1
			append(&prefs, "--pref", args[i])
			continue
		case strings.has_prefix(a, "--pref="):
			append(&prefs, a)
			continue
		case a == "--probe-start":
			probe = true
			continue
		case len(a) > 1 && a[0] == '+':
			if n, ok := strconv.parse_int(a[1:]); ok { next_line = n; continue }
		}
		if strings.has_prefix(a, "-") {
			fmt.eprint(USAGE)
			return .Usage
		}
		r := parse_place(a)
		if next_line > 0 && r.line == 0 { r.line = next_line }
		next_line = 0
		append(&paths, r)
	}
	if probe { return probe_start(paths[:], prefs[:], started) }

	// One window per person: a second start hands its files to the first, which opens them, and ends.
	message := app_message_make(platform.activation_token_from_env(context.temp_allocator), paths[:], setup_asked)
	outcome, owner := instance.acquire({name = app_instance_name()}, transmute([]u8)message)
	if outcome == .Forwarded { return .Done }
	// (the graphics driver, the longest step of the window's start, loads on a thread while the settings and the files
	// are read: src/md/features/opening.md)
	render.preload_device()

	p := host.program_start({name = APP_NAME, folder = APP_FOLDER, version = APP_VERSION})
	context.logger = p.logger
	defer host.program_end(&p)

	app := app_open({paths = paths[:], pref_args = prefs[:], last_crash = p.last_crash, started = started})
	if app == nil {
		if outcome == .First { instance.owner_stop(&owner) }
		fmt.eprintln("plume: no window could be opened")
		return .Failed
	}
	server: ^instance.Server
	if outcome == .First { server = instance.serve_start(owner, app_message, app) }
	platform.show_window(app.main.win)
	prefs_page.install_offer(&app.install, &app.main.state, offer = SETUP_AT_START && !setup_asked)
	if setup_asked { prefs_page.install_open(&app.install) }
	for !app.quit && !platform.is_closed(app.main.win) {
		host.hosts_wait({&app.main})
		app_step(app)
	}
	instance.serve_stop(server)
	app_close(app)
	return .Done
}

// "file:12:5", "file:12" or "file": a file and a place in it. A name that exists as it is written is taken whole (a
// file named "a:1" is that file). The path is made absolute: a second start hands it to the first, which runs elsewhere.
parse_place :: proc(a: string) -> Open_Request {
	r := Open_Request{path = a}
	if !os.exists(a) {
		rest := a
		nums: [2]int
		count := 0
		for count < 2 {
			i := strings.last_index_byte(rest, ':')
			if i <= 0 { break }
			n, ok := strconv.parse_int(rest[i + 1:])
			if !ok || n <= 0 { break }
			nums[count] = n
			count += 1
			rest = rest[:i]
		}
		switch count {
		case 1: r.path, r.line = rest, nums[0]
		case 2: r.path, r.line, r.col = rest, nums[1], nums[0]
		}
	}
	if abs, err := os.get_absolute_path(r.path, context.temp_allocator); err == nil { r.path = abs }
	r.path = path_clean(r.path, context.allocator)
	return r
}

// --probe-start: the program with no window of the system on the files given; the times from the process's start to the
// window, to the text read, and to the first frame that drew it, printed (src/md/features/opening.md).
probe_start :: proc(paths: []Open_Request, prefs: []string, started: time.Tick) -> cli.Exit {
	app := app_open({paths = paths, pref_args = prefs, headless = true, started = started, probe = true, size = {1100, 800}})
	if app == nil { fmt.eprintln("plume: no window could be opened"); return .Failed }
	opened := time.tick_since(started)
	deadline := time.tick_now()
	for app.first_text_frame == 0 && time.tick_since(deadline) < 10 * time.Second {
		app_step(app)
		if app.first_text_frame == 0 { time.sleep(time.Millisecond / 2) }
	}
	fmt.printfln("window %.1f ms, first text frame %.1f ms", time.duration_milliseconds(opened), time.duration_milliseconds(app.first_text_frame))
	for d, p in app.phases { fmt.eprintfln("  %v: %.1f ms", p, time.duration_milliseconds(d)) }
	fmt.eprintfln("  the first frame's build: %.1f ms, frames %d", time.duration_milliseconds(app.first_build), app.frames)
	app_close(app)
	return .Done
}
