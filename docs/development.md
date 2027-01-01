# Development

## Setup

```sh
git clone --recurse-submodules https://github.com/sachahjkl/plume
cd plume
nix develop        # the pinned Formula compiler, prebuilt trame_native (TRAME_NATIVE_PREBUILT), the git hooks
```

Without Nix: Formula, clang and lld, fontconfig. `trame build_native` fetches `trame`'s
prebuilt `trame_native` archive automatically (set `TRAME_NATIVE_BUILD_LOCAL=1` with cargo to compile it locally).

## plumetool

Every step is a command of `tools/plumetool`. `./build.sh` is its shortcut for `build`.
Build the tool on Linux with:

```sh
mkdir -p build
formula build --emit obj --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools/plumetool -o build/plumetool.o
cc -no-pie build/plumetool.o -lm -ldl -lpthread -o build/plumetool
rm -f build/plumetool.o
./build/plumetool help
```

| Command | What it does |
|---|---|
| `build [release]` | the toolkit's native library (text) when its sources changed, then `build/plume` (debug; `release`: optimised) |
| `test [names]` | headless tests for `src`, `src/text` and the tool; with a filter, run matching tests from `src` |
| `startup [file] [runs]` | the opening's times of the release build (`--probe-start`), their medians (src/md/features/opening.md) |
| `shots [--out folder]` | the README's and the site's pictures, the program's own frames, headless |
| `check` | the changelog and roadmap, scope checks, Formula checks of the app and tool, tests, and a release build. On Linux, also check the app for Windows and macOS. |
| `changelog new <type> <text>`, `check`, `preview` | a fragment of `changelog.d/`, their check, what the next version brings |
| `logo` | `assets/logo*.png`, `assets/plume.ico` and `.project/image.png` (a quill), drawn by the toolkit's paint package |
| `notices [--check]` | `THIRD-PARTY-NOTICES`: the licences of the toolkit, its fonts and icons, Formula's library, the native library's crates (run when bumping `trame`, needs `cargo`) |
| `site build\|check\|card` | the site; `check` also checks that each system's browser is offered its own download |
| `i18n fr [-check]` | `i18n/fr.txt` from the code's texts |

`build`, `test` and `check` use Trame's `toolbox.build_commands`. By default, Plume reads Trame from `ext/trame`.
To use a read-only checkout, export `TRAME` with its absolute path. Compile plumetool with
`--collection trame=$TRAME/src --collection vendor=$TRAME/vendor`. Keep `TRAME` set when you run plumetool.
The startup sample and the Lucide licence come from that checkout. Plume writes build outputs to its own
`build/` folder. On Windows, CI caches `build/D3D12`, `build/d3d10warp.dll` and `build/LICENSE-WARP.txt`.
The stable Linux and Windows archives include the README, changelog, licences and third-party notices.
The Windows ZIP also includes the original `build/D3D12/LICENSE-Agility-SDK.txt` as `LICENSE-Agility-SDK.txt`.
During packaging, Trame extracts the declared archive entries and checks their hashes against the source files.

The flake's package does not read the submodule: `nix run github:sachahjkl/plume` fetches a tarball, which has no
submodule. Nix sets `TRAME` to the pinned input's store path and reads it directly. A move of the
submodule moves the pin too: set the input's url to `github:sachahjkl/trame/<the submodule's commit>`, then
`nix flake lock`. `check` refuses a pin that is not the submodule's commit.

## Apple Silicon

Use macOS 13 or later on Apple Silicon. Install the Xcode Command Line Tools,
the project's Formula compiler, and Rust with the `aarch64-apple-darwin` target.
Run these commands from the Plume checkout:

```sh
mkdir -p build
export MACOSX_DEPLOYMENT_TARGET=13.0
formula build --target darwin --emit obj --collection trame=ext/trame/src --collection vendor=ext/trame/vendor tools/plumetool -o build/plumetool.o
clang -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" build/plumetool.o -framework AppKit -framework CoreFoundation \
  -framework CoreGraphics -framework Network -framework QuartzCore -lobjc -o build/plumetool
