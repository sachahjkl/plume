type: Fixed

**No crash in the line numbers after an edit or a reload**: plume no longer stops when a file grows by several blocks (a large paste, or the file reloaded after it changed on disk) between the build of a frame and the draw of its line numbers.
