// A text as plume holds it: lines in blocks that never change once made, and versions that share them. An edit makes a
// new version with new blocks where it changed and the old ones elsewhere; the version before stays whole. So a worker
// reads a version (a save, a search, the session's copy) while the interface edits the next one, with no lock and no
// copy, and an undo step is a version kept (src/md/data/text.md).
package plume_text

import "base:runtime"
import "core:strings"
import "core:sync"

// A block is cut at about this many bytes, and never inside a line: an edit copies one block or two.
BLOCK_BYTES :: 16 * 1024
// A block smaller than this after an edit takes its next block in: deletions do not leave a dust of tiny blocks.
BLOCK_MERGE :: BLOCK_BYTES / 4

// A place in the text: a line and a byte in it (a UTF-8 boundary).
Pos :: struct {
	line: int,
	col:  int,
}

pos_less :: proc(a, b: Pos) -> bool { return a.line < b.line || (a.line == b.line && a.col < b.col) }
pos_min :: proc(a, b: Pos) -> Pos { return pos_less(b, a) ? b : a }
pos_max :: proc(a, b: Pos) -> Pos { return pos_less(a, b) ? b : a }

// Lines that follow each other, each ended by '\n' in `text` (the model's separator: the file's own ending is the
// Document's). Read by any thread; freed when the last version that holds it goes.
Block :: struct {
	refs:   int,      // the versions that hold it (atomic)
	serial: u64,      // unique for the run: a cache keyed by a block's address checks it (an address is reused once freed)
	text:   []u8,
	starts: []u32,    // where each line starts in text
}

// One state of the text. Freed when its last holder releases it.
Version :: struct {
	refs:       int,        // its holders (atomic): the document, the undo steps, the workers' jobs
	blocks:     []^Block,
	first_line: []int,      // the line each block starts at; one more entry: the line count
	bytes:      int,        // the text's bytes, one '\n' between lines
}

// The blocks made so far (process: any thread makes blocks).
@(private) block_serial: u64

// What the versions and the blocks are made with: the heap's, whatever thread asks (a worker makes them too).
@(private)
heap :: proc() -> runtime.Allocator { return runtime.heap_allocator() }

line_count :: proc(v: ^Version) -> int { return v.first_line[len(v.blocks)] }

// The block that holds line `line` and the line's index in it.
block_of :: proc(v: ^Version, line: int) -> (b, k: int) {
	lo, hi := 0, len(v.blocks) - 1
	for lo < hi {
		mid := (lo + hi + 1) / 2
		if v.first_line[mid] <= line { lo = mid } else { hi = mid - 1 }
	}
	return lo, line - v.first_line[lo]
}

block_line :: proc(b: ^Block, k: int) -> string {
	start := int(b.starts[k])
	end := k + 1 < len(b.starts) ? int(b.starts[k + 1]) : len(b.text)
	return string(b.text[start:end - 1])
}

// A line's text, without its ending. The bytes are the version's: they live as long as it is held.
line :: proc(v: ^Version, index: int) -> string {
	b, k := block_of(v, clamp(index, 0, line_count(v) - 1))
	return block_line(v.blocks[b], k)
}

// The last place of the text.
end_pos :: proc(v: ^Version) -> Pos {
	n := line_count(v) - 1
	return {n, len(line(v, n))}
}

// `p` moved inside the text: a line that exists, a byte of it, on a character's start.
clamp_pos :: proc(v: ^Version, p: Pos) -> Pos {
	if p.line < 0 { return {0, 0} }
	n := line_count(v)
	if p.line >= n { return end_pos(v) }
	l := line(v, p.line)
	c := clamp(p.col, 0, len(l))
	for c > 0 && c < len(l) && (l[c] & 0xc0) == 0x80 { c -= 1 }
	return {p.line, c}
}

retain :: proc(v: ^Version) -> ^Version {
	if v != nil { sync.atomic_add(&v.refs, 1) }
	return v
}

