package plume

// Where each line of a document stands in its view: its rows (one, or more when lines wrap) and the lines folds hide.
// The counts are kept per block of the text (text.Block): a block never changes, so its rows and its colours stay right
// for every version that holds it, and an edit makes only its own blocks count again. A frame reads the counts; it
// counts the blocks in view that have none yet, a few at a time, and takes every other block as one row per line
// until it comes into view (src/md/features/editor.md, "Rows").

import "base:runtime"
import "core:slice"
import syntax "gt:syntax"
import text "text"

// What the view knows of a block.
Block_Info :: struct {
	block:  ^text.Block,      // held while it is in the cache: its address is not reused
	serial: u64,
	rows:   []u32,            // the rows up to and with each line (wrapped); nil: not counted, one row per line
	spans:  [][]syntax.Span,  // the colours of each line; nil: not coloured yet
	asked:  bool,             // a worker colours it
	widest: int,              // the cells of its widest line (measured: once, when it first comes into view)
	measured: bool,
}

// A fold: the lines after "line" up to "end" are hidden.
Fold :: struct {
	line, end: int,
}

// The rows a fold hides, in the rows of the text with no fold.
@(private = "file")
Fold_Rows :: struct { start, count: int }

// A document's view: the cache of its blocks and what was counted from it.
Doc_View :: struct {
	cache:      map[^text.Block]^Block_Info,
	wrap:       int,          // the cells a row holds (0: lines do not wrap)
	tab:        int,
	language:   string,       // the label of the language the spans are of
	prefix:     [dynamic]int, // the unfolded rows before each block, then the total
	made_for:   u64,          // the revision the prefix is of
	dirty:      bool,         // a block was counted since: the prefix is made again
	folds:      [dynamic]Fold_Rows,
	visible:    int,          // the rows shown: the total less what the folds hide
	max_cells:  int,          // the widest line drawn so far (the width of the content without wrap)
	box_key:    u64,          // the scroll box of the text, as last built (its offset is the gutter's)
	// a change's peek (git.odin): rows put between the lines before line peek_at (-1: none), at the row shown peek_v
	peek_at:    int,
	peek_rows:  int,
	peek_v:     int,
	gutter_w:   f32,          // the margin's width, as last built (the find bar starts at the text's column)
	ticks:      [dynamic]Tick,   // the matches' and the changes' places on the scroll bar (made when they move)
	ticks_for:  [4]u64,
	cell:       f32,          // a cell's width and a row's height in pixels, as last built
	line_h:     f32,
	pad:        f32,
	blink_from: f64,          // the caret shows from this time on, then blinks
	drag:       Drag,         // a press of the pointer in the text, until its release
	hover_mark: int,          // the line whose change the margin's preview shows (-1: none)
	colours:    u64,          // moves when colours come or go (what reads them, the bracket's pair, is found again)
	bracket:    Bracket_Found,   // the caret's bracket and its pair, found once per text, caret and colours
}

Bracket_Found :: struct {
	revision:  u64,
	head:      text.Pos,
	colours:   u64,
	at, pair:  text.Pos,
	ok:        bool,
}

Drag :: enum u8 { None, Text, Word, Line, Column }

view_destroy :: proc(v: ^Doc_View) {
	context.allocator = runtime.heap_allocator()
	for _, info in v.cache { info_free(info) }
	delete(v.cache)
	delete(v.prefix)
	delete(v.folds)
	delete(v.ticks)
	delete(v.language)
}

@(private = "file")
info_free :: proc(info: ^Block_Info) {
	context.allocator = runtime.heap_allocator()
	delete(info.rows)
	spans_free(info.spans)
	text.block_release(info.block)
	free(info)
}

spans_free :: proc(spans: [][]syntax.Span) {
	context.allocator = runtime.heap_allocator()
	for s in spans { delete(s) }
	delete(spans)
}

