package plume

// (Windows: an administrator is still refused a file marked read-only)
running_as_root :: proc() -> bool { return false }

// (Windows: a file written takes its folder's access list; its owner is the user who writes it)
keep_owner :: proc(target, tmp: string) {}
