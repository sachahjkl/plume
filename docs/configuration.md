# Configuration

The settings are in the window (Ctrl+,), a page per subject, searched. They are kept in a file of plain lines:
`$XDG_CONFIG_HOME/FromentSoftware/Plume/prefs` on Linux, `%APPDATA%\FromentSoftware\Plume\prefs` on Windows.
`--pref name=value` sets one for a single run. The settings of every program of the suite (the look, the text, the
scrolling and its glide, the input, the delays, the rendering, the keys, the updates, the messages) are the toolkit's
([trame docs/settings.md](https://github.com/sachahjkl/trame/blob/master/docs/settings.md)); the
monospace font of the editor is Rysana Mono Variable by default. Choose another font with
`appearance.text.mono_font`.
Markdown prose uses `appearance.text.prose_font`, which defaults to Times New Roman. Plume's own:

| Name | Default | What it does |
|---|---|---|
| `languages.providers` | (automatic) | Set a language ID and executable per extension, or disable an association. |
| `general.restore_session` | true | With no file given, the tabs of the last session come back, their unsaved text kept |
| `editor.font_size` | 14 | Base text size. The editor and Markdown preview share a zoom from 25% to 3200%. Plume remembers it across restarts. Use Ctrl+wheel, Ctrl+= or Ctrl+−. Ctrl+0 restores 100%. |
| `editor.line_height` | 1.45 | A line's height, as a multiple of the text's size |
| `editor.scheme` | plume | Compare the same code sample in theme, plume, ink, harbour, orchard, ember and contrast. Click a sample or use the arrow keys. Each scheme follows the light or dark mode. |
| `editor.tab_width` | 4 | The columns of a tab, and an indentation step |
| `editor.insert_spaces` | true | Tab puts spaces |
| `editor.detect_indent` | true | A file indented with tabs or with spaces is indented its way |
| `editor.whitespace` | selection | Spaces and tabs shown: off, selection, trailing, all |
| `editor.indent_guides` | true | A thin line at each step of the indentation |
| `editor.preview_width` | 680 | Maximum Markdown preview width in logical pixels. Drag either margin to change it. |
| `editor.rulers` | (none) | Vertical lines at positive column numbers. The file uses commas: `80,120`. |
| `editor.wrap` | off | Long lines: off, window (the view's edge), column |
| `editor.wrap_column` | 100 | The column lines wrap at with `column` |
| `editor.line_numbers` | absolute | absolute, relative (to the caret's line), off |
| `editor.current_line` | true | The caret's line has a background of its own |
| `editor.brackets` | true | The bracket paired with the one at the caret is marked |
| `editor.minimap` | false | A small picture of the text beside the view |
| `editor.folding` | true | Fold markers in the margin |
| `editor.git_gutter` | true | The lines changed since the last commit, in the margin |
| `editor.cursor` | line | The caret: line, block, underline |
| `editor.cursor_blink` | true | The caret blinks |
| `editor.scroll_past_end` | true | The last line can come up to the view's top |
| `files.autosave` | off | Save by itself: off, focus (when the window loses the keyboard), delay (after the edits rest) |
| `files.autosave_delay` | 1000 | Milliseconds after the last edit, with `delay` |
| `find.context_lines` | 2 | Lines shown before and after each match in the find's results (0 to 10) |
| `files.trim_whitespace` | false | Spaces and tabs at the end of lines go when a file is saved |
| `files.final_newline` | false | A saved file ends with a line break |
| `window.width` | 1100 | The window's width at its first start |
| `window.height` | 800 | The window's height at its first start |

The state plume keeps (not settings): the session (`session/session.txt` and the unsaved texts in
`session/unsaved/`), the recent files, the palette's memory, the dialogs' places, in the state folder
(`$XDG_STATE_HOME/FromentSoftware/Plume`, `%LOCALAPPDATA%\FromentSoftware\Plume`).

## Language providers

Open **Settings → Languages**. Select **Add association**, or choose **Edit association** from the extension's menu.
Enter the extension without a dot, the provider's language ID and the executable.
Press Enter to advance between fields. Select **Save association** to apply the change. Escape discards the draft.
Use **Disable for this extension** to keep files of that type local. **Use automatic discovery** removes the override.
Saving reloads the provider list and sends open documents to the selected providers. **Restart provider** restarts one running provider.
Click LPF in the status bar to see the process and its log.

For example, set `languages.providers=fm=formula:/opt/My Tools/bin/formula;lex=off`.
Separate rules with semicolons. Use absolute paths or names on PATH. Do not add quotes, arguments or the `lpf` subcommand.
The first rule for an extension wins. A missing executable blocks that association. Unmatched files stay local.

Plume reads installed `share/lpf/providers/*.lpf` manifests from prefixes on PATH.
To search additional directories first, set `LPF_PROVIDER_PATH` with the platform's PATH separator.
If a package has no manifest, add the association manually. After installing a package, select **Rescan providers**.

### Native Formula analyzers

By default, Formula uses its built-in checks. To use native analyzers, open the folder that contains `lexicon.lex` at its root.
Opening a file alone does not select a project.

Before granting access, check the project path and the list of native packs. These packs run native code with your account's permissions.
The permission covers only those packs. Formula does not run `build.fm`, `#run`, `#modify` or `#load` during analysis.

Select **Use built-in checks** or **Allow for this session**. Escape closes the dialog without granting access.
To keep the permission, select **Remember this decision for these exact versions**. Then select **Allow these exact versions**.
To review the packs again, open **Settings → Languages** and select **Review native analyzer packs**.
To stop active packs, click the shield in the status bar. Select **Revoke permission**.
Plume stores the decision outside the project. It applies only to this folder, compiler and set of executable inputs.
If verification fails or the fingerprint changes, Plume stops the authorized provider and returns to built-in checks.

## Rulers

In Settings, search for Rulers. Type a column number and press Enter. Escape discards unfinished typing.
Paste several numbers separated by commas, semicolons or line breaks. Plume adds valid numbers immediately.
It keeps duplicates and reports the first invalid number. A batch can contain up to 128 numbers and 8192 bytes.

Activate a column to remove it. In the empty field, press Backspace twice to remove the last column.
The field shows the last three columns and counts the others. Reset removes all rulers.
To edit the entire list, open the command palette and type `:rulers`.
