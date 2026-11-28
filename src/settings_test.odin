package plume

import "core:fmt"
import "core:strings"
import "core:testing"
import session "gt:testkit/session"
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

// Settings opens as a resizable modal dialog so the editor stays built and visible live behind it.
@(test)
settings_opens_in_a_modal_over_the_editor :: proc(t: ^testing.T) {
	path := write_file(t, "behind.odin", transmute([]u8)string("package behind\n\nmain :: proc() {\n\tx := 1\n}\n"))
	s, app := start(t, {{path = path}}, {1200, 760})
	session.wait_until(s, app, doc_ready, "the file is ready")
	d := current_doc(app)

	// Open Settings with Ctrl+,
	session.key(s, .Comma, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return app.settings_open && ui.view_is_open(&app.views, VIEW_SETTINGS)
	}, "settings modal opens")
	session.frames(s, 4)

	// Editor scroll box is STILL built this very frame behind the open Settings modal.
	sb := app.main.state.boxes[ui.Key(d.view.box_key)] or_else nil
	testing.expect(t, sb != nil && sb.last_build == app.main.state.build_index, "editor stays rendered behind open settings modal")

	// Live setting change updates editor settings immediately while modal stays open.
	before_mm := app.settings.editor.minimap
	pref_set_string(app, "editor.minimap", before_mm ? "false" : "true")
	session.frames(s, 2)
	testing.expect(t, app.settings.editor.minimap != before_mm, "minimap toggles live behind settings")
	testing.expect(t, app.settings_open, "settings modal remains open")

	// Ctrl+, closes Settings cleanly.
	session.key(s, .Comma, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
		return !app.settings_open && !ui.view_is_open(&app.views, VIEW_SETTINGS)
	}, "Ctrl+, closes settings modal")

	// Re-open and close with Escape.
	session.key(s, .Comma, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.settings_open }, "settings re-opens")
	session.frames(s, 4)
	session.key(s, .Escape)
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.settings_open }, "Escape closes settings modal")
}
