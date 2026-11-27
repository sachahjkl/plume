package plume

import "core:strings"

// What differs between the systems in the program itself (the window's differences are the toolkit's): a copy
// downloaded on Windows offers its Setup at its start.

SETUP_AT_START :: true

// Two paths in their one form (path_clean) name one file: the case does not count on Windows.
paths_same :: proc(a, b: string) -> bool { return strings.equal_fold(a, b) }
