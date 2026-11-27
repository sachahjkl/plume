package plumetool

// startup: the opening's times, measured (src/md/features/opening.md). The release build is run with --probe-start on a
// file (a source of the toolkit's, of a usual length, by default) several times: each run prints the time from the
// process's start to the window, and to the first frame that drew the file's text; the median of each is printed.
// The window is the headless one (the software renderer): the numbers compare builds on one machine; a window of the
// system on a graphics card opens faster.

import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"
import cli "gt:cli"
import toolbox "gt:toolbox"

STARTUP_FILE_DEFAULT :: "ext/gui_toolkit/src/ui/text_edit.odin"
STARTUP_RUNS_DEFAULT :: 9

run_startup :: proc(args: []string) -> cli.Exit {
	file := STARTUP_FILE_DEFAULT
	runs := STARTUP_RUNS_DEFAULT
	if len(args) > 0 { file = args[0] }
	if len(args) > 1 { runs, _ = strconv.parse_int(args[1]) }
	window := make([dynamic]f64, context.temp_allocator)
	text := make([dynamic]f64, context.temp_allocator)
	wall := make([dynamic]f64, context.temp_allocator)
	for _ in 0 ..< max(runs, 1) {
		t0 := time.tick_now()
		out, code := toolbox.capture({PROGRAM, "--probe-start", file})
		took := time.duration_milliseconds(time.tick_since(t0))
		if code != 0 { fmt.eprintln("startup: the probe failed:", out); return .Failed }
		// "window 41.2 ms, first text frame 63.0 ms"
		parts := strings.fields(strings.trim_space(out), context.temp_allocator)
		if len(parts) < 8 { fmt.eprintln("startup: what is", out); return .Failed }
		w, _ := strconv.parse_f64(parts[1])
		f, _ := strconv.parse_f64(parts[6])
		append(&window, w)
		append(&text, f)
		append(&wall, took)
	}
	median :: proc(v: []f64) -> f64 { slice.sort(v); return v[len(v) / 2] }
	fmt.printfln("startup (%d runs, %s): window %.1f ms, first text frame %.1f ms, whole process %.1f ms (medians)", len(text), file, median(window[:]), median(text[:]), median(wall[:]))
	return .Done
}
