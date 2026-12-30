# A file changed on the disk

The workspace root and the native parent folders of open files share one Trame interface folder watch. The file tree owns
its watch of the folders it displays. Plume's root report refreshes git status, the file palette and LPF actions,
even when the tree is hidden. Trame filters reports from earlier activations and reports each folder at activation.

Each document gets a stamp check after its first read, even when its folder was already active. Later reports mark
only the documents in the reported folders. A mark received during a read or a save waits for that document's
new baseline. A save in another tab cannot suppress the check. A check in flight retains a second mark if another
report arrives, and the next check uses the latest baseline. No frame polls the disk or scans the tabs for changes.

The worker compares the stamp and sends its answer through a reply reserved before submission. The answer names
the document by ID, so a closed tab cannot receive it. A native failure detaches the watch and allows a bounded
restart. A new activation checks the documents again.

A tab with no edits reads its file again and keeps its caret. A tab with edits asks whether to reload or keep the
edits. Keeping the edits accepts the reported stamp as the next save's baseline.

The save worker also compares the file's stamp with the document's baseline. It refuses to overwrite a changed
file or a file made under the name of a new document. The check and the write are separate operations, so a change
between them can still race the save.
