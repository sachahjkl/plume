type: Fixed

**Auto-indentation and closing bracket placement**: typing `}`, `]`, or `)` at the start of an indented line now aligns with the matching opening bracket's line in C, Formula, and other brace languages (supporting K&R, Allman, nested blocks, tabs, spaces, and `switch`/`case`). Pressing Enter ignores trailing comments, splits matching `{}`/`()`/`[]` pairs across lines, and typing `:` aligns `case`/`default` labels within a `switch` block.
