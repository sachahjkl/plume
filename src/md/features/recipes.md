# Recipes

A recipe is a command of the project that plume runs: build, test, run. The palette lists them (Ctrl+Shift+R), each
runs in a terminal of the toolkit (Trame's terminal.md) in the Terminal panel below the documents.
Ctrl+` toggles the panel. Ctrl+Shift+` shows it and focuses the active terminal. Ctrl+1 focuses the editor.
A place a compiler names in its output
(`src/main.odin(12:5)`, `main.c:12:5:`) opens with Ctrl and a click. Ctrl+Shift+B runs the last one again. It is light
project management: the commands a person types every day, one key away, and the errors one click away.

Keep the file tree full height. Only the document area gives up space to the terminal.
Start each terminal at the editor zoom within the grid's 50–300% range. Further zoom changes belong to that grid.
On AZERTY, Ctrl+ù is the terminal shortcut. The platform supplies an unnamed key as a character press only.
Route it through the default terminal chord before the shell handles input. Respect a custom binding.

## Where recipes come from

- **`.plume/recipes`**, the project's own, in the folder's root. A folder `.plume` keeps plume's files of a project;
  the recipes are its first.
- **What the project already has**, found by a worker when the folder is set, never read again in a frame:
  - `justfile` (or `Justfile`, `.justfile`): its recipes, run as `just <name>`;
  - `Makefile` (`makefile`, `GNUmakefile`): its targets that are not files' or special ones, run as `make <name>`;
  - `package.json`: its `scripts`, run with the package manager its lock file names (bun, pnpm, yarn, else npm).
  Discovery reads declarations only. Asking a tool for help runs project code before the user chooses a command.
  Declare such commands in `.plume/recipes`. See [project execution](lpf-actions.md).
  The project's own recipes come first; a recipe of `.plume/recipes` hides one of the same name found elsewhere.
  Until discovery answers for the current folder, reject requests to run old recipes in that folder.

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

A finder turns a row of the terminal into places: a file, a line, a column, how bad (error, warning, note), its message.
Built in: Odin (`path(line:col) Error:`), gcc and clang, rustc's `--> path:line:col`, Go, tsc's `path(line,col)`,
Python's `File "path", line N`, and Lex and Formula (the author's languages, whose errors say `path:line:col:`). A path is
taken relative to the recipe's folder, then the project's root; a path that is no file is no place.

- Ctrl and a click on a place opens its file at its line and column.
- The places of the last run are a list (the palette's `!`), and F8 and Shift+F8 go to the next and the previous one.

### A project's own finders: `.plume/finders`

A linter or a script plume does not know says its places its own way. One finder per line: its name, then its pattern,
the text it matches with holes in braces, no regular expression to write:

```
# name     pattern
eslint     {file}:{line}:{col}: {kind} {message}
mypy       {file}:{line}: {kind}: {message}
shellcheck In {file} line {line}:
```

- `{file}` a path (no space), `{line}` and `{col}` numbers, `{kind}` a word (error, warning, note, info, hint; any
  case; another word is a note), `{message}` the rest of the row, `{any}` text skipped. Every other character is
  itself. `{file}` and `{line}` are required.
- A pattern becomes a regular expression of Odin's `core:text/regex` (each hole a group, the rest escaped), made on
  the worker that reads the output. A row is tried against the project's finders first, then the built-in ones.
- A line plume does not understand is said in the palette with its number, as the recipes' are.
- Refused: raw regular expressions in the file (a person writes `{file}:{line}`, not `([^:]+):(\d+)`; the holes say
  what each group is, which a regex's numbered groups do not); TOML or JSON (the suite's files are lines).

## Hints in the editor

After a run, each place with a kind (an error, a warning, a note) shows in its file when it is open, or when it opens:

- a mark in the margin, in the kind's colour (the scheme's removed colour for an error, its changed colour for a
  warning, the margin's text for a note);
- a wavy line under the word at the place's column (the line's first word when no column is said);
- the message after the line's end, dim, in the kind's colour, cut at the view's edge (as VS Code's Error Lens).

