package plume

// The recipes read from their files, and the places read from a compiler's rows: pure, no window.

import "core:strings"
import "core:testing"

@(test)
plume_recipes_are_read_with_their_options :: proc(t: ^testing.T) {
	text := "# plume's recipes\nbuild   Build plume\n\todin run tools/plumetool -- build\n\ntest\n\tdir src\n\tenv PLUME_LOG=debug\n\techo one\n\techo two\n\t\n  stray\nempty\n"
	list, problems := recipes_parse(text, context.temp_allocator)
	testing.expect_value(t, len(list), 3)
	if len(list) < 3 { return }
	testing.expect_value(t, list[0].name, "build")
	testing.expect_value(t, list[0].words, "Build plume")
	testing.expect_value(t, len(list[0].commands), 1)
	testing.expect_value(t, list[1].dir, "src")
	testing.expect_value(t, len(list[1].env), 1)
	testing.expect_value(t, list[1].env[0], "PLUME_LOG=debug")
	testing.expect_value(t, len(list[1].commands), 3)   // (the stray line is the test's third command: it is indented)
	// (a recipe with no command is said, not dropped)
	testing.expect_value(t, len(problems), 1)
	bad, bad_problems := recipes_parse("\techo orphan\nx\n\techo a\n\tdir late\n", context.temp_allocator)
	testing.expect_value(t, len(bad), 1)
	testing.expect_value(t, len(bad_problems), 2)
	if len(bad_problems) == 2 { testing.expect_value(t, bad_problems[0].line, 1); testing.expect_value(t, bad_problems[1].line, 4) }
}

@(test)
the_project_s_own_recipes_are_found :: proc(t: ^testing.T) {
	out := make([dynamic]Recipe, context.temp_allocator)
	recipes_of_just("set shell := [\"bash\", \"-c\"]\nversion := \"1\"\n\n# Build it all\nbuild:\n\tcargo build\n\n[private]\n_helper:\n\techo\n\ntest target='all': build\n\tcargo test {{target}}\n", &out, context.temp_allocator)
	testing.expect_value(t, len(out), 2)
	if len(out) == 2 { testing.expect_value(t, out[0].name, "build"); testing.expect_value(t, out[0].words, "Build it all"); testing.expect_value(t, out[1].name, "test"); testing.expect_value(t, out[0].commands[0], "just build") }
	clear(&out)
	recipes_of_make("CC := gcc\n.PHONY: all clean\nall: app\napp: main.o\n\t$(CC) -o $@ $^\n%.o: %.c\n\t$(CC) -c $<\nbuild/out.txt: app\nclean:\n\trm -f app\n", &out, context.temp_allocator)
	names := [dynamic]string{}
	defer delete(names)
	for r in out { append(&names, r.name) }
	testing.expectf(t, len(out) == 3 && out[0].name == "all" && out[1].name == "app" && out[2].name == "clean", "make: %v", names[:])
	clear(&out)
	recipes_of_package("{\"name\": \"x\", \"scripts\": {\"test\": \"vitest\", \"build\": \"tsc -b\"}}", "bun", &out, context.temp_allocator)
	testing.expect_value(t, len(out), 2)
	if len(out) == 2 { testing.expect_value(t, out[0].name, "build"); testing.expect_value(t, out[0].commands[0], "bun run build") }
	clear(&out)
	recipes_of_odin_tool("plumetool", "plumetool: plume's tool\n\n  build      [release|debug]: what the program needs built first\n  test       [names]: the tests of the program\n    an indented continuation\n", &out, context.temp_allocator)
	testing.expect_value(t, len(out), 2)
	if len(out) == 2 { testing.expect_value(t, out[0].commands[0], "odin run tools/plumetool -- build"); testing.expect_value(t, out[0].words, "what the program needs built first") }
}

