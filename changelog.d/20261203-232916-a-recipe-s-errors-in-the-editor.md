type: Added

**A recipe's errors in the editor**: after a run, its errors, warnings and notes show in their files: a mark in the margin, a wavy line under the word, the message at the line's end, and, when the pointer rests on them, a tooltip with the whole message and the compiler's own lines. A tool plume does not know gets its own patterns in .plume/finders, written with holes ({file}:{line}:{col}: {kind} {message}), no regular expression to write.
