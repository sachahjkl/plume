package plume

// The colours of the text: a scheme, chosen in the settings (editor.scheme), each with a dark and a light version that
// follow the theme's light or dark (and so the system's, when the theme follows it). "theme" takes the window's theme's
// own colours of code. A scheme colours the classes of gt:syntax (a keyword, a string, a comment, a call, a type or a
// number), the editor's ground and what it draws on it. The values are sRGB, 0xRRGGBBAA.

import "gt:draw"
import "gt:ui"

Scheme_Colors :: struct {
	background, text, gutter_text, current_line, selection, caret: u32,
	keyword, str, comment, func, type_: u32,
	guide, whitespace, ruler, match, match_current, bracket: u32,
	added, changed, removed: u32,
}

Scheme :: struct {
	id, label:   string,
	dark, light: Scheme_Colors,
}

// (rodata: the settings' choice lists them)
@(rodata) SCHEME_IDS    := [?]string{"theme", "plume", "ink", "harbour", "orchard", "ember", "contrast"}
@(rodata) SCHEME_LABELS := [?]string{"Theme", "Plume", "Ink", "Harbour", "Orchard", "Ember", "High contrast"}

@(rodata)
SCHEMES := [?]Scheme{
	{id = "plume", label = "Plume",
		dark = {0x16181dff, 0xdcd7ccff, 0x6c7078ff, 0x1f2229ff, 0x2f4a6dcc, 0xf2c14eff,
			0xd08ae8ff, 0x9fcf7aff, 0x7d838dff, 0x74b5f0ff, 0xe7b86aff,
			0x2a2e36ff, 0x4a505bff, 0x2a2e36ff, 0xe7b86a26, 0xe7b86aff, 0xf2c14e66,
			0x4fae5bff, 0x4a8fd8ff, 0xd8574aff},
		light = {0xfbfaf6ff, 0x26282cff, 0x9a9da3ff, 0xf1eee6ff, 0xb9d3f2cc, 0x1f5faeff,
			0x8a3fb8ff, 0x3f7f2aff, 0x8a8f97ff, 0x1f5faeff, 0xa05e0bff,
			0xe4e1d8ff, 0xc3c0b8ff, 0xe4e1d8ff, 0xf5c84f3a, 0xc98a10ff, 0xf5a52466,
			0x2f8f46ff, 0x2f6fc4ff, 0xc93a2eff}},
	{id = "ink", label = "Ink",
		dark = {0x101114ff, 0xe6e6e3ff, 0x5f636bff, 0x191b20ff, 0x3a3d44cc, 0xffffffff,
			0xffffffff, 0xb7c2a6ff, 0x6c717aff, 0xd5d5d0ff, 0xc9bfa5ff,
			0x24262bff, 0x43464dff, 0x24262bff, 0xffffff1a, 0xffffffcc, 0xffffff40,
			0x7bbf86ff, 0x8fa9c9ff, 0xd98a80ff},
		light = {0xffffffff, 0x1b1c1eff, 0xa3a6abff, 0xf4f4f2ff, 0xd4d7ddcc, 0x000000ff,
			0x000000ff, 0x4d5c3cff, 0x8d9096ff, 0x2c2d30ff, 0x6b5a35ff,
			0xebebe8ff, 0xc9cbcfff, 0xebebe8ff, 0x00000012, 0x000000aa, 0x00000033,
			0x3e8a4aff, 0x4f6f99ff, 0xb04c40ff}},
	{id = "harbour", label = "Harbour",
		dark = {0x0f1a22ff, 0xd3e0e6ff, 0x557080ff, 0x16242eff, 0x24506acc, 0x6fd3e8ff,
			0x6fb3f2ff, 0x8fd6b0ff, 0x5d7a8aff, 0x6fd3e8ff, 0xf0c987ff,
			0x1d2d38ff, 0x3a5566ff, 0x1d2d38ff, 0x6fd3e822, 0x6fd3e8ff, 0x6fd3e855,
			0x5cc28aff, 0x5aa2e6ff, 0xe26d6dff},
		light = {0xf4f8faff, 0x1d2b33ff, 0x8aa0acff, 0xe6eef2ff, 0xb3d4e6cc, 0x0d6b8aff,
			0x1b5fa6ff, 0x17795aff, 0x7d95a2ff, 0x0d6b8aff, 0x9a5b00ff,
			0xdce6ebff, 0xb5c7d0ff, 0xdce6ebff, 0x0d6b8a1a, 0x0d6b8aff, 0x0d6b8a44,
			0x1f8a5bff, 0x2a72c4ff, 0xc23b3bff}},
	{id = "orchard", label = "Orchard",
		dark = {0x161a14ff, 0xdde3d2ff, 0x667060ff, 0x1d2319ff, 0x3d5a2ecc, 0xc8e07aff,
			0xe58f6bff, 0xc8e07aff, 0x737c6cff, 0x8fc9a8ff, 0xe9c46aff,
			0x252c21ff, 0x46503fff, 0x252c21ff, 0xc8e07a22, 0xc8e07aff, 0xc8e07a55,
			0x8cc265ff, 0x6fa8c9ff, 0xe5735dff},
		light = {0xfafbf5ff, 0x262b20ff, 0x9ea592ff, 0xeff2e6ff, 0xcfe3b3cc, 0x4f7a1cff,
			0xb2472aff, 0x4f7a1cff, 0x8b9382ff, 0x23735aff, 0x9c6a00ff,
			0xe5e9dbff, 0xc4cbb6ff, 0xe5e9dbff, 0x4f7a1c1a, 0x4f7a1cff, 0x4f7a1c44,
			0x3f8a2fff, 0x2f78a8ff, 0xc0412bff}},
	{id = "ember", label = "Ember",
		dark = {0x1a1412ff, 0xe8dcd3ff, 0x7a6a60ff, 0x231b17ff, 0x5a3a28cc, 0xf59a3cff,
			0xf59a3cff, 0xd9c27aff, 0x85766cff, 0xe8b88fff, 0xd98a8aff,
			0x2c221dff, 0x544339ff, 0x2c221dff, 0xf59a3c22, 0xf59a3cff, 0xf59a3c55,
			0x9fbf6aff, 0x7aa6d0ff, 0xe5605aff},
		light = {0xfdf8f3ff, 0x2e231dff, 0xa89585ff, 0xf6ece2ff, 0xf3cfaecc, 0xc2560dff,
			0xc2560dff, 0x7a6a12ff, 0x9a8b80ff, 0x9c4a1fff, 0xa63d4aff,
			0xefe3d6ff, 0xd5c3b2ff, 0xefe3d6ff, 0xc2560d1a, 0xc2560dff, 0xc2560d44,
			0x4f8a2fff, 0x3d6a9eff, 0xd03b31ff}},
	{id = "contrast", label = "High contrast",
		dark = {0x000000ff, 0xffffffff, 0xb0b0b0ff, 0x1a1a1aff, 0x0050a0ff, 0xffff00ff,
			0x66ccffff, 0x99ff66ff, 0xc0c0c0ff, 0xffcc66ff, 0xff99ccff,
			0x404040ff, 0x808080ff, 0x606060ff, 0xffff0033, 0xffff00ff, 0xffff0088,
			0x00ff66ff, 0x33aaffff, 0xff4444ff},
		light = {0xffffffff, 0x000000ff, 0x505050ff, 0xeeeeeeff, 0x99ccffff, 0x000000ff,
			0x0000c0ff, 0x006000ff, 0x505050ff, 0x7a3e00ff, 0x8a0060ff,
			0xc0c0c0ff, 0x808080ff, 0xa0a0a0ff, 0xffd70055, 0xb36b00ff, 0xffaa0099,
			0x007a2fff, 0x0050c0ff, 0xc00000ff}},
}

