# Usage

## Files

From the welcome screen, open a recent file or use the command palette.
In the sidebar, open **Folder options** to filter files, create a file or folder, or refresh the tree.

| Key | |
|---|---|
| Ctrl+N | a new text, with no file yet |
| Ctrl+O, Ctrl+Alt+O, Ctrl+Shift+O | open a file; a folder (its tree, find in its files); a recent file |
| Ctrl+P | go to a file of the open folder by its name (typos forgiven), or a recent file |
| Ctrl+Tab, Ctrl+Page Down / Page Up, Alt+1 … Alt+9 | the next, the previous tab of the stack; its first to eighth, Alt+9 its last |
| Ctrl+Shift+Page Down / Page Up | move the tab along its strip |
| Ctrl+Shift+T | reopen the tab closed last, its caret where it was |
| Ctrl+S, Ctrl+Shift+S, Ctrl+Alt+S | save; save as; save every file |
| Ctrl+W | close the tab (with edits, Plume asks) |
| Ctrl+B | the folder's files |
| Ctrl+Shift+V, Ctrl+Alt+V | Markdown preview; live preview beside the text. Drag either margin to set the reading width. |
| Ctrl+Alt+Shift+Right, Left | move the tab to a pane at the right, at the left (or drag its tab) |

For Markdown, use the three buttons in the title bar to show the source, both views or the preview.
The full preview appears in place. Set **Animations** to **Off** in **Appearance** to switch without the reveal.

Drop a folder on the window to show its tree in the sidebar. Drop files to open them in tabs.
You can drop a folder and files together. From a terminal, run [`plume .`](desktop.md#from-a-terminal) to open the current folder.

On Wayland, drag a file from the sidebar to another window. The preview follows the pointer.
To open a closed folder in the sidebar, hold the pointer over it during the drag.
Drop the file in a folder to move it. Hold Ctrl to copy it instead. Press Escape to cancel.

## Terminals and recipes

| Key or gesture | |
|---|---|
| Ctrl+ù or Ctrl+&#96; | Hide or show the Terminal panel. |
| Ctrl+Shift+&#96; | Show the panel and focus the active terminal. |
| Ctrl+1 | Focus the editor. |
| `+` or **New terminal** | Start a shell in the project folder. |
| Tab close button or middle-click on a tab | Close that terminal. |
| Ctrl+0 | Reset the zoom of the focused terminal. |
| Ctrl+Shift+R, Ctrl+Shift+B | Run a project recipe or run the last recipe again. |
| F8, Shift+F8 | Open the next or previous error from the last recipe. |
| Ctrl+click on `file:line:col` | Open that location from the terminal output. |

The terminal tab shows the recipe state. Use the stop button to stop a running recipe.
When the recipe finishes, use the circular arrow to run it again.
If the last run reported locations, use the two arrows to visit them.

Hidden terminals keep running. When the panel reopens, it shows the same tab, with its working directory and output.
When the last tab closes, focus returns to the editor. A new terminal starts at the editor zoom, limited to 50–300%.

Plume reads recipes from `.plume/recipes`, `justfile`, `Makefile` and `package.json`.
To run a project tool, add its command to `.plume/recipes`. Plume does not run tools to discover commands.
After a recipe runs, its errors, warnings and notes appear in the editor. Hover over the underlined code for the full message.
To read output from another tool, add a finder to `.plume/finders`. Each line contains a name and a pattern, for example
`eslint  {file}:{line}:{col}: {kind} {message}`. Use `{any}` to skip text.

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

## Inspect a function

Hover over a function to see its signature and documentation. Long signatures wrap at argument boundaries.
Scroll inside the signature to read additional lines. **Copy signature** copies the original code without the display line breaks.

If the provider supports LPF hover effects, the card also shows the function's contracts.
For example, `blocking` marks a function that can block. The `nonblocking` contract forbids blocking calls.

If a call reaches a blocking function, the card shows the calls in order.
Select a row to jump to the call, binding, default argument or declaration. Hover over the row to see its full path.
If the analysis stops early, the card explains why. A search limit does not prove that the function is safe to call.

## Language actions

1. Put the caret on the code to change, or select a range.
2. Press `Ctrl+.` or click the lightbulb beside a diagnostic.
3. Use the arrow keys to select a fix or refactoring. Press Enter.
4. If the provider asks for values, fill in the form at the caret. Press Space to toggle a checkbox.
5. Review the changes in the editor. Use the layout icons to switch between **Unified** and **Side by side**.
6. To apply the changes, press Enter. To cancel at any step, press Escape.

In **Unified**, `−` marks the original code and `+` marks the new code.
In **Side by side**, the original is on the left and the proposed code is on the right.
Stronger shading marks the changed text within a line.
If the preview contains several changes, press Alt+F7 for the next change or Alt+Shift+F7 for the previous one.
Switching layouts keeps the current change in view.

The command palette also lists **Language actions**. **Fix All in Document** applies the selected fix throughout the current document.
If you reset an optional field, Plume omits it. Resetting a field with a default restores that value.
An empty text value and an unchecked checkbox count as answers.

Use **Documents** to jump to a file. Alt+F7 and Alt+Shift+F7 also move between files.
The entire preview can contain up to 1 MiB of removed and inserted text and 32,768 rows.

### Rename a Formula procedure across files

1. Open the project folder. Open the file you compile, for example `main.fm`.
2. In the command palette, select **Use Current File as Project Entry**.
3. Put the caret on a module procedure's declaration or a call to it. Press `Ctrl+.`.
4. Choose the rename action. Enter the new name and review all affected files.

Formula follows imports from the selected entry. It uses unsaved text from open tabs.
Only references to that procedure change. Comments, strings and unrelated names stay intact.
To stop using the entry, select **Clear Project Entry**.

When you apply the changes, Plume checks the preview again. If the changes differ, request a new preview.
Plume saves files marked **On disk** without opening tabs. Save open documents as usual.

To undo the group, press Ctrl+Z in any affected document. If you made later edits, undo those edits first.
Redo also applies to the whole group. Keep the affected tabs open. If you reload one, Plume loses the group history.
If you opened a file marked **On disk** after the rename, close it before undoing the group.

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
  Click the mark to compare the numbered lines. Use Alt+F7 and Alt+Shift+F7 to visit the next and previous changes.
  To restore the committed lines, choose **Discard change…** and confirm with **Discard**.
- A click on a number selects its line; a drag, the lines.

## The status bar

Click **LPF**. In the LPF inspector, enable **Edit timeline**. Close the inspector and edit a file.
Read the steps from left to right. **Send edit** measures the wait before Plume sends the change.
**Type check** includes the LPF round trip. **Draw frame** ends when Plume submits the frame with the result.
**Total** excludes the monitor's display delay. **Same frame** means the edit and the result appeared together.
During rapid typing, the panel holds each displayed revision for at least 1.6 seconds, then shows the latest completed edit.

Click the line and column to jump to a position. Click the indentation, encoding, line ending or language to change it.
In narrow windows, open **Document format** for the format controls.
Plume writes the encoding and line ending when you save the file.

## Everything else

Ctrl+K opens the palette: every command (`>`), a line (`@`), a recent file (`/`), every setting (`:`). F1 lists every key; each can be changed in the settings (Ctrl+,).
Ctrl+wheel, Ctrl+= and Ctrl+- zoom the editors of the window; Ctrl+0 resets them.
