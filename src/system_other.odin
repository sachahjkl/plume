#+build !windows
package plume

// (Linux: `plume --install` integrates the copy where it is, and Nix installs it: no Setup at the start)
SETUP_AT_START :: false

// Two paths in their one form (path_clean) name one file.
paths_same :: proc(a, b: string) -> bool { return a == b }