// Lets `v` go: its blocks too when it was their last holder. Any thread.
release :: proc(v: ^Version) {
	if v == nil || sync.atomic_sub(&v.refs, 1) > 1 { return }
	for b in v.blocks { block_release(b) }
	delete(v.blocks, heap())
	delete(v.first_line, heap())
	free(v, heap())
}

block_retain :: proc(b: ^Block) { sync.atomic_add(&b.refs, 1) }

block_release :: proc(b: ^Block) {
	if sync.atomic_sub(&b.refs, 1) > 1 { return }
	delete(b.text, heap())
	delete(b.starts, heap())
	free(b, heap())
}

// A block of these lines, held once.
@(private)
block_make :: proc(lines: []string) -> ^Block {
	size := 0
	for l in lines { size += len(l) + 1 }
	b := new(Block, heap())
	b.refs = 1
	b.serial = sync.atomic_add(&block_serial, 1) + 1
	b.text = make([]u8, size, heap())
	b.starts = make([]u32, len(lines), heap())
	at := 0
	for l, i in lines {
		b.starts[i] = u32(at)
		copy(b.text[at:], l)
		at += len(l)
		b.text[at] = '\n'
		at += 1
	}
	return b
}

// The lines cut into blocks of about BLOCK_BYTES, appended to `out`.
@(private)
blocks_of :: proc(lines: []string, out: ^[dynamic]^Block) {
	start, size := 0, 0
	for l, i in lines {
		size += len(l) + 1
		if size >= BLOCK_BYTES || i == len(lines) - 1 {
			append(out, block_make(lines[start:i + 1]))
			start, size = i + 1, 0
		}
	}
}

@(private)
version_make :: proc(blocks: []^Block) -> ^Version {
	v := new(Version, heap())
	v.refs = 1
	v.blocks = make([]^Block, len(blocks), heap())
	copy(v.blocks, blocks)
	v.first_line = make([]int, len(blocks) + 1, heap())
	n, bytes := 0, 0
	for b, i in blocks {
		v.first_line[i] = n
		n += len(b.starts)
		bytes += len(b.text)
	}
	v.first_line[len(blocks)] = n
	v.bytes = max(bytes - 1, 0)
	return v
}

// A version of `text`, its lines cut at '\n' (a '\r' is a byte like another: the decoder took the file's endings
// off). Held once: the caller releases it.
from_text :: proc(text: string) -> ^Version {
	lines := make([dynamic]string, 0, strings.count(text, "\n") + 1, heap())
	defer delete(lines)
	rest := text
	for {
		i := strings.index_byte(rest, '\n')
		if i < 0 { append(&lines, rest); break }
		append(&lines, rest[:i])
		rest = rest[i + 1:]
	}
	blocks := make([dynamic]^Block, heap())
	defer delete(blocks)
	blocks_of(lines[:], &blocks)
	return version_make(blocks[:])
}

// The text between two places, lines joined by '\n'.
text_between :: proc(v: ^Version, from, to: Pos, allocator := context.allocator) -> string {
	a, z := clamp_pos(v, pos_min(from, to)), clamp_pos(v, pos_max(from, to))
	if a.line == z.line { return strings.clone(line(v, a.line)[a.col:z.col], allocator) }
	b := strings.builder_make(allocator)
	strings.write_string(&b, line(v, a.line)[a.col:])
	for l in a.line + 1 ..< z.line {
		strings.write_byte(&b, '\n')
		strings.write_string(&b, line(v, l))
	}
	strings.write_byte(&b, '\n')
	strings.write_string(&b, line(v, z.line)[:z.col])
	return strings.to_string(b)
}

