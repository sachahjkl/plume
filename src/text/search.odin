package plume_text

// Find in a version: every place a text or a pattern matches, line by line (a match never spans two lines), and the
// replacement of each. Runs on a worker: a version does not change under it, and `stop` ends it early when a newer
// find replaces it.

import "base:runtime"
import "core:mem/virtual"
import "core:strings"
import "core:sync"
import "core:text/regex"
import vm "core:text/regex/virtual_machine"
import "core:unicode"
import "core:unicode/utf8"

Find_Options :: struct {
	needle:     string,
	regex:      bool,   // the needle is a pattern (Odin's core:text/regex: Perl's syntax, no look-around)
	match_case: bool,
	whole_word: bool,
}

Range :: struct {
	from, to: Pos,
}

// At most this many matches are kept: a find of "e" in a large file stays a list the window can hold.
FIND_MAX :: 200_000

Find_Error :: enum u8 {
	None,
	Pattern,   // the pattern does not compile
}

// The groups a pattern's replacement can name: $0 (the whole match) to $9.
GROUPS :: 10

// A pattern compiled once for a find. Holds the regex's memory (heap).
Finder :: struct {
	o:       Find_Options,
	re:      regex.Regular_Expression,
	has_re:  bool,
	groups:  [GROUPS][2]int,   // the last match's groups, by their number ({-1, -1}: the group took no part)
	folded:  string,   // the needle in small ASCII letters, without match_case
	scratch: virtual.Arena,   // a line's passing memory (the folded line, the pattern's machine), let go after it
}

finder_make :: proc(o: Find_Options) -> (f: Finder, err: Find_Error) {
	f.o = o
	_ = virtual.arena_init_growing(&f.scratch)
	if o.regex {
		flags := regex.Flags{.Unicode}
		if !o.match_case { flags += {.Case_Insensitive} }
		re, e := regex.create(o.needle, flags, heap(), context.temp_allocator)
		if e != nil { return f, .Pattern }
		f.re, f.has_re = re, true
	} else if !o.match_case {
		f.folded = ascii_lower(o.needle, heap())
	}
	return f, .None
}

finder_destroy :: proc(f: ^Finder) {
	if f.has_re { regex.destroy_regex(f.re, heap()) }
	delete(f.folded, heap())
	virtual.arena_destroy(&f.scratch)
	f^ = {}
}

// The matches of line `l` (its text `s`), appended as ranges; false once the list is full.
find_in_line :: proc(f: ^Finder, l: int, s: string, out: ^[dynamic]Range) -> bool {
	if f.o.needle == "" { return true }
	scratch := virtual.arena_allocator(&f.scratch)
	mark := virtual.arena_temp_begin(&f.scratch)
	defer virtual.arena_temp_end(mark)
	hay := s
	if !f.o.regex && !f.o.match_case { hay = ascii_lower(s, scratch) }
	m: vm.Machine
	if f.has_re { m = machine_make(f, s, scratch) }
	at := 0
	for at <= len(s) {
		a, z: int
		if f.has_re {
			if !machine_run(f, &m, at, scratch) { break }
			a, z = f.groups[0][0], f.groups[0][1]
		} else {
			needle := f.o.match_case ? f.o.needle : f.folded
			i := strings.index(hay[at:], needle)
			if i < 0 { break }
			a, z = at + i, at + i + len(needle)
		}
		if !f.o.whole_word || word_bounded(s, a, z) {
			if len(out) >= FIND_MAX { return false }
			append(out, Range{{l, a}, {l, z}})
		}
		if z > a { at = z; continue }
		// (an empty match moves on by a character)
		if a >= len(s) { break }
		_, size := utf8.decode_rune_in_string(s[a:])
		at = a + size
	}
	return true
}

