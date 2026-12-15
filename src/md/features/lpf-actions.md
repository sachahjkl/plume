# LPF actions and project execution

The provider understands syntax. Plume owns consent, input, document versions and undo.
This is the host design. Only negotiate a capability when its entire path works, including cancellation.
Current completions edit one open document. They do not imply support for deferred actions or workspace transactions.

## Trust before execution

Opening a folder must not run a tool to learn its commands. Reading recipe declarations is separate
from an explicit request to run a command. Running one command grants no continuing authority.

An installed provider starts with built-in analysis only. Project discovery must be inert, including imports,
build.fm, #run, dependency hooks and native packs. A provider that needs project execution must identify the
canonical root, compiler and driver, and report a verified digest of all executable inputs. Include resolved paths,
ordered transitive dependencies, generated code and build options. Severity changes alone do not change authority.

Plume offers built-ins, permission for this session, or permission for these exact versions.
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

Show the checked diff before accepting a deferred action. Formula verifies semantics; the host checks
identity, writability and every revision again at commit. A stale preview must be recomputed.
Apply one document as one undo step and send LPF the same edit set. No file writes during resolution.

Cross-file edits stay disabled until all targets have stable file identity and checked versions.
Prepare every new version and history entry before publishing any. Publish the entire group together
and notify providers afterwards. Undo and redo require the same group at every history head.
If any target changed, closed or became read-only, reject the whole operation. Do not simulate atomicity
by looping over independent document edits or saves.