// The whole text, its lines joined by `ending`.
whole_text :: proc(v: ^Version, ending: string, allocator := context.allocator) -> []u8 {
	out := make([dynamic]u8, 0, v.bytes + max(len(ending) - 1, 0) * line_count(v), allocator)
	first := true
	for b in v.blocks {
		for k in 0 ..< len(b.starts) {
			if !first { append(&out, ending) }
			first = false
			append(&out, block_line(b, k))
		}
	}
	return out[:]
}

// A new version: the text between two places replaced by `text` ('\n' breaks its lines), and the place after the
// text put in. `v` stays as it was; the new version shares its blocks outside the change. Held once.
replace :: proc(v: ^Version, from, to: Pos, text: string) -> (out: ^Version, after: Pos) {
	a, z := clamp_pos(v, pos_min(from, to)), clamp_pos(v, pos_max(from, to))
	ba, _ := block_of(v, a.line)
	bz, _ := block_of(v, z.line)
	// (a small block after the change is taken in: the blocks stay of a size)
	size := len(text)
	for i in ba ..= bz { size += len(v.blocks[i].text) }
	for size < BLOCK_MERGE && bz + 1 < len(v.blocks) {
		bz += 1
		size += len(v.blocks[bz].text)
	}
	first := v.first_line[ba]
	last := v.first_line[bz + 1]   // (one past)

	lines := make([dynamic]string, context.temp_allocator)
	for l in first ..< a.line { append(&lines, line(v, l)) }
	joined := strings.concatenate({line(v, a.line)[:a.col], text, line(v, z.line)[z.col:]}, context.temp_allocator)
	put := strings.split(joined, "\n", context.temp_allocator)
	append(&lines, ..put)
	for l in z.line + 1 ..< last { append(&lines, line(v, l)) }

	nl := strings.count(text, "\n")
	after.line = a.line + nl
	after.col = nl == 0 ? a.col + len(text) : len(text) - strings.last_index_byte(text, '\n') - 1

	blocks := make([dynamic]^Block, 0, len(v.blocks) + 4, context.temp_allocator)
	for b in v.blocks[:ba] { sync.atomic_add(&b.refs, 1); append(&blocks, b) }
	blocks_of(lines[:], &blocks)
	for b in v.blocks[bz + 1:] { sync.atomic_add(&b.refs, 1); append(&blocks, b) }
	return version_make(blocks[:]), after
}

// One replacement of a multi-edit.
Edit :: struct {
	from, to: Pos,
	text:     string,
}

// Several replacements at once (one per cursor, every match of a find), all on `v`'s places, in any order; they must
// not overlap. The place after each text put in, in the edits' order, is written to `afters` when it is given.
replace_many :: proc(v: ^Version, edits: []Edit, afters: []Pos = nil) -> ^Version {
	order := make([]int, len(edits), context.temp_allocator)
	for i in 0 ..< len(order) { order[i] = i }
	for i in 1 ..< len(order) {
		for j := i; j > 0 && pos_less(edits[order[j]].from, edits[order[j - 1]].from); j -= 1 { order[j], order[j - 1] = order[j - 1], order[j] }
	}
	// In the text's order: each edit's places moved by the ones before it. Lines move by the lines they added; on the
	// line an edit ended on, the columns after its end move to after its text.
	cur := retain(v)
	line_shift := 0
	shift_line, col_shift := -1, 0   // (shift_line: the original line whose columns move; col_shift: by how much)
	for i in order {
		e := edits[i]
		from, to := pos_min(e.from, e.to), pos_max(e.from, e.to)
		moved_from, moved_to := from, to
		if from.line == shift_line { moved_from.col += col_shift }
		if to.line == shift_line { moved_to.col += col_shift }
		moved_from.line += line_shift
		moved_to.line += line_shift
		next, after := replace(cur, moved_from, moved_to, e.text)
		release(cur)
		cur = next
		if afters != nil { afters[i] = after }
		line_shift += strings.count(e.text, "\n") - (to.line - from.line)
		shift_line, col_shift = to.line, after.col - to.col
	}
	return cur
}