./build/plumetool build
./build/plume --version
```

The version command prints `plume x.y.z`. Trame builds the Darwin native archives in
`build/native/darwin-arm64` with Cargo and Zig.

Native CI checks the signed arm64 executable and runs offscreen Metal tests on macOS 26.
The tests cover drop offers, Finder delivery, launch arguments, document menus, LPF file edits, instance admission and shutdown.
The `window_lifetime_` tests check that shutdown withdraws the main host and detached document hosts before joining
the workers. They also check that shutdown can retry after refused admission.
CI also runs the terminal tests in isolated `HOME` and `TMPDIR` directories with a temporary recipe.

Finder opens two text files in the same debug bundle. CI checks the active path, byte and line counts, and edit status.
`finder.png` shows the second file. Trame then installs the optimized build from `build/macos/Plume.dmg`.
It verifies the installed signature and runs `--version` in a clean environment.
LaunchServices opens the installed app with one temporary document path.
CI waits for the document to appear in the visible Metal window, saves `window.png`, and requires a normal exit with status zero.
The runner uploads the disk image and both PNG files as test artifacts.
The [latest release](https://github.com/sachahjkl/plume/releases/latest) provides the versioned DMG and its SHA-256 checksum.

To make the app bundle and disk image locally after the build, run:

```sh
formula build --target darwin --emit obj --collection trame=ext/trame/src --collection vendor=ext/trame/vendor ext/trame/tools/trame -o build/trame.o
clang -arch arm64 -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" build/trame.o -framework AppKit -framework CoreFoundation \
  -framework CoreGraphics -framework Network -framework QuartzCore -lobjc -o build/trame
./build/trame macos ./build/plume -name:Plume -id:software.froment.plume \
  "-version:$(./build/plume --version | cut -d ' ' -f 2)" \
  -icon:assets/logo.png -documents:assets/documents.plist -out:build/macos