// The cache's entry of a block, made when it has none.
info_of :: proc(v: ^Doc_View, b: ^text.Block) -> ^Block_Info {
	if info, ok := v.cache[b]; ok && info.serial == b.serial { return info }
	context.allocator = runtime.heap_allocator()
	if old, ok := v.cache[b]; ok { info_free(old) }
	info := new(Block_Info)
	text.block_retain(b)
	info^ = {block = b, serial = b.serial}
	v.cache[b] = info
	return info
}

// The view made ready for a build of "d": the wrap and the tab of this build, the colours of its language, the prefix
// of its version. What changed only empties what it touches.
view_prepare :: proc(d: ^Doc, wrap, tab: int) {
	v := &d.view
	context.allocator = runtime.heap_allocator()
	if v.wrap != wrap || v.tab != tab {
		v.wrap, v.tab = wrap, tab
		v.max_cells = 0
		for _, info in v.cache { delete(info.rows); info.rows = nil; info.measured, info.widest = false, 0 }
		v.dirty = true
	}
	label := d.has_language ? d.language.label : ""
	if v.language != label {
		delete(v.language)
		v.language = string_clone(label)
		for _, info in v.cache { spans_free(info.spans); info.spans = nil; info.asked = false }
		v.colours += 1
	}
	if v.made_for != d.revision || v.dirty || len(v.prefix) == 0 { view_count(d) }
}

@(private = "file")
string_clone :: proc(s: string) -> string {
	out := make([]u8, len(s))
	copy(out, s)
	return string(out)
}

// The prefix and the folds' rows, from the counts the cache holds: a pass over the blocks (not their lines), when the
// version or a count changed.
@(private = "file")
view_count :: proc(d: ^Doc) {
	v := &d.view
	ver := d.version
	clear(&v.prefix)
	total := 0
	for b in ver.blocks {
		append(&v.prefix, total)
		n := len(b.starts)
		if v.wrap > 0 {
			if info, ok := v.cache[b]; ok && info.serial == b.serial && info.rows != nil { n = int(info.rows[len(info.rows) - 1]) }
		}
		total += n
	}
	append(&v.prefix, total)
	// the cache keeps the blocks of this version, and a few more (an undo comes back to them)
	if len(v.cache) > 2 * len(ver.blocks) + 64 { cache_trim(d) }
	clear(&v.folds)
	hidden := 0
	for f in d.folds {
		if f.line >= text.line_count(ver) { continue }
		start := urow_of_line(d, f.line + 1)
		end := urow_of_line(d, min(f.end + 1, text.line_count(ver)))
		if f.end + 1 >= text.line_count(ver) { end = total }
		if end > start {
			append(&v.folds, Fold_Rows{start, end - start})
			hidden += end - start
		}
	}
	v.visible = max(total - hidden, 1)
	if v.peek_rows > 0 {
		n := text.line_count(ver)
		v.peek_v = folded_vrow(d, v.peek_at >= n ? total : urow_of_line(d, v.peek_at))
		v.visible += v.peek_rows
	}
	v.made_for, v.dirty = d.revision, false
}

@(private = "file")
cache_trim :: proc(d: ^Doc) {
	v := &d.view
	keep := make(map[^text.Block]bool, len(d.version.blocks), context.temp_allocator)
	for b in d.version.blocks { keep[b] = true }
	gone := make([dynamic]^text.Block, context.temp_allocator)
	for b, info in v.cache { if !keep[b] { append(&gone, b); info_free(info) } }
	for b in gone { delete_key(&v.cache, b) }
}

// The rows of a block's line k: counted when it is, else one.
@(private = "file")
rows_before :: proc(v: ^Doc_View, b: ^text.Block, k: int) -> int {
	if v.wrap > 0 {
		if info, ok := v.cache[b]; ok && info.serial == b.serial && info.rows != nil { return k == 0 ? 0 : int(info.rows[k - 1]) }
	}
	return k
}