An edit moves the hints of the lines below it, as the folds move; an edit on a hint's own line takes it away (what it
said may no longer hold). The next run of a recipe replaces them all; a run with no place clears them. A find's matches
are places for F8, never hints: they say nothing is wrong.

## Decisions

- **The keys of a shell.** While a terminal has the keyboard, plume's focus and terminal-switching commands (``Ctrl+` ``,
  ``Ctrl+Shift+` ``, `Ctrl+1`, and any custom chord bound to them), window commands bound with Ctrl and Shift (except the
  terminal's copy and paste, `Ctrl+Shift+C` and `Ctrl+Shift+V`), the command palette (`Ctrl+Shift+P`), and function keys
  (`F1`–`F12`) reach plume; every other key is the shell's. Bare Ctrl with a letter stays the shell's history and line
  editing (`Ctrl+P`, `Ctrl+N`, `Ctrl+R`, `Ctrl+W`, `Ctrl+U`): taking it would break what a person types every day.
  On macOS, send Command+C and Command+V to Trame's terminal clipboard actions. Send other Command shortcuts to Plume.
  Physical Control+C still interrupts the terminal child.
- **Panel visibility and terminal lifetime.** As in Tower, closing the view hides the panel while the terminals keep
  running. The terminal list owns the processes and retains the active tab while the panel is hidden.
  One docked view contains Trame's tab strip. Trame's dock stack close button would close the entire stack.
  The new terminal button stays outside the scrolling strip so hidden tabs cannot hide it.
  Keyboard events after a click in the terminal header wait for its build to choose the next keyboard target.
  Each grid has a stable box key. After Trame discards a hidden box, the new box takes its scroll position from the emulator.
  Only an explicit tab close removes a terminal. Closing the last tab hides the panel and focuses the editor.
  If a process exits on its own, its tab stays open so the output remains available.
- **Recipe runs.** Running a recipe again replaces its previous terminal, even while the panel is hidden.
- **Shell choice on macOS.** Use an absolute `SHELL` from the process environment or the system `/bin/zsh`.
  Take the environment from the startup worker. A project folder is the working directory, never a shell search path.
  Without a project folder, use an absolute `HOME` when present. Recipes use the fixed non-login `/bin/sh` with
  `-ec` and inherit Plume's environment. Discovery never starts a shell to import its configuration or find tools.
  When Finder starts Plume, use an absolute tool path or set `PATH` in the recipe for tools outside that environment.
- **Start errors.** Keep the tab open and show Trame's start error in the panel. A hidden panel uses the status bar.
- **Normal quit on macOS.** Close the terminal views with the app. Once the interface is down, give Trame's terminal
  workers a bounded time to stop the original child groups and close the pseudo-terminals. Trame does not guarantee
  cleanup outside those groups or after an abrupt parent exit.
- **A terminal, not a pipe** (trame's local-terminal.md): colours, output as it comes, `isatty` true, and a
  program that asks a question can be answered.
- **Places read from the rows as the emulator has them**, after a row changed, on the interface's thread for the rows
  in view only, and on a worker for the whole scrollback when the list is asked.
- **Refused: a task system with dependencies and inputs** (VS Code's tasks.json): a recipe that needs another calls it;
  plume runs commands, it is not a build system.

## Native macOS checks

Select `plume_darwin_terminal_` in a native Plume test executable built with `TRAME_VT` and
`TRAME_DARWIN_DESKTOP_TEST`. Set `HOME` and `TMPDIR` to isolated empty folders before starting it.
The anonymous headless profile reads no preferences or previous session. Tests use absolute system commands and
temporary project files. They cover keyboard and shortcut routing, working directory, grid size, diagnostic output,
exit, start failure and app shutdown without a desktop window or access to the system clipboard.
