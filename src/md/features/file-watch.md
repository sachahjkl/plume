# A file changed on the disk

A thread waits on the folders of the open files (`fsx.Watch`) and compares each file's time with the one taken when it was
read or written. A tab with no edit reads its file again (its caret kept). A tab with edits shows a bar: read it again
(the edits go), or keep the edits (the next save writes over the file). A save over a file that changed asks first.
