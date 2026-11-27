package plume

import "core:fmt"
import "core:strings"
import "core:testing"
import "gt:ui"

// Every preference of plume's own has its line in docs/configuration.md.
@(test)
every_preference_is_documented :: proc(t: ^testing.T) {
	doc :: #load("../docs/configuration.md", string)
	for d in PREF_DEFS {
		testing.expectf(t, strings.contains(doc, fmt.tprintf("| `%s` |", d.name)), "docs/configuration.md has no line for %s", d.name)
	}
}

// Each scheme of the list has its colours, and the settings' choice names them all.
@(test)
every_scheme_has_its_colours :: proc(t: ^testing.T) {
	testing.expect_value(t, len(SCHEME_IDS), len(SCHEMES) + 1)
	for s, i in SCHEMES {
		testing.expect_value(t, SCHEME_IDS[i + 1], s.id)
		testing.expect(t, s.dark.background != s.light.background, "a dark and a light version")
	}
}

// No two actions share a shortcut, and none takes the toolkit's debug chords (D, W, E with Ctrl+Alt+Shift).
@(test)
actions_shortcuts_do_not_collide :: proc(t: ^testing.T) {
	seen := make(map[ui.Chord]Action, context.temp_allocator)
	reserved := [?]ui.Chord{
		{.D, {.Ctrl, .Shift, .Alt}},
		{.W, {.Ctrl, .Shift, .Alt}},
		{.E, {.Ctrl, .Shift, .Alt}},
	}
	for a in Action {
		for k in ACTIONS[a].keys {
			if k.key == .None { continue }
			if prev, dup := seen[k]; dup {
				testing.expectf(t, false, "actions %v and %v share shortcut %v", prev, a, k)
			}
			seen[k] = a
			for r in reserved {
				testing.expectf(t, k != r, "action %v collides with reserved toolkit chord %v", a, r)
			}
		}
	}
	testing.expect_value(t, len(ACTIONS[.Density].keys), 1)
	testing.expect_value(t, ACTIONS[.Density].keys[0], ui.Chord{.R, {.Ctrl, .Shift, .Alt}})
}
