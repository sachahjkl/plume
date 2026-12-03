# Recipes

A recipe is a command of the project that plume runs: build, test, run. The palette lists them (Ctrl+Shift+R), each
runs in a terminal of the toolkit (gui_toolkit's local-terminal.md) in the Terminal panel along the body's bottom edge
(Ctrl+` opens a shell there, as in other editors), and a place a compiler names in its output
(`src/main.odin(12:5)`, `main.c:12:5:`) opens with Ctrl and a click. Ctrl+Shift+B runs the last one again. It is light
project management: the commands a person types every day, one key away, and the errors one click away.

## Where recipes come from

- **`.plume/recipes`**, the project's own, in the folder's root. A folder `.plume` keeps plume's files of a project;
  the recipes are its first.
- **What the project already has**, found by a worker when the folder is set, never read again in a frame:
  - `justfile` (or `Justfile`, `.justfile`): its recipes, run as `just <name>`;
  - `Makefile` (`makefile`, `GNUmakefile`): its targets that are not files' or special ones, run as `make <name>`;
  - `package.json`: its `scripts`, run with the package manager its lock file names (bun, pnpm, yarn, else npm);
  - an Odin tool `tools/<name>` (the suite's rule: a project's automation is a command of its Odin tool): its
    commands, read from `odin run tools/<name> -- help`'s output, run as `odin run tools/<name> -- <command>`.
  The project's own recipes come first; a recipe of `.plume/recipes` hides one of the same name found elsewhere.

## The file

Plain lines, no TOML (the suite's files are read by a few lines of code, and a person writes them without a manual):

```
# plume's recipes: a name at the line's start, then its words; its commands indented under it
build   Build plume
	odin run tools/plumetool -- build
test    The fast tests
	odin run tools/plumetool -- test
run
	dir build
	env PLUME_LOG=debug
	./plume
```

- A line at the start is a recipe: its name (no space), then what it does, optional.
- An indented line under it is one of its commands. They run in order, in one shell, and stop at the first that fails
  (`sh -e`; on Windows `cmd /c` joined with `&&`).
- `dir <path>` (relative to the root) and `env NAME=value` are its options, before its commands.
- `#` starts a comment line. A line plume does not understand is said in the palette under the file's name, with its
  number: the file never fails silently.

## A place in the output

A finder turns a row of the terminal into places: a file, a line, a column, and how bad (error, warning, note). Built in:
Odin (`path(line:col) Error:`), gcc and clang, rustc's `--> path:line:col`, Go, tsc's `path(line,col)`, Python's
`File "path", line N`, and lex and formula (the author's languages, whose errors say `path:line:col:`). A path is
taken relative to the recipe's folder, then the project's root; a path that is no file is no link. `.plume/finders`
adds a project's own patterns (one per line: a name, then a pattern with `{file}`, `{line}`, `{col}`, `{message}`).

- Ctrl and a click on a place opens its file at its line and column.
- The places of the last run are a list (the palette's `!`), and F8 and Shift+F8 go to the next and the previous one.
- A place in an open file marks its line in the margin, with its message on the pointer.

## Decisions

- **The keys of a shell.** While a terminal has the keyboard, plume's window commands bound with Ctrl and Shift, or
  with a function key, are plume's (Ctrl+Shift+B, F8, Ctrl+Shift+P); Ctrl+Shift+C and V copy and paste in the
  terminal; every other key is the shell's. Ctrl alone is the shell's history and line editing (Ctrl+P, Ctrl+N,
  Ctrl+R, Ctrl+W, Ctrl+U): taking it would break what a person types every day.
- **A terminal, not a pipe** (gui_toolkit's local-terminal.md): colours, output as it comes, `isatty` true, and a
  program that asks a question can be answered.
- **Places read from the rows as the emulator has them**, after a row changed, on the interface's thread for the rows
  in view only, and on a worker for the whole scrollback when the list is asked.
- **Refused: a task system with dependencies and inputs** (VS Code's tasks.json): a recipe that needs another calls it;
  plume runs commands, it is not a build system.
