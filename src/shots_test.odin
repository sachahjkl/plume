package plume

// The pictures of the README and the site: the program's own frames, headless, on files the test writes. Opt-in:
// "plumetool shots" builds the tests with -define:PLUME_SHOTS=<folder> and runs this one alone; a plain test run returns
// at once.

import "core:fmt"
import "core:os"
import "core:testing"
import "gt:testkit"
import session "gt:testkit/session"
import "gt:ui"
import text "text"

SHOTS :: #config(PLUME_SHOTS, "")

@(private = "file")
SHOT_SIZE :: [2]int{#config(PLUME_SHOT_W, 1280), #config(PLUME_SHOT_H, 800)}

@(private = "file")
save :: proc(s: ^session.Session, name: string) {
	session.frames(s, 6)
	session.save_png(s, name)
	data, err := os.read_entire_file_from_path(session.out_path(s, name), context.temp_allocator)
	if err == nil { _ = os.write_entire_file(fmt.tprintf("%s/%s", SHOTS, name), data) }
}

@(private = "file")
coloured :: proc(s: ^session.Session, app: ^App) -> bool {
	d := current_doc(app)
	if d == nil || d.state != .Ready { return false }
	return line_spans(d, 0) != nil || !d.has_language
}

// A small project: a few files in a git repository with a change since its commit.
shot_project :: proc(t: ^testing.T) -> (dir, main_path: string) {
	dir = testkit.temp_folder(t, "plume-shots")
	write :: proc(dir, name, body: string) -> string {
		path := fmt.tprintf("%s/%s", dir, name)
		_ = os.write_entire_file(path, transmute([]u8)body)
		return path
	}
	_ = os.make_directory(fmt.tprintf("%s/src", dir))
	main_path = write(dir, "src/editor.odin", SAMPLE_ODIN)
	write(dir, "README.md", SAMPLE_MD)
	write(dir, "src/words.py", SAMPLE_PY)
	write(dir, "notes.txt", "Things to try:\n\t- wrap the long lines\n\t- fold the blocks\n")
	git :: proc(dir: string, args: ..string) {
		cmd := make([dynamic]string, context.temp_allocator)
		append(&cmd, "git", "-C", dir)
		append(&cmd, ..args)
		_, _, _, _ = os.process_exec({command = cmd[:]}, context.temp_allocator)
	}
	git(dir, "init", "-q")
	git(dir, "-c", "user.name=plume", "-c", "user.email=plume@example.invalid", "add", ".")
	git(dir, "-c", "user.name=plume", "-c", "user.email=plume@example.invalid", "commit", "-qm", "first")
	// (a change since the commit: lines changed, added and removed)
	changed := SAMPLE_ODIN_CHANGED
	_ = os.write_entire_file(main_path, transmute([]u8)changed)
	return
}

@(test)
shots :: proc(t: ^testing.T) {
	when SHOTS == "" { return }
	dir, main_path := shot_project(t)
	{
		s, app := start(t, {{path = main_path, line = 14, col = 9}}, SHOT_SIZE)
		folder_set(app, dir)
		ui.file_tree_reveal(&app.files, main_path)
		session.wait_until(s, app, coloured, "the text is coloured")
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(current_doc(app).marks.runs) > 0 }, "the changes are marked")
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.files.file_rows) > 4 && len(app.git_status.letters) > 0 }, "the folder is read, its git letters")
		save(s, "main.png")
		// several carets: the word at the caret and the next ones
		session.key(s, .D, {.Ctrl})
		session.key(s, .D, {.Ctrl})
		session.key(s, .D, {.Ctrl})
		save(s, "carets.png")
		session.key(s, .Escape)
		// find with a pattern
		session.key(s, .F, {.Ctrl})
		session.type_text(s, "count|words")
		session.key(s, .R, {.Alt})
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(current_doc(app).find.ranges) > 3 }, "the matches")
		save(s, "find.png")
		session.key(s, .Escape)
		// the palette
		session.key(s, .K, {.Ctrl})
		save(s, "palette.png")
		session.key(s, .Escape)
		// the change's preview
		d := current_doc(app)
		git_preview_open(app, d, d.marks.runs[0].line)
		save(s, "change.png")
		git_preview_close(app)
		// two files side by side, the minimap, every space shown
		open_request(app, {path = fmt.tprintf("%s/src/words.py", dir)})
		session.wait_until(s, app, coloured, "the second file is coloured")
		action_run(app, .Split_Right)
		pref_set_string(app, "editor.minimap", "true")
		pref_set_string(app, "editor.whitespace", "all")
		pref_set_string(app, "editor.rulers", "80")
		session.frames(s, 4)
		save(s, "split.png")
		session.key(s, .Comma, {.Ctrl})
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.settings_open }, "the settings open")
		save(s, "settings.png")
		session.key(s, .Escape)
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.settings_open }, "the settings close")

		// Go to line (Ctrl+G) with live-peek
		open_request(app, {path = main_path})
		session.wait_until(s, app, coloured, "editor.odin active")
		session.key(s, .G, {.Ctrl})
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return ui.palette_is_open(&app.palette) }, "go to opens")
		session.type_text(s, "25")
		session.wait_text(s, "Go to line 25")
		save(s, "go_to_line.png")
		session.key(s, .Escape)
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !ui.palette_is_open(&app.palette) }, "go to closes")

		// Scoped Encoding picker above the status bar
		action_run(app, .Encoding)
		save(s, "encoding_picker.png")
		session.key(s, .Escape)

		// Markdown side-by-side live preview (clean full-width view)
		find_close(app)
		if py := doc_by_path(app, fmt.tprintf("%s/src/words.py", dir)); py != nil { doc_remove(app, py) }
		pref_set_string(app, "editor.minimap", "false")
		pref_set_string(app, "editor.whitespace", "selection")
		open_request(app, {path = fmt.tprintf("%s/README.md", dir)})
		session.wait_until(s, app, doc_ready, "README.md ready")
		action_run(app, .Markdown_Side_By_Side)
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool {
			doc := current_doc(app)
			return doc.preview.doc != nil && doc.preview.parsed_rev == doc.revision
		}, "markdown preview ready")
		save(s, "markdown_side_by_side.png")
		action_run(app, .Markdown_Side_By_Side)

		// Debug window panel tabs (without redundant Plume prefix)
		session.key(s, .D, {.Ctrl, .Shift, .Alt})
		session.frames(s, 6)
		save(s, "debug_panel_tabs.png")
		session.key(s, .D, {.Ctrl, .Shift, .Alt})
		session.frames(s, 3)

		// About Plume modal (wait for measure + fade animation to complete)
		action_run(app, .About)
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return app.about_open }, "about opens")
		session.wait_box(s, "about_close")
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return !app.main.state.anim_busy }, "about fade finishes")
		save(s, "about_modal.png")
	}
	{
		s, app := start(t, {{path = main_path, line = 30}}, SHOT_SIZE, {"--pref", "appearance.mode=light", "--pref", "editor.scheme=harbour"})
		folder_set(app, dir)
		ui.file_tree_reveal(&app.files, main_path)
		session.wait_until(s, app, coloured, "the text is coloured, light")
		session.wait_until(s, app, proc(s: ^session.Session, app: ^App) -> bool { return len(app.files.file_rows) > 2 }, "the folder is read")
		save(s, "light.png")
	}
	{
		s, _ := start(t, nil, SHOT_SIZE)
		session.wait_text(s, "Plume")
		save(s, "empty.png")
	}
	_ = ui.now_ms
	_ = text.Pos{}
}

