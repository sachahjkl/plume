package plume

// (Windows: a file written takes its folder's access list; its owner is the user who writes it)
keep_owner :: proc(target, tmp: string) {}
