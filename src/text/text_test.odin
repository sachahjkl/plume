package plume_text

import "base:runtime"
import "core:fmt"
import "core:math/rand"
import "core:slice"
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
		back, exact := encode(joined, enc, context.temp_allocator)
		testing.expect(t, exact, "every character is held")
		testing.expectf(t, string(back) == string(c.bytes), "%v comes back as it was: %v", enc, back)
	}
	_, _, _, err := decode({'a', 0, 'b'}, context.temp_allocator)
	testing.expect_value(t, err, Decode_Error.Binary)
}

@(test)
bytes_that_would_not_come_back_are_refused :: proc(t: ^testing.T) {
	// UTF-16 cut in a unit, a surrogate alone: read, then written, the bytes would change
	_, _, _, odd := decode({0xff, 0xfe, 'a', 0, 'b'}, context.temp_allocator)
	testing.expect_value(t, odd, Decode_Error.Invalid)
	_, _, _, alone := decode({0xff, 0xfe, 'a', 0, 0x3d, 0xd8, 'b', 0}, context.temp_allocator)
	testing.expect_value(t, alone, Decode_Error.Invalid)
	_, _, _, last := decode({0xfe, 0xff, 0, 'a', 0xd8, 0x3d}, context.temp_allocator)
	testing.expect_value(t, last, Decode_Error.Invalid)
	// a character Latin-1 cannot hold: the write is refused, never a '?'
	_, exact := encode(transmute([]u8)string("café €"), .Latin1, context.temp_allocator)
	testing.expect(t, !exact, "the euro sign is not Latin-1")
	_, fits := encode(transmute([]u8)string("café ÿ"), .Latin1, context.temp_allocator)
	testing.expect(t, fits, "ÿ is")
	// bytes that are not UTF-8, written as UTF-16, would become U+FFFD
	_, raw := encode({'a', 0xe9, 'b'}, .Utf16_Le, context.temp_allocator)
	testing.expect(t, !raw, "a byte that is not UTF-8 has no UTF-16")
	_, replacement_char := encode(transmute([]u8)string("a\uFFFDb"), .Utf16_Le, context.temp_allocator)
	testing.expect(t, replacement_char, "U+FFFD written as such is a character")
}

@(test)
mixed_endings_are_told_and_the_lines_of_the_other_ending_kept_with_lf :: proc(t: ^testing.T) {
	mixed: bool
	text, _, ending, _ := decode(transmute([]u8)string("a\r\nb\nc\r\n"), context.temp_allocator, &mixed)
	testing.expect(t, mixed, "two endings")
	testing.expect_value(t, ending, Ending.Crlf)
	testing.expect_value(t, text, "a\nb\nc\n")
	// with LF the most, a CRLF line keeps its '\r': written back, the file is the same
	data := transmute([]u8)string("a\nb\r\nc\n")
	lf_text, _, lf_ending, _ := decode(data, context.temp_allocator, &mixed)
	testing.expect(t, mixed && lf_ending == .Lf, "LF, mixed")
	v := from_text(lf_text)
	defer release(v)
	back, _ := encode(whole_text(v, "\n", context.temp_allocator), .Utf8, context.temp_allocator)
	testing.expect_value(t, string(back), string(data))
	_, _, _, _ = decode(transmute([]u8)string("a\nb\n"), context.temp_allocator, &mixed)
	testing.expect(t, !mixed, "one ending")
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
	testing.expect_value(t, replacement(&f, "food", 1, 4, "<$2$1$$>", context.temp_allocator), "<doo$>")
	_, bad := finder_make({needle = "(", regex = true})
	testing.expect_value(t, bad, Find_Error.Pattern)
}

@(test)
a_pattern_sees_the_whole_line_around_each_match :: proc(t: ^testing.T) {
	v := from_text("aaa\n   x\nfoox foo")
	defer release(v)
	// `^` is the line's start, not the end of the match before
	testing.expect_value(t, len(found(v, {needle = "^a", regex = true})), 1)
	testing.expect_value(t, len(found(v, {needle = "^ ", regex = true})), 1)
	testing.expect_value(t, len(found(v, {needle = "\\bfoo\\b", regex = true})), 1)
	// an empty match moves on by a character, and is found at each place
	testing.expect_value(t, len(found(v, {needle = "x*", regex = true})), 4 + 5 + 9)
	// the groups keep their numbers when one takes no part, and see the text around the match
	f, _ := finder_make({needle = "(a)?(b)", regex = true})
	defer finder_destroy(&f)
	testing.expect_value(t, replacement(&f, "xb", 1, 2, "[$1|$2]", context.temp_allocator), "[|b]")
	g, _ := finder_make({needle = "o(o)\\B", regex = true})
	defer finder_destroy(&g)
	testing.expect_value(t, replacement(&g, "foox", 1, 3, "$1$0", context.temp_allocator), "ooo")
}