SAMPLE_ODIN :: `package inkwell

import "core:fmt"
import "core:strings"

// A word and how many times it came.
Count :: struct {
	word:  string,
	times: int,
}

// The words of a text, counted (letters only, small).
count_words :: proc(text: string) -> map[string]int {
	counts := make(map[string]int)
	for field in strings.fields(text) {
		word := strings.to_lower(strings.trim(field, ".,;:!?"))
		if len(word) == 0 { continue }
		counts[word] += 1
	}
	return counts
}

// The most frequent words first, at most "n" of them.
top :: proc(counts: map[string]int, n: int) -> []Count {
	list := make([dynamic]Count)
	for word, times in counts {
		append(&list, Count{word, times})
	}
	return list[:min(n, len(list))]
}

main :: proc() {
	counts := count_words("the quill writes, the ink dries, the page waits")
	for c in top(counts, 3) {
		fmt.printf("%s: %d\n", c.word, c.times)
	}
}
`

SAMPLE_ODIN_CHANGED :: `package inkwell

import "core:fmt"
import "core:slice"
import "core:strings"

// A word and how many times it came.
Count :: struct {
	word:  string,
	times: int,
}

// The words of a text, counted (letters only, small).
count_words :: proc(text: string) -> map[string]int {
	counts := make(map[string]int)
	for field in strings.fields(text) {
		word := strings.to_lower(strings.trim(field, ".,;:!?\"'()"))
		if len(word) == 0 { continue }
		counts[word] += 1
	}
	return counts
}

// The most frequent words first, at most "n" of them.
top :: proc(counts: map[string]int, n: int) -> []Count {
	list := make([dynamic]Count)
	for word, times in counts {
		append(&list, Count{word, times})
	}
	slice.sort_by(list[:], proc(a, b: Count) -> bool { return a.times > b.times })
	return list[:min(n, len(list))]
}

main :: proc() {
	counts := count_words("the quill writes, the ink dries, the page waits")
	for c in top(counts, 3) {
		fmt.printf("%s: %d\n", c.word, c.times)
	}
}
`

SAMPLE_MD :: "# Inkwell\n\n" +
	"A small program that counts the words of a text and prints the most frequent ones.\n\n" +
	"> Runs in milliseconds on megabytes of prose, with **zero** external dependencies.\n\n" +
	"## Features\n\n" +
	"- Counts ASCII and UTF-8 words with punctuation trimmed\n" +
	"- Keeps the top `n` results sorted by frequency\n" +
	"- Works from standard input or a file path\n\n" +
	"## Example\n\n" +
	"```odin\n" +
	"counts := count_words(\"the quill writes, the ink dries, the page waits\")\n" +
	"for c in top(counts, 3) {\n" +
	"    fmt.printf(\"%s: %d\\n\", c.word, c.times)\n" +
	"}\n" +
	"```\n\n" +
	"| Flag | Meaning | Default |\n" +
	"| :--- | :--- | ---: |\n" +
	"| `-n` | Number of words to show | 10 |\n" +
	"| `-i` | Ignore case | true |\n"

SAMPLE_PY :: `"""Count the words of a text, the most frequent first."""

from collections import Counter
import re


def count_words(text: str) -> Counter:
    words = re.findall(r"[a-z']+", text.lower())
    return Counter(words)


if __name__ == "__main__":
    counts = count_words("the quill writes, the ink dries, the page waits")
    for word, times in counts.most_common(3):
        print(f"{word}: {times}")
`
