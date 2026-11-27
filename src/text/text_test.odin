package plume_text

import "core:fmt"
import "core:strings"
import "core:testing"

@(private = "file")
whole :: proc(v: ^Version) -> string { return string(whole_text(v, "\n", context.temp_allocator)) }

@(test)
a_text_comes_back_whole_across_blocks :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 5000 { fmt.sbprintf(&b, "line %d with some words to fill a block\n", i) }
	text := strings.to_string(b)
	v := from_text(text)
	defer release(v)
	testing.expect(t, len(v.blocks) > 4, "several blocks")
	testing.expect_value(t, line_count(v), 5001)   // (the text ends with '\n': an empty last line)
	testing.expect_value(t, line(v, 1234), "line 1234 with some words to fill a block")
	testing.expect_value(t, line(v, 5000), "")
	testing.expect_value(t, whole(v), text)
	testing.expect_value(t, v.bytes, len(text))
}

@(test)
an_edit_leaves_the_version_before_whole :: proc(t: ^testing.T) {
	v := from_text("alpha\nbeta\ngamma")
	defer release(v)
	w, after := replace(v, {1, 1}, {2, 2}, "X\nY")
	defer release(w)
	testing.expect_value(t, whole(w), "alpha\nbX\nYmma")
	testing.expect_value(t, after, Pos{2, 1})
	testing.expect_value(t, whole(v), "alpha\nbeta\ngamma")
	u, _ := replace(w, {0, 0}, end_pos(w), "")
	defer release(u)
	testing.expect_value(t, line_count(u), 1)
	testing.expect_value(t, whole(u), "")
}

@(test)
edits_in_a_large_text_share_its_blocks :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 20000 { fmt.sbprintf(&b, "%d\n", i) }
	v := from_text(strings.to_string(b))
	defer release(v)
	w, _ := replace(v, {10000, 0}, {10000, 0}, "new ")
	defer release(w)
	shared := 0
	for x in w.blocks { for y in v.blocks { if x == y { shared += 1 } } }
	testing.expect(t, shared >= len(v.blocks) - 2, "only the block that changed is new")
	testing.expect_value(t, line(w, 10000), "new 10000")
	testing.expect_value(t, line(v, 10000), "10000")
}

@(test)
many_cursors_type_at_once :: proc(t: ^testing.T) {
	v := from_text("ab ab\nab")
	defer release(v)
	edits := []Edit{{{0, 0}, {0, 0}, "<"}, {{0, 3}, {0, 3}, "<"}, {{1, 0}, {1, 0}, "<\n"}, {{0, 5}, {0, 5}, ">>"}}
	afters := make([]Pos, len(edits), context.temp_allocator)
	w := replace_many(v, edits, afters)
	defer release(w)
	testing.expect_value(t, whole(w), "<ab <ab>>\n<\nab")
	testing.expect_value(t, afters[0], Pos{0, 1})
	testing.expect_value(t, afters[1], Pos{0, 5})
	testing.expect_value(t, afters[3], Pos{0, 9})
	testing.expect_value(t, afters[2], Pos{2, 0})
	// a deletion on each line
	d := replace_many(w, {{{0, 0}, {0, 1}, ""}, {{0, 4}, {0, 5}, ""}, {{1, 0}, {1, 1}, ""}})
	defer release(d)
	testing.expect_value(t, whole(d), "ab ab>>\n\nab")
}

@(test)
encodings_and_endings_are_found_and_kept :: proc(t: ^testing.T) {
	Case :: struct { bytes: []u8, text: string, enc: Encoding, ending: Ending }
	cases := []Case{
		{transmute([]u8)string("a\nb\n"), "a\nb\n", .Utf8, .Lf},
		{transmute([]u8)string("\xef\xbb\xbfé\r\nx\r\n"), "é\nx\n", .Utf8_Bom, .Crlf},
		{{0xff, 0xfe, 'h', 0, 0xe9, 0, '\r', 0, '\n', 0, 0x3d, 0xd8, 0x00, 0xde}, "hé\n😀", .Utf16_Le, .Crlf},
		{{0xfe, 0xff, 0, 'h', 0, '\n', 0, 'i'}, "h\ni", .Utf16_Be, .Lf},
		{{'c', 'a', 'f', 0xe9, '\n'}, "café\n", .Latin1, .Lf},
	}
	for c in cases {
		text, enc, ending, err := decode(c.bytes, context.temp_allocator)
		testing.expect_value(t, err, Decode_Error.None)
		testing.expect_value(t, text, c.text)
		testing.expect_value(t, enc, c.enc)
		testing.expect_value(t, ending, c.ending)
		// written back, byte for byte
		v := from_text(text)
		joined := whole_text(v, ending_text(ending), context.temp_allocator)
		release(v)
		back := encode(joined, enc, context.temp_allocator)
		testing.expectf(t, string(back) == string(c.bytes), "%v comes back as it was: %v", enc, back)
	}
	_, _, _, err := decode({'a', 0, 'b'}, context.temp_allocator)
	testing.expect_value(t, err, Decode_Error.Binary)
}

@(private = "file")
found :: proc(v: ^Version, o: Find_Options) -> []Range {
	f, err := finder_make(o)
	defer finder_destroy(&f)
	if err != .None { return nil }
	out := make([dynamic]Range, context.temp_allocator)
	find_all(v, &f, &out)
	return out[:]
}

@(test)
find_takes_a_text_or_a_pattern :: proc(t: ^testing.T) {
	v := from_text("Foo foo food\nbar FOO\nfoo_bar 12 345")
	defer release(v)
	testing.expect_value(t, len(found(v, {needle = "foo"})), 5)
	testing.expect_value(t, len(found(v, {needle = "foo", match_case = true})), 3)
	testing.expect_value(t, len(found(v, {needle = "foo", whole_word = true})), 3)
	digits := found(v, {needle = "[0-9]+", regex = true})
	testing.expect_value(t, len(digits), 2)
	testing.expect_value(t, digits[1], Range{{2, 11}, {2, 14}})
	f, err := finder_make({needle = "(o+)(d?)", regex = true})
	defer finder_destroy(&f)
	testing.expect_value(t, err, Find_Error.None)
	testing.expect_value(t, replacement(&f, "ood", "<$2$1$$>", context.temp_allocator), "<doo$>")
	_, bad := finder_make({needle = "(", regex = true})
	testing.expect_value(t, bad, Find_Error.Pattern)
}
