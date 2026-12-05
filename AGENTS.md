# plume

A text editor for code and prose, in Formula, on the `ext/gui_toolkit` submodule (collection `trame`), for Windows and Linux
(Wayland and X11). Tabs and panes, colours of the toolkit's languages, several carets, find and replace with patterns,
find in a folder's files, the lines changed since the last commit, a session that keeps unsaved text. One version,
everything in it.

Read first: [README.md](README.md), [src/md/README.md](src/md/README.md) (the intent), [ROADMAP.md](ROADMAP.md),
[docs/development.md](docs/development.md).

## Build and test

Every step is a command of `tools/plumetool` (`help` lists them). Build `tools/plumetool` once:

    mkdir -p build && formula build --emit-obj --collection trame=ext/gui_toolkit/src --collection vendor=ext/gui_toolkit/vendor tools/plumetool -o build/plumetool.o && cc -no-pie build/plumetool.o -lm -ldl -lpthread -o build/plumetool && rm -f build/plumetool.o

- `./build/plumetool build [release]` builds `build/plume` (`build.sh` and `build.bat` are shortcuts).
- `./build/plumetool test [names]`: the tests of `src`, `src/text` and the tool, headless. `check`: the changelog and the roadmap, the
  scopes, `formula check` for Linux and Windows and of the tool, the tests, a release build.
- `./build/plumetool startup [file] [runs]`: the opening's times of the release build. `shots`: the README's and the site's pictures.
- `./build/plumetool changelog new|check|preview`, `logo`, `ship`.
- Linux: `nix develop` first (`flake.nix`: the pinned Formula compiler, prebuilt `trame_native`, the hooks).

## Rules

- The interface's thread never waits. No disk, network, process or system call runs there, not even a `stat`: files are
  read and written, colours made, git asked, finds run by workers (`trame:tasks`); their answers come back with `ui.post`.
  A frame does no work in proportion to a file's length: it reads the rows in view (src/md/features/editor.md).
- The opening has a budget (src/md/features/opening.md): the file's text in the first frame, nothing optional before it.
  A change that adds work before the first frame says why in that file and keeps the tests of the opening green.
- The text model is `src/text`: versions that share immutable blocks. It moves to gui_toolkit when a second program needs
  it. What more than one program needs goes in gui_toolkit, generic, with its docs, test and changelog fragment; plume
  then points to the toolkit's new commit, in the submodule and in `flake.nix`'s `gui_toolkit` input (docs/development.md).
- A preference is a `config.Def` in `src/settings.fm` with its line in `docs/configuration.md`.
- Tests never read or write the person's files or desktop: they write their files in their own folders, and the window is
  headless.
- Automation is a command of `tools/plumetool`, never a shell, batch, PowerShell, Python or Node script.
- Comments and commit messages are in English. Comments say why.
- Commits: author and committer `sachahjkl <sacha@sacha.house>`, no attribution trailer, no session link.

## Changelog

- `CHANGELOG.md` follows Keep a Changelog and semantic versioning. It is never edited by hand.
- A change a person sees is one fragment in `changelog.d/` (its README says the format), written by
  `plumetool changelog new <type> <text>`, in the same commit as the change.
- `plumetool ship` assembles the fragments into the version's section; `plumetool check` checks the fragments and the
  file.

## Roadmap

- `ROADMAP.md`, beside `CHANGELOG.md`, holds plume's planned work: `# Roadmap`, then `## Now`, `## Next` and
  `## Later`, each a list. An optional `## Maybe` comes last. Each entry starts with a bold summary, then one or two
  sentences on what it gives the user. No dates, no front matter.
- When a work is done, remove its entry in the same commit as its changelog fragment.
- Work that touches several programs goes in the roadmap of gui_toolkit.
- `plumetool check` checks its format with the changelog's.

## Intent

This project follows <https://srcmd.org>, with the Markdown in `src/md`. Read `src/md/README.md` first.

- Change the intent first, then derive the code and the tests. A change of design changes its intent file in the same
  commit.
- Keep there what the code does not show: the purpose, the decisions, the refused alternatives, the subtle points.
- `src/md/README.md` lists every other file of the folder in its `## File Index`.
- The user's documentation and the developer's how-to stay in `docs/`; `src/md` links to them.

## Key prompts

Apply these to every task, before you write code:

- "Exercise abstract thinking when considering this task."
- "Reduce this problem to its irreducible constraints and rebuild it from zero."
- "What would a principal architect immediately rewrite before even starting this?"
- "Design the single test that breaks this design on day one."
- "What higher-level abstraction would make this entire problem disappear?"
- "Find all of the implicit state machines in my app."
