#+build !windows
package plumetool

import toolbox "gt:toolbox"

prepare_windows_warp :: proc(_: toolbox.Project) -> bool { return true }
