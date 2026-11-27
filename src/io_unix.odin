#+build linux, darwin, freebsd, openbsd, netbsd
package plume

import "core:strings"
import "core:sys/posix"

// The process runs as root: the system lets it write whatever the modes say (a release built in a container).
running_as_root :: proc() -> bool { return posix.geteuid() == 0 }

// The owner and the group of "target" given to "tmp" before it takes its place: a file another user owns, written by its
// group, stays theirs. The system refuses what this user may not give (another owner): the file is then this user's, as
// any editor that writes a new file leaves it.
keep_owner :: proc(target, tmp: string) {
	st: posix.stat_t
	t := strings.clone_to_cstring(target, context.temp_allocator)
	if posix.stat(t, &st) != .OK { return }
	n := strings.clone_to_cstring(tmp, context.temp_allocator)
	if posix.chown(n, st.st_uid, st.st_gid) != .OK { _ = posix.chown(n, posix.uid_t(max(u32)), st.st_gid) }
}
