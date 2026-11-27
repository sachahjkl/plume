package plume

// (Windows: an administrator is still refused a file marked read-only)
running_as_root :: proc() -> bool { return false }

