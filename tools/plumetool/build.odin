package plumetool

// build, test, check: the toolkit's (toolbox.build_commands), the same steps on a laptop and in the CI.

import changelog "gt:changelog"
import toolbox "gt:toolbox"

// The packages that have tests. One thread for the program's: its tests share one interface.
@(rodata) TESTS := [?]toolbox.Test_Package{{path = "src", one_thread = true}, {path = "src/text"}}

build_options :: proc() -> toolbox.Build_Options {
	p := project()
	// (THIRD-PARTY-NOTICES is regenerated with `plumetool notices` when bumping gui_toolkit;
	// check omits it so CI, release and nix develop need no Cargo toolchain.)
	return {project = p, changelog_command = changelog.command(p), tests = TESTS[:], catalogues = I18N, prepare = prepare_windows_warp}
}