// The colours the editor draws with, linear: made from the scheme and the theme at each build (a few table reads).
Palette :: struct {
	background, text, gutter_text, current_line, selection, caret: ui.Color,
	classes:      [6]ui.Color,   // by syntax.Class: plain, keyword, string, comment, call, type
	guide, whitespace, ruler, match, match_current, bracket: ui.Color,
	added, changed, removed: ui.Color,
	warning:      ui.Color,   // the theme's warn (palette_of sets it; a hint of a warning: hints.odin)
}

// The palette of the scheme "id" in the theme shown (light or dark). An unknown id is the first scheme.
palette_of :: proc(id: string, light: bool) -> (p: Palette) {
	if id == "theme" { return palette_of_theme() }
	s := &SCHEMES[0]
	for &x in SCHEMES { if x.id == id { s = &x } }
	c := light ? s.light : s.dark
	h := draw.hex
	p.background, p.text, p.gutter_text, p.current_line, p.selection, p.caret = h(c.background), h(c.text), h(c.gutter_text), h(c.current_line), h(c.selection), h(c.caret)
	p.classes = {h(c.text), h(c.keyword), h(c.str), h(c.comment), h(c.func), h(c.type_)}
	p.guide, p.whitespace, p.ruler, p.match, p.match_current, p.bracket = h(c.guide), h(c.whitespace), h(c.ruler), h(c.match), h(c.match_current), h(c.bracket)
	p.added, p.changed, p.removed = h(c.added), h(c.changed), h(c.removed)
	p.warning = ui.color("warn text")
	return
}

// The window's theme's own colours of code (ui.code_color) and its surfaces.
@(private = "file")
palette_of_theme :: proc() -> (p: Palette) {
	p.warning = ui.color("warn text")
	p.background = ui.color("well")
	p.text = ui.color("text")
	p.gutter_text = ui.color("weak text")
	p.current_line = ui.color("hover")
	p.selection = ui.color("selection")
	p.caret = ui.color("accent")
	p.classes = {ui.color("text"), ui.color("code_keyword"), ui.color("code_string"), ui.color("code_comment"), ui.color("code_func"), ui.color("code_type")}
	p.guide = ui.color("border")
	p.whitespace = ui.color("faint text")
	p.ruler = ui.color("border")
	p.match = ui.color("match_bg")
	p.match_current = ui.color("accent")
	p.bracket = ui.color("match_bg")
	p.added = ui.color("hue_green")
	p.changed = ui.color("hue_blue")
	p.removed = ui.color("hue_red")
	return
}