// The row of the text with no fold where a line starts.
urow_of_line :: proc(d: ^Doc, line: int) -> int {
	v := &d.view
	n := text.line_count(d.version)
	if line >= n { return v.prefix[len(v.prefix) - 1] }
	b, k := text.block_of(d.version, max(line, 0))
	return v.prefix[b] + rows_before(v, d.version.blocks[b], k)
}

// The line at a row of the text with no fold, and the row of the line it is.
line_of_urow :: proc(d: ^Doc, urow: int) -> (line, sub: int) {
	v := &d.view
	ver := d.version
	total := v.prefix[len(v.prefix) - 1]
	if urow >= total { n := text.line_count(ver) - 1; return n, 0 }
	if urow <= 0 { return 0, 0 }
	// (the last block whose first row is at or before it)
	b := max(0, slice_last_le(v.prefix[:len(ver.blocks)], urow))
	blk := ver.blocks[b]
	r := urow - v.prefix[b]
	if v.wrap > 0 {
		if info, ok := v.cache[blk]; ok && info.serial == blk.serial && info.rows != nil {
			k, _ := slice.binary_search_by(info.rows, u32(r), proc(a, b: u32) -> slice.Ordering { return a <= b ? .Less : .Greater })
			k = min(k, len(info.rows) - 1)
			before := k == 0 ? 0 : int(info.rows[k - 1])
			return ver.first_line[b] + k, r - before
		}
	}
	return ver.first_line[b] + min(r, len(blk.starts) - 1), 0
}

@(private = "file")
slice_last_le :: proc(a: []int, x: int) -> int {
	lo, hi := 0, len(a) - 1
	for lo < hi {
		mid := (lo + hi + 1) / 2
		if a[mid] <= x { lo = mid } else { hi = mid - 1 }
	}
	return lo
}

// The row shown of a row of the text with no fold (a row a fold hides: its fold's line's last row).
vrow_of_urow :: proc(d: ^Doc, urow: int) -> int {
	out := folded_vrow(d, urow)
	if v := &d.view; v.peek_rows > 0 && out >= v.peek_v { out += v.peek_rows }
	return out
}

// The row of a row of the text with no fold, folds counted, a peek not.
@(private = "file")
folded_vrow :: proc(d: ^Doc, urow: int) -> int {
	out := urow
	for f in d.view.folds {
		if urow >= f.start + f.count { out -= f.count; continue }
		if urow >= f.start { out -= urow - f.start + 1; break }
		break
	}
	return out
}

urow_of_vrow :: proc(d: ^Doc, vrow: int) -> int {
	u := vrow
	// (a row of a peek is the row before it: a press there goes to the line it follows)
	if v := &d.view; v.peek_rows > 0 && u >= v.peek_v {
		u = u < v.peek_v + v.peek_rows ? max(v.peek_v - 1, 0) : u - v.peek_rows
	}
	for f in d.view.folds {
		if f.start <= u { u += f.count } else { break }
	}
	return u
}

// A line's first row shown.
vrow_of_line :: proc(d: ^Doc, line: int) -> int { return vrow_of_urow(d, urow_of_line(d, line)) }

// The line and the row of it that a row shown is.
line_of_vrow :: proc(d: ^Doc, vrow: int) -> (line, sub: int) { return line_of_urow(d, urow_of_vrow(d, vrow)) }

// The rows of the blocks from line "first" to "last" counted, when lines wrap and they are not (a block of a few
// thousand bytes each). True when one was: the prefix is made again at the next build.
view_count_blocks :: proc(d: ^Doc, first, last: int) -> bool {
	v := &d.view
	if v.wrap <= 0 { return false }
	ver := d.version
	bf, _ := text.block_of(ver, first)
	bl, _ := text.block_of(ver, last)
	counted := false
	for b in bf ..= bl {
		blk := ver.blocks[b]
		info := info_of(v, blk)
		if info.rows != nil { continue }
		info.rows = make([]u32, len(blk.starts), runtime.heap_allocator())
		total := 0
		for k in 0 ..< len(blk.starts) {
			total += text.wrap_rows(text.block_line(blk, k), v.wrap, v.tab)
			info.rows[k] = u32(total)
		}
		counted = true
	}
	if counted { v.dirty = true }
	return counted
}

