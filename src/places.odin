package plume

// The places a compiler names in a row of its output (src/md/features/recipes.md, "A place in the output"): a file, a
// line, a column, how bad. Odin's "path(12:5) Error:", gcc's and clang's "path:12:5: error:", Go's, lex's and
// formula's "path:12:5:", rustc's "--> path:12:5", tsc's "path(12,5): error", Python's 'File "path", line 12'. Pure:
// whether the file exists is asked later, on a worker.

import "core:strconv"
import "core:strings"
import "core:text/regex"

Place_Kind :: enum u8 { Other, Error, Warning, Note }

Place :: struct {
	path:      string,      // as written (a slice of the row)
	line, col: int,         // from 1 (col 0: none said)
	kind:      Place_Kind,
	message:   string,      // what follows the kind ("": none)
	from, to:  int,         // the bytes of the row the link covers: the path and its numbers
}

// The places of `row`, in order (a slice of the caller's temporary memory).
places_in_row :: proc(row: string, allocator := context.temp_allocator) -> []Place {
	out := make([dynamic]Place, allocator)
	// Python: File "path", line 12
	if i := strings.index(row, "File \""); i >= 0 {
		start := i + len("File \"")
		if q := strings.index_byte(row[start:], '"'); q > 0 {
			path := row[start:start + q]
			rest := row[start + q + 1:]
			if strings.has_prefix(rest, ", line ") {
				digits := rest[len(", line "):]
				n, used := leading_int(digits)
				if used > 0 {
					append(&out, Place{path = path, line = n, kind = .Error, from = i, to = start + q + 1 + len(", line ") + used})
					return out[:]
				}
			}
		}
	}
	i := 0
	for i < len(row) {
		// a path starts at the row's start, after a space, a quote, '[' or "--> "
		if i > 0 && !strings.contains_rune(" \t\"'[(", rune(row[i - 1])) { i += 1; continue }
		end := path_end(row, i)
		if end <= i { i += 1; continue }
		path := row[i:end]
		if !path_like(path) { i = end; continue }
		line, col, stop, ok := numbers_after(row, end)
		if !ok { i = end; continue }
		kind, message := kind_after(row[stop:])
		append(&out, Place{path = path, line = line, col = col, kind = kind, message = message, from = i, to = stop})
		i = stop
	}
	return out[:]
}

// Where a path that starts at `i` ends: before '(' or before ':' followed by a digit, or at a space. A drive's "C:" is
// part of it.
@(private = "file")
path_end :: proc(row: string, i: int) -> int {
	j := i
	if j + 2 < len(row) && is_letter(row[j]) && row[j + 1] == ':' && (row[j + 2] == '\\' || row[j + 2] == '/') { j += 2 }
	for j < len(row) {
		c := row[j]
		if c == ' ' || c == '\t' || c == '"' || c == '\'' || c == ')' || c == ',' { break }
		if c == '(' { break }
		if c == ':' && j + 1 < len(row) && is_digit(row[j + 1]) { break }
		if c == ':' { break }
		j += 1
	}
	return j
}

// A file's name: it has an extension, a letter after its last dot (not "1.5" nor "12:30").
@(private = "file")
path_like :: proc(p: string) -> bool {
	dot := strings.last_index_byte(p, '.')
	if dot <= 0 || dot == len(p) - 1 { return false }
	slash := max(strings.last_index_byte(p, '/'), strings.last_index_byte(p, '\\'))
	if dot < slash { return false }
	return is_letter(p[dot + 1])
}

// "(12:5)", "(12,5)", ":12:5", ":12": the line and the column after a path, and where they end.
@(private = "file")
numbers_after :: proc(row: string, i: int) -> (line, col, stop: int, ok: bool) {
	if i >= len(row) { return }
	switch row[i] {
	case '(':
		n, used := leading_int(row[i + 1:])
		if used == 0 { return }
		j := i + 1 + used
		if j < len(row) && (row[j] == ':' || row[j] == ',') {
			c, cu := leading_int(row[j + 1:])
			if cu == 0 { return }
			col = c
			j += 1 + cu
		}
		if j >= len(row) || row[j] != ')' { return }
		return n, col, j + 1, true
	case ':':
		n, used := leading_int(row[i + 1:])
		if used == 0 { return }
		j := i + 1 + used
		if j + 1 < len(row) && row[j] == ':' && is_digit(row[j + 1]) {
			c, cu := leading_int(row[j + 1:])
			col = c
			j += 1 + cu
		}
		// (a time "12:30:00" has no path; a number glued to letters is no line)
		if j < len(row) && is_letter(row[j]) { return }
		return n, col, j, true
	}
	return
}

