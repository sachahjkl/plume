# LPF actions and project execution

The provider understands syntax. Plume owns consent, input, document versions and undo.
This is the host design. Only negotiate a capability when its entire path works, including cancellation.
Negotiate CAP_ACTIONS and CAP_ACTION_WORKSPACE together. A request starts at one open document and its primary selection.
Keep a local request serial as well as the wire request ID. Cancellation followed by another request at
the same position must not revive the first one. A provider restart invalidates its handles even when
the client generation stays the same. A restart invalidates every target in a pending group.

## Actions at the code

Keep the selection and surrounding code visible. Ctrl+. and the command palette work for refactorings
even without a diagnostic. A lightbulb in the gutter offers the same menu at a diagnostic. Never steal
a fold or change marker. Avoid background action requests for each caret movement.

Anchor the compact menu and input form to the active editor. Fit them above or below the selection.
Keep Fix All secondary and explicit. Focus the first input. Arrow keys move through actions, Enter
advances one step and Escape cancels even while a request is pending. A single key press must never
both choose and commit. Return focus to the editor on dismissal.

Use compact rows for parameters. Keep identifiers on one line. Let text grow to show multiple lines.
A Boolean has a labelled checkbox. Unchecked means false for a required field. Keep an omitted
optional argument distinct from an explicit false. A reset restores the default or omission.
Use a single segmented icon switch for the two layouts. Give each segment a tooltip and accessible
name. Keep the active state visible. Switching views must preserve the change under review.
Make the changed expression stand out within the line. Compute its UTF-8 boundaries on the worker.
A short summary and previous/next controls help review changes without scrolling through context.
Use distinct action icons and show keyboard hints where they save a trip to the command palette.
Show the diff in the editor with complete source lines, line numbers, syntax colours and added and
removed backgrounds. The unified and side-by-side layouts share one checked candidate. Switching
layouts must not ask the provider to resolve the action again. Preserve the editable buffer and its
scroll position until acceptance. Prepare both layouts and syntax spans on the worker. Render only
visible rows. No bottom panel.

## Trust before execution

Opening a folder must not run a tool to learn its commands. Reading recipe declarations is separate
from an explicit request to run a command. Running one command grants no continuing authority.

An installed provider starts with built-in analysis only. Project discovery must be inert, including imports,
build.fm, #run, dependency hooks and native packs. A provider that needs project execution must identify the
canonical root, compiler and driver, and report a verified digest of all executable inputs. Include resolved paths,
ordered transitive dependencies, generated code and build options. Severity changes alone do not change authority.

Formula's permission covers native analyzer packs only. Require an explicitly opened folder
with lexicon.lex at its root. Opening a single file never selects a root. Document directives and build.fm
stay off after permission. Inspect with `formula lpf --inspect-project <root>` on a worker. Reject failed
or malformed responses. Show the canonical root and pack paths before requesting a decision.
Pass `--project-root` and `--approval` together to a separate supervisor only after approval.
Set Hello.root_path to the exact canonical root. Send only existing canonical document paths within it.
Route other documents to the built-in provider. Watch the absolute file and directory paths in `inputs`,
including external paths. Reinspect on change. If the digest differs or inspection fails, stop the group.
Never restart a privileged process automatically after a disconnect.

Plume offers built-ins, permission for this session, or permission for these exact versions.
Use a modal so review does not resize the editor. Show each name above its complete canonical path.
Closing the modal grants nothing. Remembering a grant needs a separate opt-in on each inspection.
Keep the active grant accessible from the status bar without covering the document.
Store grants outside the project. Bind each to one canonical root, toolchain identity and digest.
Never inherit a grant from a parent directory or another project using the same executable.
The existing per-executable worker cannot share a privileged process across those boundaries.

Discovery and hashing run on workers. A path or watch notification cannot prove what code will run.
Require the provider to verify the approved digest against the immutable inputs it actually executes.
If the closure is incomplete or this check is unavailable, do not start a privileged provider.
On revocation or input change, invalidate the generation before stopping the worker and its children.
Drop pending requests, cached results and previews. Reopen current buffers with the safe provider.

## One action, one checked snapshot

List actions for the selection or a diagnostic. Identify each by owner and action ID, never by title,
rule code or position. Resolve only the chosen action. Fix All requires an explicit repeatable quick fix
without parameters. Never infer it from the first proposed alternative.

Repetition and destinations are independent. One rename can edit several files. Fix All in Document
can repeat a correction many times without leaving one file. Only offer scopes the provider declares.
Check the destination limit before listing and against every target. Immediate and deferred actions
produce the same plan. The two preview layouts are views of that plan.

Use Formula's action scopes directly. Use the shared parameter modes and segmented edit checks. Keep version identity,
selection mapping, preview budgets and history in Plume.

