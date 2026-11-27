# The text: versions of immutable blocks

`src/text` (package `plume_text`) holds a text as a **version**: an array of blocks, each block a run of whole lines of
about `BLOCK_BYTES` (16 KB), each line ended by `'\n'` in the block. A version also keeps, per block, the line it starts at,
so a line is found by a binary search over the blocks (O(log n)) and a slice of its block.

## Why

- An edit copies the block or two it touches, never the text: typing in a 100 MB file copies 16 KB.
- A version never changes once made. A worker that holds one (`retain` / `release`, atomic counts) reads it while the
  interface makes the next: a save, a find, git's comparison and the session's copy need no lock and no copy.
- Undo keeps versions: a step is the version before and its selections. A version costs its array of block pointers (8
  bytes per 16 KB of text) plus the blocks that changed.
- The editor's caches key on blocks: a block that did not change keeps its rows and its colours through every edit.

## Refused

- **One array of bytes with a line index** (the toolkit's `text_edit`): an edit moves the whole tail, the index is rebuilt,
  and a worker needs a copy.
- **A rope or a piece table**: a balanced tree gives O(log n) edits, but its nodes are shared state to lock or to copy for
  a worker, and its undo is a list of inverse edits. The flat array of immutable blocks is O(blocks) per edit — 6 000
  pointers for 100 MB — which a frame does not notice, and it is short to write and to test.
- **A line per allocation**: two million allocations for a large file, and the same copy problem for workers.

## Edits

`replace(v, from, to, text)` makes a new version: the blocks before and after the change are shared, the lines of the
blocks it touches are cut into new blocks. A block left smaller than `BLOCK_MERGE` takes its next block in, so deletions
leave no dust of tiny blocks. `replace_many` makes several replacements on one version's places (one per caret, every
match of a find) in one pass: the edits are taken in the text's order, those whose blocks meet make one run of new
blocks, and every other block is shared. Its cost is the bytes of the blocks the edits touch, whatever their number:
200 000 carets typing a letter make one version, not 200 000 (a version per edit took minutes there). Two edits at one
place go in their order; one that starts inside the one before it starts at its end. `replace` is `replace_many` of
one edit. The test compares it, over random edits, with the same edits made on a plain string.

## Encodings and endings

`decode` finds the encoding (a UTF-8 or UTF-16 byte order mark; UTF-8 when the bytes are valid; else Latin-1, a byte per
character) and the ending (CRLF when most lines end so, else LF), and gives the text with `'\n'` alone between lines.
`encode` writes it back: the same bytes for a file that was not edited. A NUL byte in the first 8 KB of a file with no
UTF-16 mark says it is not text.

Nothing read is written back changed:

- UTF-16 that does not decode (an odd byte at the end, a surrogate alone) is refused (`Invalid`): its replacement
  characters, written back, would not be its bytes.
- `encode` says when a character cannot be held (`exact` false: Latin-1 past U+00FF, a byte that is not UTF-8 in a text
  written as UTF-16). The save then writes nothing and says so; a '?' in its place was a silent loss.
- Bytes that are not UTF-8 in a UTF-8 text (after a byte order mark, or past the first 8 KB) stay as they are: the model
  holds bytes, and writes them back.
- Mixed endings: with LF the most, a CRLF line keeps its '\r' in the text, so the file comes back the same. With CRLF
  the most, the LF lines are written CRLF: `decode` says the file is `mixed` and the person is told when it opens.
  Refused: keeping each line's own ending (a per-line flag the editor would carry through every edit).

## Find

`finder_make` compiles a needle (plain, or a pattern of Odin's `core:text/regex`); `find_in_line` finds in a line, its
passing memory in an arena let go after each line; `find_all` goes over a version's lines and stops when asked. A match
spans one line.

A pattern runs on the regex package's machine over the whole line, from a byte on: `^`, `\b` and `\B` see the line
around the match. (`regex.match` on the rest of the line took the rest's start for the line's: `^a` matched every "a"
of "aaa".) The groups keep their numbers: `regex.match` packs the groups that took part, so `$2` of `(a)?(b)` was
empty. `replacement` runs the pattern again on the line from the match's start. The machine is Thompson's and Pike's:
no backtracking, a time in proportion to the line and the pattern, never exponential; a line is not cut short, so a
pattern over a line of 30 MB takes the seconds that line takes, on the worker, and a newer find waits for it. Without "match case", a plain needle is compared in small ASCII letters (the byte offsets stay the
text's). At most `FIND_MAX` matches are kept.
