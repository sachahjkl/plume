// plumetool: the project's machinery, one program, whatever the shell.
//
//   odin run tools/plumetool -collection:gt=ext/gui_toolkit/src -out:build/plumetool -- <command>
//   (build.sh and build.bat are its shortcuts for "build")
//
// What it needs is on the path: git, odin, cargo (the toolkit's text library), tar; gh for what is published; cwebp for
// the site. GT=<folder>: another checkout of gui_toolkit (its root, not its src).
package plumetool

import changelog "gt:changelog"
import cli "gt:cli"
import release "gt:release"
import toolbox "gt:toolbox"
import plume_licence "../../src/licence"
import plume_update "../../src/update"

REPOSITORY :: "https://github.com/sachahjkl/plume"
when ODIN_OS == .Windows {
	PROGRAM :: "build/plume.exe"
} else {
	PROGRAM :: "build/plume"
}

project :: proc() -> toolbox.Project {
	return {
		name = "plume", repository = REPOSITORY, changelog = "CHANGELOG.md",
		version_file = "src/main.odin", version_line = "APP_VERSION :: ", program = PROGRAM,
		title = "Plume", description = "Write code and prose in a window that never waits.",
		publisher = "Froment Software", copyright = "Copyright (c) 2026 sachahjkl",
		// (only the icons plume names are compiled in; screen readers on Windows through AccessKit. No .Devtools: the
		// DevTools endpoint stays out of a release; the debug window, Ctrl+Alt+Shift+D, is in every build from the
		// toolkit's v0.368.0 on, TOOLKIT_DEBUG_WINDOW)
		features = {.Lucide_Subset, .Accessibility},
		// (plume.com, the console launcher: files, or none, open a window and give the prompt back; the install's
		// commands, the probe and the help wait and give their output and exit code through)
		launcher = {default_rule = "detach", others = "install,--install,uninstall,--uninstall,status,--status,version,--version,help,-h,--help,--probe-start"},
	}
}

// The "licence" and "paddle" commands: plume's licence (src/licence), its development pair, its Paddle catalogue.
LICENCE_TOOL :: toolbox.Licence_Tool{
	product  = plume_licence.PRODUCT,
	// (the development pair's private key, public on purpose: "plume-dev-licence-test-seed-01!!")
	dev_seed = "cGx1bWUtZGV2LWxpY2VuY2UtdGVzdC1zZWVkLTAxISE",
	hint     = "Open this file with Plume (Settings > General > Licence, Choose a file), or paste the key there.",
	paddle   = {name = "Plume User License", description = "A personal, perpetual licence of Plume, the text editor that never waits.", amounts = "supporter=1500", currency = "EUR"},
}

@(rodata)
RELEASE_FILES := [?][2]string{
	{"README.md", "README.md"}, {"LICENSE", "LICENSE"}, {"CHANGELOG.md", "CHANGELOG.md"},
	{"THIRD-PARTY-NOTICES", "THIRD-PARTY-NOTICES"},
	{"ext/gui_toolkit/src/lucide/LICENSE.txt", "LUCIDE-LICENSE.txt"},
}

// plume's texts, from its code, into i18n/<language>.txt (the program embeds them: src/app.odin).
I18N := toolbox.I18n_Catalogues{dirs = {"src"}, folder = "i18n"}

commands :: proc() -> []toolbox.Command {
	p := project()
	b := toolbox.build_commands(build_options())
	r := release.commands({project = p, dist = "build/dist", files = RELEASE_FILES[:], check = proc() -> cli.Exit { return toolbox.ended(toolbox.program_check(build_options())) }, update = plume_update.PRODUCT})
	l := toolbox.licence_commands(LICENCE_TOOL)
	list := make([dynamic]toolbox.Command, context.temp_allocator)
	append(&list,
		b[0], b[1], b[2],
		toolbox.Command{name = "shots", usage = "[--out folder] [--size WxH]: the pictures of the README and the site, the program's own frames, headless", run = run_shots},
		toolbox.Command{name = "startup", usage = "[file] [runs]: the opening's times of the release build (--probe-start), their median", run = run_startup},
		toolbox.logo_command(logo()),
		r[0], r[1], r[2],
		toolbox.Command{name = "update", usage = "keygen <file> | pubkey | manifest <program> <version> - <out> | verify <manifest> -: plume's update key and manifests", run = proc(args: []string) -> cli.Exit { return toolbox.update_command(plume_update.PRODUCT, args) }},
		changelog.command(p),
		toolbox.i18n_command(I18N),
		toolbox.notices_command(p),
		site_command(),
		l[0], l[1],
	)
	return list[:]
}

main :: proc() {
	toolbox.tool_main("plumetool", commands(), toolbox.ROOT_MARK_DEFAULT)
}
