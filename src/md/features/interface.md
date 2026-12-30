# Interface

The document owns the window. Keep the editor at the same position while controls gain focus or
appear on hover. Use the same visual language as the action preview throughout Plume. Make frequent
operations discoverable without filling the window with an extra toolbar.

Plume uses a paper-like form: short corner radii, a thin focus ring and quiet control states.
The Markdown reading column gives prose more space than the source pane. Keep the chosen
palette, editor font and accessibility preferences in charge of colour, text and motion.

Use the theme accent for the current item and the primary action. Reserve semantic colours for
changes, problems and process state. Pair each colour with a shape, icon or label. Use Trame's
native controls and Lucide glyphs at consistent sizes. Keep related options together. Show a
segmented control for mutually exclusive layouts, a checkbox for a Boolean and a menu for a list.
Keep text where the icon alone cannot explain a consequence. Give icon actions a translated name
and tooltip. Use actual key bindings in hints. Never make a hover the only path to a command.

## Shell

The empty window offers a short path to the next document, including recent work when available.
Tabs and the file tree share file identity. Distinguish the active file, unsaved text and external
changes. Keep the folder header quiet and preserve its menu. The status bar reports actionable
state. Keep provider process IDs in the inspector. At narrow widths drop secondary detail before
letting controls overlap. Preserve keyboard access and detached windows.

On macOS, the integrated caption reserves the left edge for the native window buttons. The
separate title preference keeps the native caption above the tab strip. The window keeps its
Trame menu until its native menu model is accepted. Offscreen windows keep Trame controls.

The window menu is a view of the existing command table. AppKit owns the standard editing and
window commands. Each document window supplies the commands it can use, even while inactive.
Trame dispatches each command between complete builds of its window, in order with input.
The token carries the document that published it, since another poll can queue a selection
before the window updates its menu. Recheck that document, the window and any blocking dialog.
If a command removes a detached document, retire that window's queued commands at once.
Free the document and its Host on the next application step, after delivery returns.

## Search and review

Keep the query, options, result position and navigation together. Visually separate the replacement
from the search and distinguish replacement of one result from replacement of all. Keep invalid
patterns and empty results clear. A Git change preview and a language action share navigation,
line colours and emphasis. Make the operation that discards edits explicit.

Close, reload and overwrite confirmations bind to the document that opened each prompt in that
window. A confirmation in another window must not retarget a pending prompt.

## Tools

Expose Markdown modes together without adding controls to other text documents. Keep reading width
and scroll position stable. Terminal controls distinguish running work, exit status and navigation
to a reported location. Show settings as choices with their current state, not internal names.
Use icons and keyboard hints to identify suggestions, destinations and available commands.
An inspector can show raw measurements. Keep them out of everyday editing.

## Settings

Start on Editor when no page has been chosen. Group pages by writing, file and window work, and app controls.
Keep the chosen page when the dialog closes. Keep the preference registry as the source for search, keyboard navigation,
direct links and reset. A preference appears on one page, even if its key belongs to a different area.
Resolve the moved preferences after registration. Keep the page lists for the life of the app.

Show a fixed sample in Editor before the controls. It renders with the editor's font, cell grid and colour scheme.
Use real tab stops and a marked caret line so changes to indentation, spacing and visibility have a visible result.
The sample has no document or editable state. It keeps its own bounds and does not change window zoom or open files.

## Cost

Reuse data already held by workers and documents. Do not query the filesystem to decorate a row.
Do not count, filter or sort the whole document, tree or result set in a frame. Keep the startup
budget. Check the actual headless frames in light and dark themes and at narrow widths.
