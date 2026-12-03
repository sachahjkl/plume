package plume

// The project's recipes (src/md/features/recipes.md): read from .plume/recipes and from what the project already has
// (justfile, Makefile, package.json, an Odin tool). Reading a text is pure; the files are read by a worker.

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:strings"

// Where a recipe comes from: its command is made from it.
Recipe_Origin :: enum u8 { Plume, Just, Make, Package, Odin_Tool }

Recipe :: struct {
	name:     string,
	words:    string,     // what it does ("": none said)
	origin:   Recipe_Origin,
	dir:      string,     // relative to the project's root ("": the root)
	env:      []string,   // NAME=value
	commands: []string,   // run in order, the first that fails stops the rest
}

// A line of .plume/recipes or .plume/finders that plume does not understand: said with its number, never dropped
// silently.
Recipe_Problem :: struct {
	line: int,      // from 1 (0: the file as a whole)
	what: string,
	file: string,   // ".plume/finders" ("": .plume/recipes)
}

// The recipes of a .plume/recipes text. The strings are slices of `text` or made in `allocator`.
recipes_parse :: proc(text: string, allocator := context.allocator) -> (out: [dynamic]Recipe, problems: [dynamic]Recipe_Problem) {
	out = make([dynamic]Recipe, allocator)
	problems = make([dynamic]Recipe_Problem, allocator)
	commands := make([dynamic]string, context.temp_allocator)
	env := make([dynamic]string, context.temp_allocator)
	current := -1
	close :: proc(out: ^[dynamic]Recipe, current: int, commands, env: ^[dynamic]string, allocator := context.allocator) {
		if current < 0 { return }
		out[current].commands = make([]string, len(commands), allocator)
		copy(out[current].commands, commands[:])
		out[current].env = make([]string, len(env), allocator)
		copy(out[current].env, env[:])
		clear(commands)
		clear(env)
	}
	rest := text
	n := 0
	for line in strings.split_lines_iterator(&rest) {
		n += 1
		l := strings.trim_right(line, " \t\r")
		trimmed := strings.trim_left(l, " \t")
		if trimmed == "" || trimmed[0] == '#' { continue }
		if l[0] == ' ' || l[0] == '\t' {
			if current < 0 { append(&problems, Recipe_Problem{line = n, what = "a command before any recipe"}); continue }
			switch {
			case strings.has_prefix(trimmed, "dir "):
				if len(commands) > 0 { append(&problems, Recipe_Problem{line = n, what = "dir after a command"}); continue }
				out[current].dir = strings.trim_space(trimmed[4:])
			case strings.has_prefix(trimmed, "env "):
				v := strings.trim_space(trimmed[4:])
				if len(commands) > 0 || strings.index_byte(v, '=') <= 0 { append(&problems, Recipe_Problem{line = n, what = "env wants NAME=value, before the commands"}); continue }
				append(&env, v)
			case:
				append(&commands, trimmed)
			}
			continue
		}
		close(&out, current, &commands, &env, allocator)
		name, words := l, ""
		if i := strings.index_any(l, " \t"); i >= 0 { name, words = l[:i], strings.trim_space(l[i:]) }
		if recipe_index(out[:], name) >= 0 { append(&problems, Recipe_Problem{line = n, what = "a second recipe of this name"}) }
		append(&out, Recipe{name = name, words = words, origin = .Plume})
		current = len(out) - 1
	}
	close(&out, current, &commands, &env, allocator)
	for r in out { if len(r.commands) == 0 { append(&problems, Recipe_Problem{line = 0, what = "a recipe with no command"}) } }
	return
}

recipe_index :: proc(list: []Recipe, name: string) -> int {
	for r, i in list { if r.name == name { return i } }
	return -1
}

