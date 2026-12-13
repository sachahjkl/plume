# Usage

## Files

| Key | |
|---|---|
| Ctrl+N | a new text, with no file yet |
| Ctrl+O, Ctrl+Alt+O, Ctrl+Shift+O | open a file; a folder (its tree, find in its files); a recent file |
| Ctrl+P | go to a file of the open folder by its name (typos forgiven), or a recent file |
| Ctrl+` | the Terminal panel: a shell in the folder |
| Ctrl+Tab, Ctrl+Page Down / Page Up, Alt+1 … Alt+9 | the next, the previous tab of the stack; its first to eighth, Alt+9 its last |
| Ctrl+Shift+Page Down / Page Up | move the tab along its strip |
| Ctrl+Shift+T | reopen the tab closed last, its caret where it was |
| Ctrl+Shift+R, Ctrl+Shift+B | run a recipe of the project (`.plume/recipes`, justfile, Makefile, package.json, the Formula tool); run the last one again |
| F8, Shift+F8 | the next and the previous error of the last recipe's run; Ctrl and a click on `file:line:col` in a terminal opens it |
| Ctrl+ù or Ctrl+&#96; | open or focus the terminal below the editor. Press again to close it. A new terminal starts at the editor zoom, limited to 50–300%. Ctrl+0 resets the focused terminal. |

After a recipe's run, its errors, warnings and notes show in their files: a mark in the margin, a wavy line under the
word, the message at the line's end, and the whole message with the compiler's own lines when the pointer rests on
them. A tool plume does not know gets a finder in `.plume/finders`, one per line: a name, then the text it prints with
holes, as `eslint  {file}:{line}:{col}: {kind} {message}` (`{file}`, `{line}`, `{col}`, `{kind}`, `{message}`, `{any}`).
| Ctrl+S, Ctrl+Shift+S, Ctrl+Alt+S | save; save as; save every file |
| Ctrl+W | close the tab (with edits, Plume asks) |
| Ctrl+B | the folder's files |
| Ctrl+Shift+V, Ctrl+Alt+V | Markdown preview; live preview beside the text. Drag either margin to set the reading width. |
| Ctrl+Alt+Shift+Right, Left | move the tab to a pane at the right, at the left (or drag its tab) |

Drop files on the window to open them. `plume file:12:5` opens a file at line 12, column 5 (docs/desktop.md).

## Writing

| Key or gesture | |
|---|---|
| Ctrl+Z, Ctrl+Shift+Z | undo, redo |
| Ctrl+D | the word at the caret; again, the next same text gets a caret too |
| Ctrl+Shift+L | every same text selected |
| Alt+click | one more caret |
| Ctrl+Alt+Up, Ctrl+Alt+Down | a caret on the line above, below |
| Alt+Shift+drag | a column |
| Alt+Shift+I | a caret at the end of each line of the selection |
| double click, triple click | a word, a line |
| Escape | one caret again |
| Ctrl+L | the line selected (again: the next one with it) |
| Tab, Shift+Tab | indent, outdent (over several lines: each line) |
| Alt+Up, Alt+Down | move the lines |
| Ctrl+Shift+D, Ctrl+Shift+K | duplicate, delete the lines |
| Ctrl+/ | comment or uncomment the lines |
| Ctrl+J | join the lines |
| Ctrl+Enter, Ctrl+Shift+Enter | a new line below, above |
| Ctrl+U, Ctrl+Shift+U | small letters, capital letters |
| F9 | sort the lines |
| Ctrl+M | go to the matching bracket |

## Finding

| Key | |
|---|---|
| Ctrl+F, Ctrl+H | find; find and replace |
| Enter, Shift+Enter, F3, Shift+F3 | the next match, the previous one |
| Alt+C, Alt+W, Alt+R, Alt+L | match the case, whole words, a pattern, inside the selection |
| Ctrl+Shift+F | find in the folder's files |
| Ctrl+G | go to a line: `120`, or a line and a column: `120:5` |
| F12, Ctrl+click | go to the definition of a symbol |
| Alt+Left, Alt+Right | go back or forward through cursor positions, even across files |

A pattern's replacement takes its groups: `$1` to `$9`, `$0` the whole match, `$$` a dollar.

## The margin

- A chevron folds or unfolds the block under it. Alt+Minus and Alt+Equal fold and unfold at the caret; Alt+Shift+Minus
  folds every block, Alt+Shift+Equal unfolds them.
- In a git repository, a bar marks the lines added (green) and changed (blue), a tick where lines were removed (red).
  A click on it shows what was there, and Put it back restores it. Alt+F7 and Alt+Shift+F7 go to the next and the
  previous change.
- A click on a number selects its line; a drag, the lines.

## The status bar

Click **LPF**. In the LPF inspector, enable **Edit timeline**. Close the inspector and edit a file.
Read the steps from left to right. **Send edit** measures the wait before Plume sends the change.
**Type check** includes the LPF round trip. **Draw frame** ends when Plume submits the frame with the result.
**Total** excludes the monitor's display delay. **Same frame** means the edit and the result appeared together.
During rapid typing, the panel holds each displayed revision for at least 1.6 seconds, then shows the latest completed edit.

The caret's line and column, then the indentation, the encoding, the line ending and the language: a click on each
changes it (an encoding or an ending changed is saved with the file).

## Everything else

Ctrl+K opens the palette: every command (`>`), a line (`@`), a recent file (`/`), every setting (`:`). F1 lists every key; each can be changed in the settings (Ctrl+,).
Ctrl+wheel, Ctrl+= and Ctrl+- zoom the editors of the window; Ctrl+0 resets them.
