package plume_text

// Folds and brackets, read from the text alone: a fold is a line and the lines indented under it; a bracket's pair is
// found by counting, within a bound (no parse: the caller says which places are strings and comments, when it knows).

// The lines a scan for a fold's end or a bracket reads at most: a frame or a key never waits on a whole large file.
SCAN_LINES :: 20_000

// The last line of the fold that starts at "line": the lines after it indented deeper (and the blank lines among them,
// not those after the last). ok false: the next line that is not blank is not deeper.
fold_end :: proc(v: ^Version, line_index, tab: int) -> (end: int, ok: bool) {
	n := line_count(v)
	l := line(v, line_index)
	if blank(l) { return line_index, false }
	base, _ := indent_of(l, tab)
	end = line_index
	for i := line_index + 1; i < n && i - line_index < SCAN_LINES; i += 1 {
		s := line(v, i)
		if blank(s) { continue }
		ind, _ := indent_of(s, tab)
		if ind <= base { break }
		end = i
	}
	return end, end > line_index
}

// Whether a fold starts at "line": the next line that is not blank is indented deeper.
fold_starts :: proc(v: ^Version, line_index, tab: int) -> bool {
	l := line(v, line_index)
	if blank(l) { return false }
	base, _ := indent_of(l, tab)
	n := line_count(v)
	for i := line_index + 1; i < n && i - line_index < 64; i += 1 {
		s := line(v, i)
		if blank(s) { continue }
		ind, _ := indent_of(s, tab)
		return ind > base
	}
	return false
}

// The bytes a scan for a bracket's pair reads at most: a line of 30 MB (a minified file) stops it as SCAN_LINES does.
SCAN_BYTES :: 1024 * 1024

// Whether the byte "col" of line "line" is outside the code (in a string, in a comment): its brackets do not count.
Skip :: proc(user: rawptr, line, col: int) -> bool

// The bracket at "p" (or just before it) and its pair. ok false: none there, one that "skip" leaves out, or no pair within
// SCAN_LINES and SCAN_BYTES.
match_bracket :: proc(v: ^Version, p: Pos, skip: Skip = nil, user: rawptr = nil) -> (at, pair: Pos, ok: bool) {
	l := line(v, p.line)
	try :: proc(v: ^Version, l: string, line_index, col: int, skip: Skip, user: rawptr) -> (Pos, bool) {
		if col < 0 || col >= len(l) { return {}, false }
		c := l[col]
		open, close: u8
		forward: bool
		switch c {
		case '(': open, close, forward = '(', ')', true
		case '[': open, close, forward = '[', ']', true
		case '{': open, close, forward = '{', '}', true
		case ')': open, close, forward = ')', '(', false
		case ']': open, close, forward = ']', '[', false
		case '}': open, close, forward = '}', '{', false
		case: return {}, false
		}
		if skip != nil && skip(user, line_index, col) { return {}, false }
		depth := 0
		n := line_count(v)
		li := line_index
		s := l
		i := col
		bytes := 0
		for steps := 0; steps < SCAN_LINES && bytes < SCAN_BYTES; steps += 1 {
			if forward {
				for ; i < len(s) && bytes < SCAN_BYTES; i += 1 {
					bytes += 1
					if s[i] != open && s[i] != close { continue }
					if skip != nil && skip(user, li, i) { continue }
					if s[i] == open { depth += 1 } else { depth -= 1; if depth == 0 { return {li, i}, true } }
				}
				li += 1
				if li >= n { break }
				s = line(v, li)
				i = 0
			} else {
				for ; i >= 0 && bytes < SCAN_BYTES; i -= 1 {
					bytes += 1
					if s[i] != open && s[i] != close { continue }
					if skip != nil && skip(user, li, i) { continue }
					if s[i] == open { depth += 1 } else { depth -= 1; if depth == 0 { return {li, i}, true } }
				}
				li -= 1
				if li < 0 { break }
				s = line(v, li)
				i = len(s) - 1
			}
		}
		return {}, false
	}
	if q, found := try(v, l, p.line, p.col, skip, user); found { return {p.line, p.col}, q, true }
	if q, found := try(v, l, p.line, p.col - 1, skip, user); found { return {p.line, p.col - 1}, q, true }
	return {}, {}, false
}