// Every match of the version, in order. `stop` (any thread) ends it: what was found so far comes back.
find_all :: proc(v: ^Version, f: ^Finder, out: ^[dynamic]Range, stop: ^bool = nil) {
	n := line_count(v)
	for l in 0 ..< n {
		if stop != nil && l % 1024 == 0 && sync.atomic_load(stop) { return }
		if !find_in_line(f, l, line(v, l), out) { return }
	}
}

// The pattern's machine over a whole line: a match is looked for from a byte of it on, so that `^`, `\b` and the
// groups see the line around it (a match looked for in the rest of the line alone took its start for the line's).
@(private)
machine_make :: proc(f: ^Finder, s: string, scratch: runtime.Allocator) -> vm.Machine {
	m := vm.create(f.re.program, s, scratch)
	m.class_data = f.re.class_data
	return m
}

// The first match at or after byte "at" of the machine's line, its groups in f.groups.
@(private)
machine_run :: proc(f: ^Finder, m: ^vm.Machine, at: int, scratch: runtime.Allocator) -> bool {
	context.allocator = scratch
	// (the machine's state set back as core:text/regex's iterator sets it, from "at")
	threads := max(1, vm.opcode_count(m.code) - 1)
	for i in 0 ..< threads { m.threads[i] = {}; m.next_threads[i] = {} }
	m.top_thread, m.current_rune, m.current_rune_size = 0, 0, 0
	m.string_pointer = at
	saved, ok := vm.run(m, true)
	if !ok || saved == nil { return false }
	for g in 0 ..< GROUPS { f.groups[g] = {saved[2 * g], saved[2 * g + 1]} }
	return f.groups[0][0] >= 0
}

// What replaces the match [from, to) of line "s": the replacement as written, where a pattern's $0 to $9 are its groups
// ($$: a $). The pattern runs again on the line from the match's start, so the groups are those the find saw.
replacement :: proc(f: ^Finder, s: string, from, to: int, with: string, allocator := context.allocator) -> string {
	if !f.has_re || strings.index_byte(with, '$') < 0 { return strings.clone(with, allocator) }
	scratch := virtual.arena_allocator(&f.scratch)
	mark := virtual.arena_temp_begin(&f.scratch)
	defer virtual.arena_temp_end(mark)
	m := machine_make(f, s, scratch)
	ok := machine_run(f, &m, from, scratch) && f.groups[0] == {from, to}
	b := strings.builder_make(allocator)
	for i := 0; i < len(with); i += 1 {
		c := with[i]
		if c == '$' && i + 1 < len(with) {
			d := with[i + 1]
			if d == '$' { strings.write_byte(&b, '$'); i += 1; continue }
			if d >= '0' && d <= '9' {
				g := int(d - '0')
				switch {
				case ok:
					p := f.groups[g]
					if p[0] >= 0 && p[1] >= p[0] && p[1] <= len(s) { strings.write_string(&b, s[p[0]:p[1]]) }
				case g == 0:
					// (no pattern ran: the match is the text found)
					strings.write_string(&b, s[from:to])
				}
				i += 1
				continue
			}
		}
		strings.write_byte(&b, c)
	}
	return strings.to_string(b)
}

// Whether s[a:z] stands alone: no letter, digit or '_' touches it.
@(private)
word_bounded :: proc(s: string, a, z: int) -> bool {
	if a > 0 {
		r, _ := utf8.decode_last_rune_in_string(s[:a])
		if is_word(r) { return false }
	}
	if z < len(s) {
		r, _ := utf8.decode_rune_in_string(s[z:])
		if is_word(r) { return false }
	}
	return true
}

is_word :: proc(r: rune) -> bool { return r == '_' || unicode.is_letter(r) || unicode.is_digit(r) }

// The bytes with A..Z made small; the others as they are (the byte offsets stay those of the text).
ascii_lower :: proc(s: string, allocator := context.allocator) -> string {
	out := make([]u8, len(s), allocator)
	for i in 0 ..< len(s) {
		c := s[i]
		out[i] = c >= 'A' && c <= 'Z' ? c + 32 : c
	}
	return string(out)
}