// just's recipes: a name at a line's start, its parameters, then ':' (not ':='). Private ones (_name), settings and
// attributes are left out; a comment line just above is its words, as just --list shows it.
recipes_of_just :: proc(text: string, out: ^[dynamic]Recipe, allocator := context.allocator) {
	rest := text
	words := ""
	for line in strings.split_lines_iterator(&rest) {
		l := strings.trim_right(line, " \t\r")
		if strings.has_prefix(l, "# ") { words = l[2:]; continue }
		if strings.has_prefix(l, "[") { continue }   // (an attribute keeps the comment above it)
		said := words
		words = ""
		if l == "" || l[0] == ' ' || l[0] == '\t' || l[0] == '#' { continue }
		colon := strings.index_byte(l, ':')
		if colon <= 0 || (colon + 1 < len(l) && l[colon + 1] == '=') { continue }
		head := strings.fields(l[:colon], context.temp_allocator)
		if len(head) == 0 { continue }
		name := strings.trim_prefix(head[0], "@")
		switch name {
		case "set", "export", "alias", "import", "mod": continue
		}
		if name == "" || name[0] == '_' || !recipe_name_like(name) || recipe_index(out[:], name) >= 0 { continue }
		append(out, Recipe{name = strings.clone(name, allocator), words = strings.clone(said, allocator), origin = .Just, commands = recipe_command(allocator, "just", name)})
	}
}

// make's targets a person runs: a name at a line's start then ':' (not ':=' nor '::='), no '%' pattern, no '.SPECIAL',
// no file (a name with '/' or '.'), no variable.
recipes_of_make :: proc(text: string, out: ^[dynamic]Recipe, allocator := context.allocator) {
	rest := text
	for line in strings.split_lines_iterator(&rest) {
		l := strings.trim_right(line, " \t\r")
		if l == "" || l[0] == '\t' || l[0] == ' ' || l[0] == '#' || l[0] == '.' { continue }
		colon := strings.index_byte(l, ':')
		if colon <= 0 || (colon + 1 < len(l) && l[colon + 1] == '=') || strings.contains(l[:colon], "=") { continue }
		for name in strings.fields(l[:colon], context.temp_allocator) {
			if !recipe_name_like(name) || strings.contains_any(name, "%/.$") || recipe_index(out[:], name) >= 0 { continue }
			append(out, Recipe{name = strings.clone(name, allocator), origin = .Make, commands = recipe_command(allocator, "make", name)})
		}
	}
}

// package.json's scripts, run by the package manager its lock file names (`manager`: bun, pnpm, yarn or npm).
recipes_of_package :: proc(text, manager: string, out: ^[dynamic]Recipe, allocator := context.allocator) {
	v, err := json.parse_string(text, allocator = context.temp_allocator)
	if err != nil { return }
	root, ok := v.(json.Object)
	if !ok { return }
	scripts, sok := root["scripts"].(json.Object)
	if !sok { return }
	names := make([dynamic]string, context.temp_allocator)
	for k in scripts { append(&names, k) }
	// (an object has no order once parsed: by name, as npm lists them)
	for i in 1 ..< len(names) { for j := i; j > 0 && names[j] < names[j - 1]; j -= 1 { names[j], names[j - 1] = names[j - 1], names[j] } }
	for k in names {
		if recipe_index(out[:], k) >= 0 { continue }
		said, _ := scripts[k].(json.String)
		append(out, Recipe{name = strings.clone(k, allocator), words = strings.clone(string(said), allocator), origin = .Package, commands = recipe_command(allocator, manager, "run", k)})
	}
}

// An Odin tool's commands, from its `help`: an indented name, then its form and its words (the toolbox's help lists them
// so: "  build      [release|debug]: what it does").
recipes_of_odin_tool :: proc(tool, help: string, out: ^[dynamic]Recipe, allocator := context.allocator) {
	rest := help
	for line in strings.split_lines_iterator(&rest) {
		if !strings.has_prefix(line, "  ") || strings.has_prefix(line, "   ") { continue }
		l := strings.trim_space(line)
		end := strings.index_any(l, " \t")
		name := end < 0 ? l : l[:end]
		if !recipe_name_like(name) || recipe_index(out[:], name) >= 0 { continue }
		said := end < 0 ? "" : strings.trim_space(l[end:])
		if c := strings.index(said, ": "); c >= 0 { said = said[c + 2:] }
		append(out, Recipe{name = strings.clone(name, allocator), words = strings.clone(said, allocator), origin = .Odin_Tool,
			commands = recipe_command(allocator, "odin", "run", strings.concatenate({"tools/", tool}, context.temp_allocator), "--", name)})
	}
}

@(private = "file")
recipe_name_like :: proc(s: string) -> bool {
	if s == "" { return false }
	for c in s { if !(c == '-' || c == '_' || c == ':' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) { return false } }
	return true
}