// The widest line of the blocks from line "first" to "last", measured once per block: the width the text scrolls to
// when lines do not wrap (a frame draws a row only as far as the view's edge).
view_measure_blocks :: proc(d: ^Doc, first, last: int) {
	v := &d.view
	ver := d.version
	bf, _ := text.block_of(ver, first)
	bl, _ := text.block_of(ver, last)
	for b in bf ..= bl {
		info := info_of(v, ver.blocks[b])
		if !info.measured {
			for k in 0 ..< len(info.block.starts) { info.widest = max(info.widest, text.line_cells(text.block_line(info.block, k), v.tab)) }
			info.measured = true
		}
		v.max_cells = max(v.max_cells, info.widest)
	}
}

// The byte where each row of a line starts (the first is 0), for the line drawn or a place found.
row_starts :: proc(d: ^Doc, s: string, allocator := context.temp_allocator) -> []int {
	starts := make([dynamic]int, 0, 4, allocator)
	append(&starts, 0)
	if d.view.wrap > 0 { text.wrap_starts(s, d.view.wrap, d.view.tab, &starts) }
	return starts[:]
}

// Whether a line is hidden by a fold.
line_hidden :: proc(d: ^Doc, line: int) -> bool {
	for f in d.folds { if line > f.line && line <= f.end { return true } }
	return false
}

// The fold that starts at a line (-1: none).
fold_at :: proc(d: ^Doc, line: int) -> int {
	for f, i in d.folds { if f.line == line { return i } }
	return -1
}

// The folds moved with the edits made on the version before them: an edit above moves them by the lines it adds or
// takes; an edit inside one opens it.
folds_follow :: proc(d: ^Doc, edits: []text.Edit) {
	if len(d.folds) == 0 { return }
	kept := 0
	for f in d.folds {
		shift := 0
		touched := false
		for e in edits {
			lo, hi := text.pos_min(e.from, e.to), text.pos_max(e.from, e.to)
			switch {
			case hi.line < f.line:
				shift += count_newlines(e.text) - (hi.line - lo.line)
			case lo.line > f.end:
			// (an edit on the fold's own line that breaks no line keeps it; one in the hidden lines opens it)
			case lo.line == f.line && hi.line == f.line && count_newlines(e.text) == 0:
			case:
				touched = true
			}
		}
		if touched { continue }
		d.folds[kept] = {f.line + shift, f.end + shift}
		kept += 1
	}
	resize(&d.folds, kept)
}

@(private = "file")
count_newlines :: proc(s: string) -> int {
	n := 0
	for i in 0 ..< len(s) { if s[i] == '\n' { n += 1 } }
	return n
}

// Folds or unfolds the block at a line (by its indentation). True when something changed.
fold_toggle :: proc(d: ^Doc, line: int) -> bool {
	if i := fold_at(d, line); i >= 0 {
		ordered_remove(&d.folds, i)
		d.revision += 1
		return true
	}
	end, ok := text.fold_end(d.version, line, max(d.view.tab, 1))
	if !ok { return false }
	// (a fold inside it goes: the outer one hides it)
	kept := 0
	for f in d.folds {
		if f.line > line && f.line <= end { continue }
		d.folds[kept] = f
		kept += 1
	}
	resize(&d.folds, kept)
	append(&d.folds, Fold{line, end})
	slice.sort_by(d.folds[:], proc(a, b: Fold) -> bool { return a.line < b.line })
	d.revision += 1
	// (a caret in what is hidden comes to the fold's line)
	for &s in d.sels {
		if s.head.line > line && s.head.line <= end { s.head = {line, len(text.line(d.version, line))} }
		if s.anchor.line > line && s.anchor.line <= end { s.anchor = s.head }
	}
	return true
}

folds_clear :: proc(d: ^Doc) {
	if len(d.folds) == 0 { return }
	clear(&d.folds)
	d.revision += 1
}