```

The command refuses to overwrite an existing app bundle or disk image. It signs
the app bundle ad hoc for testing, without notarization. This signature does not
satisfy Gatekeeper for public distribution.

To install a test build, open the DMG in Finder and drag `Plume.app` to
Applications. Use Finder's **Open With** to open documents in the app bundle.
Finder sends documents to the running app. A second command-line launch also forwards its paths.
It returns an error if the running app does not accept them.

The Installation settings and the `--setup`, `--install`, `--uninstall`, `--status`,
and `--quit` commands are unavailable.
`--setup` exits with status 2 and directs the user to Finder.
The Mac updater verifies the signed manifest before it installs the whole app bundle.
See [desktop installation](desktop.md#install) for Mac updates.

The integrated terminal uses the shell at the absolute path in `SHELL`, or `/bin/zsh`.
Command+C and Command+V copy and paste. Control+C sends an interrupt to the running command.
Recipes run with `/bin/sh -ec` in a pseudo-terminal. Finder can give Plume a different `PATH` than your login shell.
If a recipe needs another tool, use an absolute path or set `PATH` in the recipe.
To run the terminal tests locally, set `HOME` and `TMPDIR` to isolated empty folders for the test executable.
First build the test executable and run the drop tests:

```sh
FORMULA_TEST_FILTER=drop_offer_ ./build/plumetool test drop_offer_
```

In the isolated environment, run `FORMULA_TEST_FILTER=plume_darwin_terminal_ ./build/test_some`.
The four tests check input, resize, exit status, startup failures and shutdown.

## Measure editor scrolling

Run `./build/plumetool build release`. Then run `./build/plumetool scroll [file]`.
Use the same long source file for each build. The default is Trame's `src/ui/text_edit.fm`.
Check the reported adapter. Test binaries use software rendering.

The probe renders at 3840 × 2160 without a desktop window. It disables smooth scrolling for repeatable wheel distances.
It skips 12 warm-up frames and reports the median and 95th percentile of 120 moving frames.
GPU work overlaps CPU work. Do not add their times. Offscreen times exclude the compositor and display refresh.

## Test hover cards

Run `PLUME_LPF_TEST=1 FORMULA_TEST_FILTER=lpf_hover_effects ./build/plumetool test lpf_hover_effects` in the development shell.
The Formula provider must negotiate `CAP_HOVER`, `CAP_HOVER_EFFECTS` and `CAP_HOVER_FILESYSTEM`.
The tests follow separate blocking and file access paths and check where an indirect call stops the search.
The legacy test supplies a reply without negotiating file access.
Find the French captures in `build/session/lpf_hover_effects/` and `build/session/lpf_hover_effects_narrow/`.

Run `FORMULA_TEST_FILTER=lpf_long_signature ./build/plumetool test lpf_long_signature` for the synthetic wrapping and clipboard test.

## Capture the Markdown reading transition

Run `FORMULA_TEST_FILTER=markdown_reading_reveal ./build/plumetool test markdown_reading_reveal` for the headless checks.
They verify that the snapshot frame prepares the window shader, that later previews can reuse it, and that disabled
animations skip preparation. Trame's `transition_surfaces` suite checks the pixels of the snapshot and first effect.
The wake test checks the delay from cached monitor modes, including 8 ms at 60 Hz and 4 ms at 120 and 144 Hz.

Run `PLUME_READING_CAPTURE=1 FORMULA_TEST_FILTER=markdown_reading_reveal ./build/plumetool test markdown_reading_reveal`.
The headless test opens its own Markdown file and presses Ctrl+Shift+V.
Find the source, transition frames and final preview in `build/session/markdown_reading_reveal/`.

## Test language actions

In the development shell, run `PLUME_LPF_TEST=1 FORMULA_TEST_FILTER=lpf_formula_actions ./build/plumetool test lpf_formula_actions`.
The headless test uses Formula on PATH. It enables rule A1008 in a temporary project.
It checks preview, cancellation, Fix All and undo on a document with UTF-8 text.
Find the screenshots in `build/session/lpf_formula_actions/`.

Run `FORMULA_TEST_FILTER=lpf_actions_ ./build/plumetool test lpf_actions_` for the host tests.
The extraction test supplies an LPF response with all four parameter types.
Find the form and preview in `build/session/lpf_actions_extract_constant/`.

The workspace test supplies a two-document rename. It checks the preview, grouped undo and redo, and refusal after a conflicting edit.
Find the screenshots in `build/session/lpf_actions_workspace_history/`. The `workspace-tooltip.png` capture keeps the pointer over the layout switch.

To check native pack consent with the installed compiler, run
`PLUME_LPF_TEST=1 FORMULA_TEST_FILTER=lpf_project_consent ./build/plumetool test lpf_project_consent`.
The test creates its own project and permission store. It checks that opening a file alone does not run the pack.
Find the prompt in `build/session/lpf_project_consent/consent.png`.

## Measure LPF diagnostics

Put Formula and Lex packages with LPF manifests on PATH.
Run `PLUME_LPF_TEST=1 ./build/plumetool test` for discovery, hover, recovery and multi-provider routing.
Run `PLUME_LPF_FRAMES=1 ./build/plumetool test plume.lpf_edit_frames` in the development shell.
The test replaces one digit twelve times and checks that a type error appears and clears in turn.
Each output line gives the frame gap and the three [timeline intervals](usage.md#the-status-bar).
A gap of zero means that Plume drew the edit and the diagnostic in the same frame.
`cutoff` measures the time from queuing the edit to checking for diagnostics in that frame.
`margin` compares that check with the time the worker decoded the reply. A negative margin means the reply was late.
Both values are in milliseconds. A positive margin does not guarantee delivery: the worker still has to queue the reply.
The test uses a debug build and a headless renderer. It does not measure monitor refresh.

## A release

From a clean checkout, run `./build/plumetool ship minor`. Use `patch`, `major` or an explicit version for a different increment.
The tool updates the version and changelog, runs the checks and creates a local commit and annotated tag.
Configure Git to sign annotated tags. Verify the signature with `git tag -v vX.Y.Z` before you push.

Push the commit to `master` first. Wait for CI and Apple Silicon to pass on that exact commit.
Then push only the verified tag with `git push origin refs/tags/vX.Y.Z`.
A manual run builds unsigned test packages and never publishes.

The [release workflow](../.github/workflows/release.yml) checks the signed tag and both push runs.
It takes the tested DMG from its own artifact. The signing step uses the repository's `UPDATE_SIGNING_KEY`.
The tool verifies the manifest against the product's public key and the disk image.
The workflow rejects a changed tag, an existing release or a draft for that version.

One GitHub release contains 14 files: three packages and their checksums, two standalone programs,
and three signed manifests with their detached signatures. The Mac updater installs the entire app bundle.

## A change

- Comments and commit messages are in English. Comments say why.
- A change of design changes its intent file in `src/md` in the same commit.
- A change a person sees has its fragment in `changelog.d/`.
