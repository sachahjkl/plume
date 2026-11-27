package plume_text

// A line as the editor's grid shows it: each character takes cells (a tab to the next stop, a wide character two, a
// combining mark none). The editor draws in a monospace face, so a cell is one advance: a place in the line and a point
// on the screen convert by counting cells, with no shaping (src/md/features/editor.md).

import "core:unicode/utf8"

// The cells a character takes outside of tabs.
rune_cells :: proc(r: rune) -> int {
	switch {
	case r < 0x300:                    return 1
	case r >= 0x300 && r < 0x370:      return 0   // combining marks
	case r == 0x200b || r == 0x200c || r == 0x200d || r == 0xfeff: return 0
	case r >= 0xfe00 && r <= 0xfe0f:   return 0   // variation selectors
	case r >= 0x1100 && r <= 0x115f,   // Hangul Jamo
	     r >= 0x2e80 && r <= 0xa4cf,   // CJK, Yi
	     r >= 0xac00 && r <= 0xd7a3,   // Hangul syllables
	     r >= 0xf900 && r <= 0xfaff,
	     r >= 0xfe30 && r <= 0xfe4f,
	     r >= 0xff00 && r <= 0xff60, r >= 0xffe0 && r <= 0xffe6,
	     r >= 0x1f300 && r <= 0x1faff,  // emoji
	     r >= 0x20000 && r <= 0x3fffd:
		return 2
	}
	return 1
}

// The cells from the line's start to byte "col".
cells_at :: proc(s: string, col: int, tab: int) -> int {
	cells := 0
	for r, i in s {
		if i >= col { break }
		cells = advance(cells, r, tab)
	}
	return cells
}

@(private)
advance :: proc(cells: int, r: rune, tab: int) -> int {
	if r == '\t' { return (cells / tab + 1) * tab }
	return cells + rune_cells(r)
}

// The byte of the line nearest to "cells" (a character's middle rounds), and whether the cells fall past its end.
col_at_cells :: proc(s: string, cells: int, tab: int) -> (col: int, past: bool) {
	at := 0
	for r, i in s {
		next := advance(at, r, tab)
		if cells < next {
			// (the nearer edge of the character)
			return cells - at <= next - cells ? i : i + utf8.rune_size(r), false
		}
		at = next
	}
	return len(s), cells > at
}

// The whole line's cells.
line_cells :: proc(s: string, tab: int) -> int { return cells_at(s, len(s), tab) }

// The rows a line wraps into at "width" cells: the byte where each row after the first starts, appended to "starts".
// A row breaks after a space when it can, else at the width. Width <= 0: no wrap.
wrap_starts :: proc(s: string, width, tab: int, starts: ^[dynamic]int) {
	if width <= 0 { return }
	cells, row_start := 0, 0
	space := -1   // the byte after the last space of the row
	for r, i in s {
		next := advance(cells, r, tab)
		if next > width && i > row_start {
			at := space > row_start ? space : i
			append(starts, at)
			row_start = at
			// (the row starts again from the break: its cells are those after it)
			cells = 0
			for r2 in s[at:i] { cells = advance(cells, r2, tab) }
			next = advance(cells, r, tab)
			space = -1
		}
		cells = next
		if r == ' ' || r == '\t' { space = i + 1 }
	}
}

// How many rows the line wraps into (1 at least).
wrap_rows :: proc(s: string, width, tab: int) -> int {
	if width <= 0 || len(s) <= width / 2 { return 1 }   // (a line of few bytes fits: no character is wider than two cells)
	starts := make([dynamic]int, 0, 8, context.temp_allocator)
	wrap_starts(s, width, tab, &starts)
	return len(starts) + 1
}

// The leading whitespace of a line in cells, and its bytes.
indent_of :: proc(s: string, tab: int) -> (cells, bytes: int) {
	for i in 0 ..< len(s) {
		switch s[i] {
		case ' ':  cells += 1
		case '\t': cells = (cells / tab + 1) * tab
		case:      return cells, i
		}
	}
	return cells, len(s)
}

// Whether a line holds only spaces and tabs.
blank :: proc(s: string) -> bool {
	for i in 0 ..< len(s) { if s[i] != ' ' && s[i] != '\t' { return false } }
	return true
}
