package plume

import "core:fmt"
import "core:strings"
import "core:testing"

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
