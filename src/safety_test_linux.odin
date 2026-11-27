package plume

// Data safety where the system has modes, owners, links and pipes.

import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:sys/posix"
import "core:testing"
import session "gt:testkit/session"

@(test)
a_save_keeps_the_mode_and_writes_through_the_links :: proc(t: ^testing.T) {
	path := write_file(t, "run.sh", transmute([]u8)string("echo one\n"))
	dir := filepath.dir(path)
	mode := os.Permissions{.Read_User, .Write_User, .Execute_User, .Read_Group, .Execute_Group}
	testing.expect(t, os.chmod(path, mode) == nil, "a script")
	// a link to a link to the file
	mid := strings.concatenate({dir, "/mid.sh"}, context.temp_allocator)
	link := strings.concatenate({dir, "/link.sh"}, context.allocator)
	defer delete(link)
	testing.expect(t, os.symlink("run.sh", mid) == nil && os.symlink("mid.sh", link) == nil, "the links")
	s, app := start(t, {{path = link}})
	session.wait_until(s, app, doc_ready, "the file is read")
	session.type_text(s, "#!/bin/sh")
	session.key(s, .Return)
	session.key(s, .S, {.Ctrl})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !doc_edited(current_doc(app)) }, "written")
	data, _ := os.read_entire_file_from_path(path, context.temp_allocator)
	testing.expect_value(t, string(data), "#!/bin/sh\necho one\n")
	fi, _ := os.stat(path, context.temp_allocator)
	testing.expect(t, fi.mode == mode, "the mode is kept")
	for name in ([]string{mid, link}) {
		li, _ := os.lstat(name, context.temp_allocator)
		testing.expectf(t, li.type == .Symlink, "%s is still a link", name)
	}
	// (nothing of the write is left beside the file)
	entries, _ := os.read_all_directory_by_path(dir, context.temp_allocator)
	testing.expect_value(t, len(entries), 3)
}

@(test)
a_pipe_is_never_opened :: proc(t: ^testing.T) {
	file := write_file(t, "x.txt", nil)
	pipe := strings.concatenate({filepath.dir(file), "/fifo"}, context.allocator)
	defer delete(pipe)
	testing.expect(t, posix.mkfifo(strings.clone_to_cstring(pipe, context.temp_allocator), {.IRUSR, .IWUSR}) == .OK, "a pipe")
	s, app := start(t, {{path = pipe}})
	session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { d := current_doc(app); return d != nil && d.state == .Failed }, "refused, with no wait on the pipe")
	testing.expect_value(t, current_doc(app).failure, Failure.Not_File)
}
