package plume

// Updates: gui_toolkit's (prefs_page.updates_*, gt:update's Updater). It checks plume's latest release a while after
// the start and then every day, downloads the program it names, checks it against its signed manifest (src/update) and
// puts it in place of this one; the new plume runs at the next start (the settings' Restart now, or the next time).
// Only the installed copy does it by itself (update.auto; `plume --install` or the Setup installs it, on Linux and
// Windows): a build, or a copy run where it was unpacked, is updated when the settings' Check now asks. A copy from the
// Nix store is left to Nix (the Updater says so).

import "gt:host"
import prefs_page "gt:prefs_page"
import update "gt:update"
import plume_update "update"

updates_init :: proc(app: ^App) {
	prefs_page.updates_start(&app.updates, {
		product = plume_update.PRODUCT, repository = "sachahjkl/plume", version = APP_VERSION,
		prefs = &app.prefs, install = &app.install, state = &app.main.state, window = app.main.win,
	})
}

// At each turn of the loop: what changed is said.
app_updates_follow :: proc(app: ^App) {
	changed, st := prefs_page.updates_follow(&app.updates)
	if changed {
		host.host_settle(&app.main)
		if words, _ := update.notice(st); words != "" { say(app, "%s", words) }
	}
}