// One command line of words, each quoted for a POSIX shell where it needs it.
@(private = "file")
recipe_command :: proc(allocator: runtime.Allocator, words: ..string) -> []string {
	b := strings.builder_make(allocator)
	for w, i in words {
		if i > 0 { strings.write_byte(&b, ' ') }
		if strings.contains_any(w, " \t'\"$\\`;&|<>()*?[]#~") {
			strings.write_byte(&b, '\'')
			for c in w { if c == '\'' { strings.write_string(&b, "'\\''") } else { strings.write_rune(&b, c) } }
			strings.write_byte(&b, '\'')
		} else {
			strings.write_string(&b, w)
		}
	}
	out := make([]string, 1, allocator)
	out[0] = strings.to_string(b)
	return out
}
////////////////////////////////
// A project's own finders (.plume/finders: src/md/features/recipes.md)

// What a hole of a finder's pattern is.
Finder_Role :: enum u8 { File, Line, Col, Kind, Message }

Finder :: struct {
	name:    string,
	pattern: string,             // as written: "{file}:{line}: {kind}: {message}"
	source:  string,             // the regular expression made of it
	roles:   []Finder_Role,      // its groups, in order
}

// The finders of a .plume/finders text: a name at the line's start, then the pattern. A pattern without {file} and
// {line}, or with a hole plume does not know, is a problem with its line's number.
finders_parse :: proc(text: string, allocator := context.allocator) -> (out: [dynamic]Finder, problems: [dynamic]Recipe_Problem) {
	out = make([dynamic]Finder, allocator)
	problems = make([dynamic]Recipe_Problem, allocator)
	rest := text
	n := 0
	for line in strings.split_lines_iterator(&rest) {
		n += 1
		l := strings.trim_space(line)
		if l == "" || l[0] == '#' { continue }
		i := strings.index_any(l, " \t")
		if i < 0 { append(&problems, Recipe_Problem{file = ".plume/finders", line = n, what = "a name with no pattern"}); continue }
		name, pattern := l[:i], strings.trim_space(l[i:])
		source, roles, why := finder_regex(pattern, allocator)
		if why != "" { append(&problems, Recipe_Problem{file = ".plume/finders", line = n, what = why}); continue }
		append(&out, Finder{name = name, pattern = pattern, source = source, roles = roles})
	}
	return
}

// A pattern's regular expression: each hole a group, every other character itself (escaped). why: what is wrong ("": none).
finder_regex :: proc(pattern: string, allocator := context.allocator) -> (source: string, roles: []Finder_Role, why: string) {
	b := strings.builder_make(allocator)
	list := make([dynamic]Finder_Role, allocator)
	seen: bit_set[Finder_Role]
	i := 0
	for i < len(pattern) {
		c := pattern[i]
		if c == '{' {
			end := strings.index_byte(pattern[i:], '}')
			if end < 0 { return "", nil, "a { with no }" }
			hole := pattern[i + 1:i + end]
			i += end + 1
			role: Finder_Role
			switch hole {
			case "file":    role = .File;    strings.write_string(&b, `([^\s:()"']+)`)
			case "line":    role = .Line;    strings.write_string(&b, `(\d+)`)
			case "col":     role = .Col;     strings.write_string(&b, `(\d+)`)
			case "kind":    role = .Kind;    strings.write_string(&b, `([A-Za-z]+)`)
			case "message": role = .Message; strings.write_string(&b, `(.*)`)
			case "any":     strings.write_string(&b, `.*?`); continue
			case:           return "", nil, fmt.tprintf("{%s} is no hole (file, line, col, kind, message, any)", hole)
			}
			if role in seen { return "", nil, fmt.tprintf("{%s} twice", hole) }
			seen += {role}
			append(&list, role)
			continue
		}
		if strings.contains_rune(`\.^$|?*+()[]{}`, rune(c)) { strings.write_byte(&b, '\\') }
		strings.write_byte(&b, c)
		i += 1
	}
	if .File not_in seen || .Line not_in seen { return "", nil, "a pattern needs {file} and {line}" }
	return strings.to_string(b), list[:], ""
}

// A {kind}'s word as a place's kind: error, warning, note, info and hint in any case; another word is a note.
finder_kind :: proc(word: string) -> Place_Kind {
	w := strings.to_lower(word, context.temp_allocator)
	switch {
	case strings.has_prefix(w, "err"), strings.has_prefix(w, "fatal"): return .Error
	case strings.has_prefix(w, "warn"):                                return .Warning
	}
	return .Note
}