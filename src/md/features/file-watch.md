# A file changed on the disk

A thread waits on the folders of the open files (`fsx.Watch`) and compares each file's time with the one taken when it was
read or written. A tab with no edit reads its file again (its caret kept). A tab with edits shows a bar: read it again
(the edits go), or keep the edits (the file as it is now becomes the one they write over).

The interface marks the file list dirty. A worker applies its next snapshot and changes the watched folders.
An older snapshot cannot replace a newer one. The workspace watcher takes the latest requested folder.

The watch can miss a change (a network folder, a change during another save, a session restored after another program
wrote the file). So the save checks too: its worker compares the file's time with the document's before it writes, and
a file that changed is not written over, nor a file another program made under the name of a document that had none.
The bar shows and Ctrl+S asks; "Write over it" writes. The check and the write
are a moment apart: a change in that moment is the one case left.