Keep the provider generation, snapshot, document ID, revision and selection with the request.
Invalidate handles on edits, cancellation, provider restart, policy changes or dependency changes.
Copy borrowed wire strings before releasing the frame. A moved diagnostic mark is not an edit anchor.
An inline replacement can be empty (deletion). An absent replacement has no action.

Validate the schema before opening a nonblocking form. Use the standard actions library for defaults
and argument validation. Text and Identifier accept text; the provider checks identifier syntax.
Choice sends a stable option ID. Boolean sends true or false. Preserve missing versus explicitly empty
arguments. Show a problem beside its field. Cancel without edits. Ignore late replies.

## Preview and commit

Calculate a candidate version from the exact retained source on a worker. All offsets are UTF-8 bytes
in the LF document, relative to the original version. Reject overflow, split characters, invalid replacement
text, overlaps and competing insertions at one offset. Collapse exact duplicates. Do not repair a bad range
by rounding. A completion's import and replacement at one offset form one ordered replacement.

Map the primary selection through the edits on the worker. Clamping the old columns after a shorter
replacement can select unrelated code. Keep the direction of the selection. Undo restores the original selections.

Show the checked diff before accepting a deferred action. Formula verifies semantics; the host checks
identity, writability and every revision again at commit. A stale preview must be recomputed.
Apply one document as one undo step and send LPF the same edit set. No file writes during resolution.

## Project actions

The user picks a compilation entry from an open document in the current folder. Its checked dependency
graph defines the scope. A directory walk cannot tell a reference from a homonym or find every build
configuration. The analysis root in Hello grants no permission to run project code.

Synchronize the entry and the latest in-memory versions before discovery. Only an occurrence marked
as requiring targets uses discovery. Keep local fixes and Fix All in Document independent of the entry.
The provider names required secondary files relative to the canonical root. Paths are proposals, not
edit destinations. Resolve each to a known buffer or a temporary document on the same connection.
Refuse escapes, aliases, non-regular files, lossy conversions and read-only targets as a group.
On macOS, pin each parent directory with a descriptor and reject volume crossings below the project root.
Use a private stage on the same volume and an atomic exchange so validation can inspect the displaced file.
Copy the file's metadata before exchange. If the volume cannot exchange the files, report a failed write.
Use the target's `std:sys/darwin` definitions for descriptor operations, flags and component limits.
The same publication and recovery cases run on Linux and macOS. A timestamp change invalidates a prepared write even when the bytes still match.
Never replace unsaved text with a disk copy. Opening temporary documents is the only permitted change
to the snapshot between discovery and resolution. A new request, cancellation, project switch, edit
or restart invalidates the discovery. Close temporary slots after use. Do not add tabs, recents or
session entries. Resolve once against ordered document IDs and revisions. Reject unexpected targets.

The preview cannot prove that the graph is still complete. A new caller can appear in a file that
the first plan never touched. On Apply, list the action again and repeat discovery and resolution.
Temporary opens invalidate the old handle. Compare the new plan with the reviewed versions, disk
identities, bytes and edits on the worker. Any difference requires a new review.

## Groups of synchronized documents

Accept edits only for documents synchronized on the same provider connection. A wire slot includes
its generation. Resolve it on that worker and retain its exact version. Reject aliases, unknown slots,
revisions that no longer match, and targets that cannot be edited. Limit the entire preview, not each file.

Show every target before applying the group. Recheck all document IDs, versions, revisions and writability
before changing any buffer. Prepare every new version and history entry before publishing any. Publish the
entire group together, then notify providers and refresh views. Open buffers keep their normal save
policy. The preview identifies files without tabs that Apply will write immediately.

Retain the original bytes and the encoded replacement for each closed file. Preserve its encoding and
line endings. A worker checks identity and exact contents before each transition, including undo and redo.
Prepare the whole batch before replacing files. If a replacement fails, restore earlier writes only when
they still match our output. Report any unresolved conflict. Multiple filesystem renames cannot provide
crash atomicity. Never claim success on partial failure. If a target opens during review, invalidate the
preview. Do not let a later undo overwrite an open buffer or an unrelated external edit.

Each group has one identity shared by its history entries. Store document IDs, never pointers to tabs
that can close. Undo and redo from any member require the same group at every corresponding history head.
A later local edit must be undone first. If a member closed, reloaded, became read-only or lost the
matching entry, refuse the whole operation. Reopening its path cannot restore its identity. Never let a
single-document history command split the group. Retire group storage with the last history reference.

Two consecutive groups can share a disk version. Undoing the second group restores the bytes of that
version with a new file identity. Share that identity between the groups only after our own successful
transition. An external replacement with identical bytes must still break the chain.

Disk fixtures run the same operations on a worker, including cleanup. A blocking report must identify
the caller of the disk operation. Count calls on the interface thread even when a previous test already
printed the warning for that location.
