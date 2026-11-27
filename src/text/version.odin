// A text as plume holds it: lines in blocks that never change once made, and versions that share them. An edit makes a
// new version with new blocks where it changed and the old ones elsewhere; the version before stays whole. So a worker
// reads a version (a save, a search, the session's copy) while the interface edits the next one, with no lock and no
// copy, and an undo step is a version kept (src/md/data/text.md).
package plume_text

import "base:runtime"
import "core:slice"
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
	afters: [1]Pos
	out = replace_many(v, {{from, to, text}}, afters[:])
	return out, afters[0]
}

// One replacement of a multi-edit.
Edit :: struct {
	from, to: Pos,
	text:     string,
}

// Several replacements at once (one per cursor, every match of a find), all on `v`'s places, in any order; they must
// not overlap (one that starts inside the one before it starts at that one's end). The place after each text put in,
// in the edits' order, is written to `afters` when it is given. One pass: the edits whose blocks meet make one run of new
// blocks, every other block is shared, so 200 000 carets cost the bytes of the blocks they touch, not 200 000 versions.
replace_many :: proc(v: ^Version, edits: []Edit, afters: []Pos = nil) -> ^Version {
	n := len(edits)
	if n == 0 { return retain(v) }
	from := make([]Pos, n, context.temp_allocator)
	to := make([]Pos, n, context.temp_allocator)
	order := make([]int, n, context.temp_allocator)
	for e, i in edits {
		from[i], to[i] = clamp_pos(v, pos_min(e.from, e.to)), clamp_pos(v, pos_max(e.from, e.to))
		order[i] = i
	}
	// (stable: two edits at one place go in the edits' order; the carets give them sorted, so this is a pass)
	sorted := true
	for i in 1 ..< n { if pos_less(from[i], from[i - 1]) { sorted = false; break } }
	if !sorted {
		Order :: struct { from: []Pos }
		context.user_ptr = &Order{from}
		slice.stable_sort_by(order, proc(a, b: int) -> bool { o := (^Order)(context.user_ptr); return pos_less(o.from[a], o.from[b]) })
	}

	blocks := make([dynamic]^Block, 0, len(v.blocks) + 4, context.temp_allocator)
	nb := len(v.blocks)
	shared_upto := 0   // the blocks before it are in "blocks" already
	line_shift := 0    // the lines the runs made so far added (or took)
	k := 0
	for k < n {
		ba, _ := block_of(v, from[order[k]].line)
		ba = max(ba, shared_upto)
		for b in v.blocks[shared_upto:ba] { block_retain(b); append(&blocks, b) }
		bz, _ := block_of(v, to[order[k]].line)
		bz = max(bz, ba)
		kz := k + 1
		for {
			for kz < n {
				b, _ := block_of(v, from[order[kz]].line)
				if b > bz { break }
				e, _ := block_of(v, to[order[kz]].line)
				bz = max(bz, e)
				kz += 1
			}
			// (a small run takes the next block in: deletions leave no dust of tiny blocks)
			size := 0
			for b in ba ..= bz { size += len(v.blocks[b].text) }
			for j in k ..< kz { size += len(edits[order[j]].text) }
			if size >= BLOCK_MERGE || bz + 1 >= nb { break }
			bz += 1
		}

		// the run's text: the blocks' lines with the edits made, then cut into lines and blocks
		run := Run_Writer{b = strings.builder_make(context.temp_allocator)}
		cur := Pos{v.first_line[ba], 0}
		first_new := v.first_line[ba] + line_shift
		for j in k ..< kz {
			i := order[j]
			a, z := from[i], to[i]
			if pos_less(a, cur) { a = cur }
			if pos_less(z, a) { z = a }
			run_between(&run, v, cur, a)
			run_write(&run, edits[i].text)
			if afters != nil { afters[i] = {first_new + run.lines, run.col} }
			cur = z
		}
		last := v.first_line[bz + 1] - 1
		run_between(&run, v, cur, {last, len(line(v, last))})
		lines := strings.split(strings.to_string(run.b), "\n", context.temp_allocator)
		blocks_of(lines, &blocks)
		line_shift += len(lines) - (v.first_line[bz + 1] - v.first_line[ba])
		shared_upto = bz + 1
		k = kz
	}
	for b in v.blocks[shared_upto:] { block_retain(b); append(&blocks, b) }
	return version_make(blocks[:])
}

// A run of new text, with the lines it holds and the bytes since its last line break (the place after a text put in).
@(private = "file")
Run_Writer :: struct {
	b:     strings.Builder,
	lines: int,
	col:   int,
}

@(private = "file")
run_write :: proc(w: ^Run_Writer, s: string) {
	strings.write_string(&w.b, s)
	if i := strings.last_index_byte(s, '\n'); i >= 0 {
		w.lines += strings.count(s, "\n")
		w.col = len(s) - i - 1
	} else {
		w.col += len(s)
	}
}

// The text of `v` from "a" to "z" (a before z), its lines joined by '\n'.
@(private = "file")
run_between :: proc(w: ^Run_Writer, v: ^Version, a, z: Pos) {
	if !pos_less(a, z) { return }
	if a.line == z.line { run_write(w, line(v, a.line)[a.col:z.col]); return }
	run_write(w, line(v, a.line)[a.col:])
	for l in a.line + 1 ..< z.line {
		run_write(w, "\n")
		run_write(w, line(v, l))
	}
	run_write(w, "\n")
	run_write(w, line(v, z.line)[:z.col])
}
