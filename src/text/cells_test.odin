package plume_text

import "core:testing"

@(test)
cells_count_tabs_and_wide_characters :: proc(t: ^testing.T) {
	testing.expect_value(t, cells_at("\tab", 3, 4), 6)
	testing.expect_value(t, cells_at("a\tb", 2, 4), 4)
	testing.expect_value(t, line_cells("日本", 4), 4)
	testing.expect_value(t, line_cells("é", 4), 1)
	col, past := col_at_cells("a日b", 2, 4)
	testing.expect_value(t, col, 1)
	testing.expect(t, !past)
	col, past = col_at_cells("ab", 9, 4)
	testing.expect_value(t, col, 2)
	testing.expect(t, past)
}

@(test)
a_long_line_wraps_after_its_spaces :: proc(t: ^testing.T) {
	starts := make([dynamic]int, context.temp_allocator)
	wrap_starts("alpha beta gamma delta", 11, 4, &starts)
	testing.expect_value(t, len(starts), 1)
	testing.expect_value(t, starts[0], 11)
	clear(&starts)
	wrap_starts("alpha beta gamma delta", 9, 4, &starts)
	testing.expect_value(t, len(starts), 3)
	testing.expect_value(t, starts[0], 6)
	testing.expect_value(t, starts[2], 17)
	testing.expect_value(t, wrap_rows("x", 10, 4), 1)
	clear(&starts)
	wrap_starts("abcdefghij", 4, 4, &starts)
	testing.expect_value(t, len(starts), 2)
	ind, bytes := indent_of("\t  x", 4)
	testing.expect_value(t, ind, 6)
	testing.expect_value(t, bytes, 3)
}