@(test)
places_are_read_from_compilers_rows :: proc(t: ^testing.T) {
	Case :: struct { row, path: string, line, col: int, kind: Place_Kind }
	cases := []Case{
		{"/home/a/src/main.odin(12:5) Error: Undeclared name 'x'", "/home/a/src/main.odin", 12, 5, .Error},
		{"src/main.odin(3:1) Syntax Error: Expected '}'", "src/main.odin", 3, 1, .Error},
		{"main.c:12:5: error: expected ';' before '}' token", "main.c", 12, 5, .Error},
		{"lib/util.h:40:10: warning: unused variable 'y' [-Wunused-variable]", "lib/util.h", 40, 10, .Warning},
		{"  --> src/lib.rs:7:13", "src/lib.rs", 7, 13, .Other},
		{"./cmd/serve.go:88:2: undefined: handler", "./cmd/serve.go", 88, 2, .Other},
		{"src/app.ts(14,7): error TS2304: Cannot find name 'foo'.", "src/app.ts", 14, 7, .Error},
		{"  File \"tools/gen.py\", line 31, in <module>", "tools/gen.py", 31, 0, .Error},
		{"pins.lex:4:12: error: an unknown unit", "pins.lex", 4, 12, .Error},
		{"src/main.fm:9:3: error: this string has no end on its line", "src/main.fm", 9, 3, .Error},
		{"C:\\work\\app\\main.odin(2:4) Error: x", "C:\\work\\app\\main.odin", 2, 4, .Error},
	}
	for c in cases {
		ps := places_in_row(c.row)
		testing.expectf(t, len(ps) == 1, "%q: %d places", c.row, len(ps))
		if len(ps) != 1 { continue }
		p := ps[0]
		testing.expectf(t, p.path == c.path && p.line == c.line && p.col == c.col && p.kind == c.kind, "%q: %v", c.row, p)
		testing.expectf(t, c.row[p.from:p.to] != "" && p.from <= 2 + (c.row[0] == ' ' ? 4 : 0), "%q: the link %d..%d", c.row, p.from, p.to)
	}
	for row in ([]string{"Finished 53 tests in 31.79s at 12:30:00.", "version 1.2.3: done", "see https://x.org:8080/a.b for more", "ratio 3.5:1"}) {
		testing.expectf(t, len(places_in_row(row)) == 0, "%q: no place", row)
	}
}
@(test)
a_project_s_finders_are_read_and_found :: proc(t: ^testing.T) {
	list, problems := finders_parse("# mine\neslint  {file}:{line}:{col}: {kind} {message}\nbad     {line} only\nodd     {file}:{row}\nshell   In {file} line {line}:\n", context.temp_allocator)
	testing.expect_value(t, len(list), 2)
	testing.expect_value(t, len(problems), 2)
	if len(problems) == 2 { testing.expect_value(t, problems[0].line, 3); testing.expect_value(t, problems[1].file, ".plume/finders") }
	ready := finders_ready(list[:], context.temp_allocator)
	ps := places_in_row_with("src/app.ts:12:5: warning Unexpected any. Specify a different type", ready)
	testing.expect_value(t, len(ps), 1)
	if len(ps) == 1 {
		p := ps[0]
		testing.expectf(t, p.path == "src/app.ts" && p.line == 12 && p.col == 5 && p.kind == .Warning && p.message == "Unexpected any. Specify a different type", "%v", p)
	}
	ps = places_in_row_with("In deploy.sh line 7:", ready)
	testing.expect(t, len(ps) == 1 && ps[0].path == "deploy.sh" && ps[0].line == 7 && ps[0].kind == .Error, "shellcheck's row")
	// a row no finder of the project knows: the built-in ones
	ps = places_in_row_with("main.c:3:1: error: expected ';'", ready)
	testing.expect(t, len(ps) == 1 && ps[0].path == "main.c" && ps[0].kind == .Error, "gcc's row, built in")
	// what a pattern escapes is itself: a '.' is a dot, not any character
	src, _, why := finder_regex("{file}.{line}", context.temp_allocator)
	testing.expect(t, why == "" && strings.contains(src, "\\."), src)
}