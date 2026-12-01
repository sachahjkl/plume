package plume

// The rows of a view against its document's version, with no window.

import "base:runtime"
import "core:math"
import "core:strings"
import "core:testing"
import text "text"

// A folded line's dots sit inside their box, centred in it, whatever the font's size.
@(test)
the_fold_marker_centres_its_dots :: proc(t: ^testing.T) {
	for size in ([]f32{10, 13, 16, 24}) {
		cell, lh := size * 0.6, math.round(size * 1.5)
		box, dots := fold_marker(100, 40, cell, lh, size)
		box_mid := (box.min + box.max) * 0.5
		dots_mid := (dots[0].min + dots[2].max) * 0.5
		testing.expectf(t, abs(dots_mid.x - box_mid.x) <= 1 && abs(dots_mid.y - box_mid.y) <= 1, "size %v: the dots at %v, the box's middle at %v", size, dots_mid, box_mid)
		for d in dots {
			testing.expectf(t, d.min.x >= box.min.x && d.max.x <= box.max.x && d.min.y >= box.min.y && d.max.y <= box.max.y, "size %v: a dot %v in the box %v", size, d, box)
		}
	}
}

// The margin draws after the build: an edit or a reload made in between gives the document a version with more blocks
// than the rows the build counted. A row asked then is of the new version, not a read past the old count.
@(test)
rows_follow_a_version_that_grows :: proc(t: ^testing.T) {
	d := new(Doc, runtime.heap_allocator())
	defer { view_destroy(&d.view); doc_destroy(d) }
	small := text.from_text("one\ntwo\nthree\n")
	doc_set_version(d, small, true)
	text.release(small)
	view_prepare(d, 0, 4)

	b: strings.Builder
	strings.builder_init(&b, context.temp_allocator)
	for _ in 0 ..< 20_000 { strings.write_string(&b, "a line of text that fills the blocks\n") }
	large := text.from_text(strings.to_string(b))
	doc_set_version(d, large, true)
	text.release(large)
	testing.expect(t, len(d.version.blocks) > 2, "the large text is several blocks")

	// (no view_prepare: as the margin's draw after an edit in the build)
	line, sub := line_of_vrow(d, 2)
	testing.expect_value(t, line, 2)
	testing.expect_value(t, sub, 0)
	line, sub = line_of_vrow(d, 15_000)
	testing.expect_value(t, line, 15_000)
	testing.expect_value(t, urow_of_line(d, 19_999), 19_999)
	testing.expect_value(t, d.view.visible, 20_001)
}

// The same, read first through a line's row (a fold's or a peek's place): an index into the prefix, not a slice of it.
@(test)
a_line_s_row_follows_a_version_that_grows :: proc(t: ^testing.T) {
	d := new(Doc, runtime.heap_allocator())
	defer { view_destroy(&d.view); doc_destroy(d) }
	small := text.from_text("one\ntwo\nthree\n")
	doc_set_version(d, small, true)
	text.release(small)
	view_prepare(d, 0, 4)

	b: strings.Builder
	strings.builder_init(&b, context.temp_allocator)
	for _ in 0 ..< 20_000 { strings.write_string(&b, "a line of text that fills the blocks\n") }
	large := text.from_text(strings.to_string(b))
	doc_set_version(d, large, true)
	text.release(large)

	testing.expect_value(t, urow_of_line(d, 15_000), 15_000)
}