// The kind a compiler says after a place ("error:", "Error:", "warning", "note", "Syntax Error"), and its message.
@(private = "file")
kind_after :: proc(rest: string) -> (kind: Place_Kind, message: string) {
	r := strings.trim_left(rest, " :\t")
	lower := strings.to_lower(r[:min(len(r), 24)], context.temp_allocator)
	words := [?]struct{ w: string, k: Place_Kind }{{"syntax error", .Error}, {"fatal error", .Error}, {"error", .Error}, {"warning", .Warning}, {"note", .Note}, {"help", .Note}}
	for x in words {
		if strings.has_prefix(lower, x.w) {
			m := r[len(x.w):]
			// (tsc: "error TS2304: ...", rustc's code in brackets)
			if c := strings.index_byte(m, ':'); c >= 0 && c < 12 { m = m[c + 1:] }
			return x.k, strings.trim_space(m)
		}
	}
	return .Other, strings.trim_space(r)
}

@(private = "file")
leading_int :: proc(s: string) -> (n, used: int) {
	for used < len(s) && is_digit(s[used]) { used += 1 }
	if used == 0 || used > 9 { return 0, 0 }
	v, _ := strconv.parse_int(s[:used])
	return v, used
}

@(private = "file") is_digit :: proc(c: u8) -> bool { return c >= '0' && c <= '9' }
@(private = "file") is_letter :: proc(c: u8) -> bool { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') }
// A finder made ready on the worker that reads an output: its regular expression compiled.
Finder_Ready :: struct {
	re:    regex.Regular_Expression,
	roles: []Finder_Role,
}

// The finders compiled (a pattern the regex package refuses is left out: finders_parse checked its holes).
finders_ready :: proc(list: []Finder, allocator := context.allocator) -> []Finder_Ready {
	out := make([dynamic]Finder_Ready, allocator)
	for f in list {
		re, err := regex.create(f.source, {}, allocator, context.temp_allocator)
		if err != nil { continue }
		append(&out, Finder_Ready{re = re, roles = f.roles})
	}
	return out[:]
}

finders_ready_destroy :: proc(list: []Finder_Ready, allocator := context.allocator) {
	for f in list { regex.destroy_regex(f.re, allocator) }
	delete(list, allocator)
}

// The places of `row`: the project's finders first (the first that matches), then the built-in ones.
places_in_row_with :: proc(row: string, finders: []Finder_Ready, allocator := context.temp_allocator) -> []Place {
	for f in finders {
		cap, ok := regex.match_and_allocate_capture(f.re, row, context.temp_allocator, context.temp_allocator)
		if !ok { continue }
		p := Place{kind = .Error}
		has_kind := false
		for role, k in f.roles {
			g := k + 1   // (group 0 is the whole match)
			if g >= len(cap.groups) { break }
			v := cap.groups[g]
			switch role {
			case .File:    p.path = v; p.from = cap.pos[g][0]; p.to = cap.pos[g][1]
			case .Line:    p.line, _ = strconv.parse_int(v); p.to = max(p.to, cap.pos[g][1])
			case .Col:     p.col, _ = strconv.parse_int(v); p.to = max(p.to, cap.pos[g][1])
			case .Kind:    p.kind = finder_kind(v); has_kind = true
			case .Message: p.message = strings.trim_space(v)
			}
		}
		// (no {kind}: what a project's finder finds is a problem; say "note" in the row to make it one)
		_ = has_kind
		if p.path == "" || p.line <= 0 { continue }
		out := make([]Place, 1, allocator)
		out[0] = p
		return out
	}
	return places_in_row(row, allocator)
}
