package plume

// The settings: gui_toolkit's page of the preferences (gt:prefs_page), in a resizable modal dialog over the editor so
// live changes (theme, colour scheme, font size, minimap, wrap, line numbers) stay visible behind it. Ctrl+, opens or
// closes it; Escape, clicking outside, or the dialog's close button also close it. Each change is applied at once: the
// toolkit's standard settings by prefs_page.standard_watch, plume's by settings_changed.

import "base:runtime"
import i18n "gt:i18n"
import lucide "gt:lucide"
import prefs_page "gt:prefs_page"
import "gt:ui"

VIEW_SETTINGS :: "settings"

settings_view_register :: proc(app: ^App) {
	ui.view_register(&app.views, VIEW_SETTINGS, settings_dialog_view, ui.View_Options{
		title         = i18n.later("Settings"),
		icon          = lucide.SETTINGS,
		home          = .Dialog,
		resizable     = true,
		width_em      = 64,
		height_em     = 40,
		min_width_em  = 40,
		min_height_em = 24,
	})
}

settings_open :: proc(app: ^App) {
	app.about_open = false
	if !ui.view_is_open(&app.views, VIEW_SETTINGS) {
		ui.view_open(&app.views, VIEW_SETTINGS, app)
		prefs_page.focus_search(&app.settings_page)
	}
	app.settings_open = true
}

// Opens Settings directly on the built-in What's new page.
settings_open_whats_new :: proc(app: ^App) {
	settings_open(app)
	prefs_page.show(&app.settings_page, &app.prefs, settings_options(app), prefs_page.CHANGELOG_PAGE)
}

settings_close :: proc(app: ^App) {
	if ui.view_is_open(&app.views, VIEW_SETTINGS) {
		ui.view_close(&app.views, VIEW_SETTINGS)
	}
	app.settings_open = false
}

settings_toggle :: proc(app: ^App) {
	if ui.view_is_open(&app.views, VIEW_SETTINGS) {
		settings_close(app)
	} else {
		settings_open(app)
	}
}

@(private = "file")
settings_dialog_view :: proc(v: ^ui.View, app: ^App) {
	if ui.command_pressed(ACTIONS[.Settings]) {
		ui.view_end(v, 0)
		app.settings_open = false
		return
	}
	if prefs_page.escape_leaves(&app.settings_page) {
		ui.view_end(v, 0)
		app.settings_open = false
		return
	}
	settings_build(app)
}

// The pages, their order and their icons: each a group of the registry (a name's first segment). The toolkit adds its
// own: the licence, the installation, What's new, the diagnostics.
@(private = "file")
SETTINGS_PAGES := [?]prefs_page.Page_Info{
	{category = "general",    title = i18n.later("General"),          icon = lucide.SETTINGS},
	{category = "editor",     title = i18n.later("Editor"),           icon = lucide.FILE_CODE},
	{category = "files",      title = i18n.later("Files"),            icon = lucide.SAVE},
	{category = "appearance", title = i18n.later("Appearance"),       icon = lucide.PALETTE},
	{category = "window",     title = i18n.later("Window"),           icon = lucide.APP_WINDOW},
	{category = "scrolling",  title = i18n.later("Scrolling"),        icon = lucide.MOUSE},
	{category = "input",      title = i18n.later("Input"),            icon = lucide.KEYBOARD},
	{category = "timing",     title = i18n.later("Delays and menus"), icon = lucide.TIMER},
	{category = "keys",       title = i18n.later("Keys"),             icon = lucide.COMMAND},
	{category = "update",     title = i18n.later("Updates"),          icon = lucide.DOWNLOAD},
	{category = "rendering",  title = i18n.later("Rendering"),        icon = lucide.MONITOR},
}

// The page, as large as the body.
settings_build :: proc(app: ^App) {
	ui.next({width = ui.fill(), height = ui.fill()})
	prefs_page.build(&app.settings_page, &app.prefs, settings_options(app))
}

// What the page is given; the palette lists the settings by it too.
settings_options :: proc(app: ^App) -> prefs_page.Page_Options {
	return {
		user = app, changed = settings_changed,
		updater = app.updates.updater, restart = proc(user: rawptr) { app_restart((^App)(user)) },
		pages = SETTINGS_PAGES[:], icon_font = ui.lucide_icons(), search_icon = lucide.SEARCH, reset_icon = lucide.ROTATE_CCW,
		file = app.prefs_path,
		version = APP_TITLE + " " + APP_VERSION,
		themes = app.themes_file.all[:], themes_light = app.theme_shown.light, themes_file = &app.themes_file,
		changelog = &app.changelog, licence = &app.licence, install = &app.install, diagnostics = prefs_page.diagnostics_of(&app.main),
	}
}

// A preference was set or reset: plume's read again (the standard ones are applied by standard_watch already); the
// menu's and the session's switches are made so on the desktop.
@(private = "file")
settings_changed :: proc(user: rawptr, name: string) {
	app := (^App)(user)
	settings_reread(app)
}

// plume's values read again from the registry, and what follows them.
settings_reread :: proc(app: ^App) {
	context.allocator = runtime.heap_allocator()   // (the settings are the App's, whoever calls: the page, a command)
	settings_free(&app.settings)
	app.settings = prefs_read(&app.prefs)
	for d in app.docs { d.view.dirty = true }
	app.announcer.mode = announce_mode(app)
	app_title_follow(app)
}