// The edits made on a plain string, from its start to its end: what replace_many must give. Edits at one place go in
// their order, each after the text of the one before; one that starts inside the one before starts at its end.
@(private = "file")
naive_apply :: proc(s: string, edits: []Edit) -> string {
	offset :: proc(s: string, p: Pos) -> int {
		at, l := 0, 0
		for l < p.line { at = strings.index_byte(s[at:], '\n') + at + 1; l += 1 }
		return at + p.col
	}
	order := make([]int, len(edits), context.temp_allocator)
	for i in 0 ..< len(order) { order[i] = i }
	for i in 1 ..< len(order) {
		for j := i; j > 0 && pos_less(edits[order[j]].from, edits[order[j - 1]].from); j -= 1 { order[j], order[j - 1] = order[j - 1], order[j] }
	}
	b := strings.builder_make(context.temp_allocator)
	cur := 0
	for i in order {
		a, z := max(offset(s, edits[i].from), cur), offset(s, edits[i].to)
		z = max(z, a)
		strings.write_string(&b, s[cur:a])
		strings.write_string(&b, edits[i].text)
		cur = z
	}
	strings.write_string(&b, s[cur:])
	return strings.to_string(b)
}

@(test)
many_edits_in_one_pass_give_what_one_at_a_time_gives :: proc(t: ^testing.T) {
	r := rand.create(t.seed)
	gen := runtime.default_random_generator(&r)
	words := []string{"", "a", "bc", "\n", "x\ny", "\n\n", "é", "long line of text "}
	for round in 0 ..< 200 {
		b := strings.builder_make(context.temp_allocator)
		lines := 1 + rand.int_max(round % 7 == 0 ? 6000 : 40, gen)
		for i in 0 ..< lines {
			if i > 0 { strings.write_byte(&b, '\n') }
			for _ in 0 ..< rand.int_max(12, gen) { strings.write_string(&b, words[rand.int_max(len(words), gen)] == "\n" ? "z" : "word ") }
		}
		src := strings.to_string(b)
		v := from_text(src)
		// edits that do not overlap, in a random order
		places := make([dynamic]Pos, context.temp_allocator)
		for _ in 0 ..< 2 * rand.int_max(30, gen) {
			l := rand.int_max(line_count(v), gen)
			n := len(line(v, l))
			c := n == 0 ? 0 : rand.int_max(n + 1, gen)
			append(&places, clamp_pos(v, {l, c}))
		}
		slice.sort_by(places[:], pos_less)
		edits := make([dynamic]Edit, context.temp_allocator)
		for i := 0; i + 1 < len(places); i += 2 {
			append(&edits, Edit{places[i], places[i + 1], words[rand.int_max(len(words), gen)]})
		}
		rand.shuffle(edits[:], gen)
		afters := make([]Pos, len(edits), context.temp_allocator)
		w := replace_many(v, edits[:], afters)
		want := naive_apply(src, edits[:])
		got := whole(w)
		if !testing.expectf(t, got == want, "round %d: the edits give the same text\n%q\n%v\ngot  %q\nwant %q", round, len(src) < 400 ? src : "", edits[:], len(src) < 400 ? got : "", len(src) < 400 ? want : "") { release(v); release(w); return }
		testing.expect_value(t, w.bytes, len(want))
		// each block holds whole lines and the line index is right
		count := 0
		for blk, i in w.blocks {
			testing.expect_value(t, w.first_line[i], count)
			count += len(blk.starts)
		}
		testing.expect_value(t, line_count(w), strings.count(want, "\n") + 1)
		release(v)
		release(w)
		free_all(context.temp_allocator)
	}
}

@(test)
many_carets_cost_the_blocks_they_touch :: proc(t: ^testing.T) {
	b := strings.builder_make(context.temp_allocator)
	for i in 0 ..< 200_000 { fmt.sbprintf(&b, "line %d of a long file\n", i) }
	v := from_text(strings.to_string(b))
	defer release(v)
	edits := make([]Edit, 100_000, context.temp_allocator)
	for i in 0 ..< len(edits) { edits[i] = {{2 * i, 0}, {2 * i, 0}, "> "} }
	// (one pass over the 5 MB; a version made per edit took minutes here)
	w := replace_many(v, edits)
	defer release(w)
	testing.expect_value(t, line(w, 199_998), "> line 199998 of a long file")
	testing.expect_value(t, line(w, 199_999), "line 199999 of a long file")
	shared := 0
	for x in w.blocks { for y in v.blocks[:4] { if x == y { shared += 1 } } }
	testing.expect_value(t, shared, 0)
}

@(test)
a_bracket_in_a_string_is_left_out :: proc(t: ^testing.T) {
	v := from_text("f(\"(\", x)\ng(\n)")
	defer release(v)
	// (the caller says where the strings are: here the quotes of line 0, bytes 2 to 5)
	in_string :: proc(user: rawptr, line, col: int) -> bool { return line == 0 && col >= 2 && col < 5 }
	_, pair, ok := match_bracket(v, {0, 1}, in_string)
	testing.expect(t, ok && pair == Pos{0, 8}, "the pair past the string")
	_, _, inside := match_bracket(v, {0, 3}, in_string)
	testing.expect(t, !inside, "a bracket in a string has no pair")
	// with no help, the string's bracket counts (and the pair is wrong): what a line not coloured yet does
	_, raw, _ := match_bracket(v, {0, 1})
	testing.expect(t, raw != Pos{0, 8}, "counted")
	_, far, far_ok := match_bracket(v, {1, 1})
	testing.expect(t, far_ok && far == Pos{2, 0}, "across lines")
}
