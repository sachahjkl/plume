#+build linux, darwin, freebsd, openbsd, netbsd
package plume

import "core:sys/posix"

// The process runs as root: the system lets it write whatever the modes say (a release built in a container).
running_as_root :: proc() -> bool { return posix.geteuid() == 0 }

